# Building a workflow

## Build and run a fixed procedure

`StaticWorkflowScenario` owns the `Workflow`, the sequence, the delay, and the assignment
as FB fields. Each step is declared with `workflow := _Workflow`. Build once from the
owning PLC task during application initialization, outside the TwinCAT lifecycle methods.

```iecst
METHOD Build
_Workflow.CreateVariable(name := 'Counter', initialValue := _InitialCounter);
_Wait.Interval := LTIME#1S;
_SetCounter.ConfigureFromValue(targetVariableName := 'Counter', value := _CompletedCounter);
_Sequence.AddChildActivity(activity := _Wait);
_Sequence.AddChildActivity(activity := _SetCounter);
_Workflow.Configure(rootActivity := _Sequence);
```

`Configure` publishes the assembled sequence as the root at the end of `Build`.
The procedure waits one second and then writes `1` to `Counter`, which starts at `0`.
The node instances occupy static storage. Configuration still allocates memory for the
sequence's child list, the scope's name and current and initial values, and the
assignment's configured value.

On its first scan, `StaticWorkflowExample` calls `initializeScenario`. The two
lines inside its try block build the graph and borrow the finished workflow.

```iecst
_Scenario.Build();
_Workflow := _Scenario.Workflow;
```

If setup throws an ordinary exception, the program copies it into `_BuildError`
and withholds the workflow from cyclic execution. Earlier configuration and
attachments may still exist. Reinitialize the owning instance before another
build attempt. Terminal allocation failure propagates through the task boundary.

On each scan with an assembled workflow, the program runs the following code with
`counter : TOF_Core.GENERIC_VALUE`. To observe the procedure, pulse `_StartRequested`
and watch `_Counter`. The program clears both request flags at the end of every scan.

```iecst
IF _ResetRequested AND_THEN _Workflow.ResettingAllowed THEN
	_Workflow.RequestReset();
ELSIF _StartRequested AND_THEN _Workflow.StartingAllowed THEN
	_Workflow.RequestStart();
END_IF

_Workflow.Execute();

IF _Workflow.TryGetVariable(name := 'Counter', variable => counter) THEN
	_Counter := counter.AsDInt();
END_IF
```

In this example, `RequestStart` sets `ACTIVE_RUNNING`. The first `Execute` follows
in the same scan and starts the delay. When an `Execute` call observes the delay
complete, the sequence selects the assignment. The next `Execute` starts that
step, writes `1`, and finishes the sequence in `PASSIVE_COMPLETED`. Observe
`State` for the outcome and `FailError` if it failed.

Pulse `_ResetRequested` once the procedure finishes. The request sets `ACTIVE_RESETTING`.
This graph returns to `PASSIVE_READY` and restores `Counter` to `0` during the
following `Execute`. Continue calling `Execute` while a reset is in progress.
Pulse `_StartRequested` after the workflow reaches `PASSIVE_READY` for another run.

See [StaticWorkflowScenario](../Sources/TwinCAT.OpenFramework.HowTo/Workflow/StaticWorkflowScenario.TcPOU)
and [StaticWorkflowExample](../Sources/TwinCAT.OpenFramework.HowTo/Workflow/StaticWorkflowExample.TcPOU).

## Choosing the execution model

Use a workflow when a procedure needs named steps, branches, waits, or recovery that
can be composed or loaded from configuration. Use a `Task` for an individual cyclic
operation with start, cancellation and cleanup. An `InvokeTaskActivity` lets the
workflow drive that task. Keep that task alive and give the activity exclusive control
of its lifecycle during the run. For fixed per-scan control with a few local states,
keep the logic in the owning PLC task or automation component.

Built-in elements in `TOF_Workflow` include the following.

* **Activities**: `SequenceActivity`, `WhileActivity`, `ForActivity`, `BreakActivity`, `ContinueActivity`, `IfElseActivity`, `WaitAndPickActivity`, `ParallelActivity`, `TryCatchActivity` + `CatchActivity`, `DelayActivity`, `WaitConditionActivity`, `AssignVariableActivity`, `ReadAdsVariableActivity`, `WriteAdsVariableActivity`, `ReadWriteAdsVariableActivity`, `InvokeTaskActivity`.
* **Conditions**: `TrueCondition`, `NotCondition`, `CompositeCondition`, `VariableEqualsValueCondition`, `CompareVariableCondition`.

To wait for a variable to reach a specific value, configure a `VariableEqualsValueCondition`
and pass it to `WaitConditionActivity.Configure`. Add the wait activity to the
sequence. In a JSON v1 recipe, the wait node has type `TOF_Workflow.WaitConditionActivity`
and its `condition` object has type `TOF_Workflow.VariableEqualsValueCondition`.

## Repeating a body over a counter range

Configure `ForActivity` with its body and two `DINT` bounds. For example,
`loop.Configure(body := body, startValue := 1, endValue := 3)` starts the body
at 1, 2 and 3. The default step is +1. For a descending range, pass a negative
`step`. A range whose first value already lies past the end in the direction
of the step completes without starting the body. Read `Counter` to observe
the iteration value. The body can span multiple PLC scans.

In a JSON recipe, use type `TOF_Workflow.ForActivity` with a nested `body`,
`startValue` and `endValue`. Omit `step` to use +1.

## Ending or continuing a loop

`BreakActivity` completes the nearest `ILoopActivity` on the leaf's first working
`Execute` and skips the rest of its body. `ContinueActivity` skips the rest of the
body and reaches the ordinary iteration boundary on the loop's next `Execute`.
For `WhileActivity`, Break finishes before the next condition check. After
Continue, While checks the condition and resets and starts the body if another
iteration is due. For `ForActivity`, Break preserves the counter of the interrupted
iteration. Continue uses the configured step and starts the body again if the next
value is within the range.

Declare both leaves as FB fields and connect the body before installing the
root. This example uses application-provided conditions and an action that
applies the current result.

```iecst
VAR
	_Workflow : TOF_Workflow.Workflow;
	_Loop : TOF_Workflow.WhileActivity(workflow := _Workflow);
	_Body : TOF_Workflow.SequenceActivity(workflow := _Workflow);
	_CheckStop : TOF_Workflow.IfElseActivity(workflow := _Workflow);
	_CheckRetry : TOF_Workflow.IfElseActivity(workflow := _Workflow);
	_Break : TOF_Workflow.BreakActivity(workflow := _Workflow);
	_Continue : TOF_Workflow.ContinueActivity(workflow := _Workflow);
END_VAR
```

```iecst
_CheckStop.Configure(condition := _StopRequested, trueActivity := _Break, falseActivity := 0);
_CheckRetry.Configure(condition := _RetryRequested, trueActivity := _Continue, falseActivity := 0);
_Body.AddChildActivity(activity := _CheckStop);
_Body.AddChildActivity(activity := _CheckRetry);
_Body.AddChildActivity(activity := _ApplyResult);
_Loop.Configure(condition := _MoreResults, body := _Body);
_Workflow.Configure(rootActivity := _Loop);
```

A parallel branch may contain its own loop, so `Parallel → While → Break`
works. `While → Parallel → Break` raises a configuration error in both
parallel join modes. The same rule applies to `Continue`. On the leaf's first
working `Execute`, the command propagates upward through `ILoopControl`
(`HandleBreakLoop` / `HandleContinueLoop`) across active exclusive composites
until the nearest `ILoopActivity` consumes it or `ParallelActivity` rejects it
as a boundary. A branch that has yet to run can be assembled before attaching
it to its loop.

A custom leaf derived from `Activity` (or `LoopControlActivity`) resolves
`ILoopControl` on `ParentActivity` (or calls `ResolveParentLoopControl()`),
invokes `HandleBreakLoop()` or `HandleContinueLoop()`, and returns
`WORK_COMPLETED`. Each exclusive composite validates its active state and
forwards the call upward before marking local loop-control completion, so a
boundary or missing-loop exception leaves composite state unchanged.

An exclusive composite keeps the running child selected through `CurrentActivity` and
handles its result before choosing a successor. Descendants of `ExclusiveCompositeActivity`
use `AdvanceChildRunning` and finish in the same step when `loopControlTriggered` is
`TRUE`. A custom loop implements `ILoopActivity`, overrides `HandleBreakLoop` and
`HandleContinueLoop` without calling `SUPER^`, validates that its configured body is
actively running, and consumes the command at its own iteration boundary.

If the body fails while resetting for the next iteration, the workflow
stays busy while the affected child runs its failure cleanup. The loop
fails with the original reset diagnostic after cleanup finishes.

Both leaves are available through `WorkflowElementFactory.CreateElement` and can be
saved and loaded through the standard Workflow configuration APIs.

## Migrating command callers

An accepted `RequestStart`, `RequestSuspend`, `RequestCancel`, or `RequestReset`
publishes its active state immediately. The next `Execute` drives the first step.
Move reads of application outputs, completion, stop results and restored values
after the relevant `Execute` calls. Process commands before the cyclic call in the
owning task to start work in the same scan. A command processed after that call
starts on the next scheduled call. In `DelayActivity`, the first stopping
`Execute` captures the remaining interval and the first running `Execute` starts
the timer on start or resume. For a deadline measured from the precise command
time, use a timer with that deadline in the owning task.

A custom `IActivity` implementation should publish the phase in each accepted
request and move its first work, stopping or reset step into `Execute`. A composite
starts the accepted first child step within its own `Execute`. A sequence selects
the next child upon completion and starts it on its next call. Workflow
`OnRootActivityRequest*` hooks still run synchronously for admission. Put
application effects in the execution path when they should follow the deferred
lifecycle.

## Limiting activity execution

Set `ExecutionTimeout` through `IActivity` before starting the activity. The default `LTIME#0S` disables the limit.

```iecst
waitForSensor.ExecutionTimeout := LTIME#5S;
recoveryBranch.ExecutionTimeout := LTIME#2S;
```

The budget starts with the first working `Execute`. A successful Suspend request preserves the remaining
budget, and the first working step after Resume continues it. Reset prepares a fresh budget and keeps the
configured value. The next running step that observes expiry raises `TimeoutException` before it advances
the activity. Keep calling the workflow while it stops and cleans up.

A composite budget covers its running phase, including time spent waiting for or advancing children. Set a
budget on the Try branch to allow the local Catch to recover from its timeout. Set a budget on the Catch
branch to bound recovery separately. A failure during Catch propagates to the enclosing caller. A budget
on the `TryCatchActivity` itself covers the whole block and can expire while either branch is active.
That expiry aborts the current branch and also propagates to the enclosing caller. The budgets are
independent, so whichever node observes expiry first determines the initial failure.

Custom FBs implementing `IActivity` directly must implement the new property and its running-phase
contract. Descendants of `Activity` inherit both.

## Stopping parallel branches

Keep calling the workflow's `Execute` while parallel branches stop. If one branch rejects
cancellation or raises before it starts stopping, Parallel holds that branch and continues
advancing the other branches. A branch that remains suspended also keeps the failure pending.
Parallel reaches `PASSIVE_FAILED` after the held branches have stopped. This applies to
`WAIT_ANY` when cancellation fails after a winner completes.

Activities are designed to execute inside an `IWorkflow`, propagating execution failures upward as exceptions.
To keep diagnostic data across a reset or graph disposal, call `FailError.CopyTo` (or `ERROR.CopyFrom`)
on your `IWorkflow` with a caller-owned `TOF_Core.ERROR`.
Read `ICatchActivity.CaughtError` for the current diagnostic passed to a Catch branch, or call
`CaughtError.CopyTo` (or `ERROR.CopyFrom`) to keep an independent copy.

## Implementing a custom activity

Every `Activity` descendant implements `OnStopping`. Return `WORK_STOPPED` on
the first stopping `Execute` when the activity can satisfy the requested stop immediately. For example,
`DelayActivity` records elapsed time on suspension and switches off its timer before
returning. It clears the saved time on cancellation. A step with pending I/O or a
stopping task returns `WORK_IN_PROGRESS` while that operation is still active.
Use the first-call flags to initiate the stop once. If the request arrives
before work starts, leave the pending operation untouched. Later `Execute`
calls continue the stop with both flags FALSE. Return `WORK_STOPPED` when the operation has
actually stopped. If the work finishes during stopping or halts internally, report
`WORK_COMPLETED` or `WORK_HALTED` with its reason as appropriate.

In `MoveToPositionActivity.OnStopping`, the first stopping `Execute` saves the time
remaining before the next coordinate change. The hook cancels and advances
the timer on the stopping path and returns `WORK_STOPPED` once the timer is no
longer running. Cancellation discards the run. A subsequent fresh start uses the
full interval. Coordinates keep the values written before stopping.
[MoveToPositionActivity](../Sources/TwinCAT.OpenFramework.Samples/DynamicWorkflow/Classes/MoveToPositionActivity/MoveToPositionActivity.TcPOU)

Handle recoverable stop failures in the activity's stopping lifecycle. For example, after a
communication timeout, an activity can check the remote state or repeat a command that the
protocol permits it to repeat. Return `WORK_IN_PROGRESS` from `OnStopping` while that recovery
is pending. Raise an exception when the stop has failed and use `OnFailing` to finish any
outstanding cleanup across scans.

`TryCatchActivity` waits until its Try child is passive and non-busy before handing a copied
`ERROR` to Catch and starting recovery. Design recovery for the effects that Try may have
already applied. If stopping Try itself fails, Catch is skipped and the composite retains the
busy child and the stop diagnostic. It continues driving the child's stopping or failure
cleanup through `Execute`.
The owning task continues calling `Execute` and performs task-boundary exception
cleanup. A terminal allocation failure propagates through that boundary.

For a borrowed `ITask`, `InvokeTaskActivity` has exclusive lifecycle control of
the same task instance during its run. Keep the task alive and leave its lifecycle
calls to that activity. During suspension the adapter advances the task toward its
final result without issuing Cancel. During cancellation it requests Cancel once
and continues driving the task until it can read the final result.

## Declaring a variable in a workflow

`Workflow` and `Activity` implement `IVariableScope`.
Use `CreateVariable` during setup (while `VariableCreationAllowed` is `TRUE`) to create a writable
variable that the node owns. Pass a typed PLC variable holding the starting value. The source only needs
to stay alive for the call because the node copies the value into its own storage.

```iecst
VAR
	initialRetryCount : UINT;
END_VAR
```

```iecst
_Sequence.CreateVariable(name := 'RetryCount', initialValue := initialRetryCount);
```

Each variable stores a writable current value and a separate writable initial value (reset image).
Use `GetVariableByName` or `TryGetVariable` to borrow a descriptor. Each activity restores its own variables
in place just before its successful transition from `ACTIVE_RESETTING` to `PASSIVE_READY`. A composite
advances its children's resets through their own lifecycle. A local reset of one child leaves the variables
on its siblings, enclosing activities, and `Workflow` at their current values. `Workflow` restores its own
values after the root successfully completes an accepted workflow reset. Current values remain in place
when a reset is refused, pending, or fails.

Standard scopes accept elementary numeric types, bit types, dates, times, strings (`STRING`, `WSTRING`),
and `BOOL`. Strings retain the declared capacity of the initial variable. Duplicate names in the same scope
raise a configuration error. `USER_DEFINED` structures and `OBJECT` instances are not supported in standard
`IVariableScope` storage: pass individual scalar fields as separate variables, or access complex objects
directly inside custom static activities or conditions.

`CreateVariableFromBuffer` is the low-level entry point for deserializing a recipe.
For workflow construction in ST, use `CreateVariable`.

### Synchronous PLC exchange and descriptor lifetime

The external interface for exchanging values with PLC logic consists of workflow-level variables (do not
reach into nested activity scopes from outside). In the owning PLC task, copy PLC inputs into the
workflow's current values before `Execute()` and read outputs after `Execute()`:

```iecst
VAR
	variableValue : TOF_Core.GENERIC_VALUE;
END_VAR
```

```iecst
// Before Execute(): push PLC inputs into workflow variables
variableValue := _Workflow.GetVariableByName(name := 'StartSensor');
variableValue.ChangeValueByAny(value := _StartSensorInput);

_Workflow.Execute();

// After Execute(): read outputs produced by the workflow
variableValue := _Workflow.GetVariableByName(name := 'TargetPosition');
_TargetPosition := variableValue.AsLReal();
```

Keep internal workflow state inside workflow variables without duplicating it in controller fields. For
bidirectional signals, define a single clear writer and timing for each direction so stale controller fields
do not overwrite values produced by activities on the next cycle. Before calling `Evaluate()` directly on a
condition or stepping an activity outside the normal loop, write changes through the variable descriptor
first. Remember that reset restoration happens when the owner finishes resetting; distinguish that
restoration from subsequent PLC input updates on later scans.

You may cache `GENERIC_VALUE` descriptors obtained after a successful `Configure` or `LoadWorkflow`
within the owning task:

* Both the current and initial value addresses remain stable until the variable entry is removed, including
  across `Reset` and across a compatible Online Change of an already-upgraded `1.1.0.0` graph.
* If `OnInitializeVariables` fails and rolls back, descriptors for variables added during that failed
  attempt become invalid, while previously existing entries remain valid.
* Before calling `Clear()` on the workflow, discard all cached descriptors for the workflow and any
  disposed nodes, even if the workflow FB instance itself stays alive. Reacquire descriptors after
  rebuilding the graph.

## How workflow variable names are resolved

Lookup stops at the first matching name. Names are ASCII case-insensitive (`A`–`Z`/`a`–`z`),
so `Limit` and `limit` refer to the same variable and cannot coexist in the same scope;
the originally declared casing is preserved when saving recipes and in diagnostics.
Non-ASCII UTF-8 bytes are compared byte-for-byte. Each scope contains only the variables
explicitly declared there.

| Where the lookup starts | Search order for standard elements (`localOnly := FALSE`) |
| --- | --- |
| `Workflow.TryGetVariable` / `GetVariableByName` | The workflow's own scope (`localOnly` has no parent to skip). |
| `Activity.TryGetVariable` / `GetVariableByName` | This activity → parent activities, nearest first → the associated workflow. Pass `localOnly := TRUE` to check only this activity. `AssignVariableActivity` uses hierarchical lookup for both its target and its named source. |
| Attached condition | The enclosing activity's lookup: this activity → parent activities, nearest first → the associated workflow. |
| Condition with no enclosing activity | The condition's associated workflow. With neither an enclosing activity nor a workflow, `TryGetVariable` returns `FALSE`. |

Conditions do not declare variables. Declarations belong to an `Activity` or `Workflow`; a condition keeps
configured operands, references, and private state only. `Evaluate()` takes no activity argument.

Activity lookup goes up the containing hierarchy. It skips sibling branches, child
activities, and attached conditions. Put shared names on the nearest common parent
activity, or on `Workflow` for recipe-wide names. Across scopes, a nearer name shadows a matching name
farther up.

For example, declare `Limit` as `10` on `Workflow`, `20` on a `SequenceActivity`,
and `30` on a `WaitConditionActivity` inside that sequence. A condition attached to
the wait step sees `30`. Without a declaration on the wait step it sees `20` from the
sequence. A read directly on `Workflow` still returns `10`.

For non-throwing lookup, call `TryGetVariable` on the activity, workflow, or condition. A missing name or
caught exception returns `FALSE` and resets the `variable` output. On `TRUE` the descriptor borrows the
stored value. `GetVariableByName` uses the same `localOnly` and `returnInitialValue` parameters and raises
`WorkflowVariableNotFoundException` when the variable is not found. During execution, a missing named
workflow variable in a standard variable comparison or assignment raises `WorkflowVariableNotFoundException`.
For a JSON recipe, `WorkflowLoader` builds the tree and checks that all required names resolve from the
nodes that use them; a missing name aborts the load with `Unresolved workflow variable` in the configuration
error.

Custom activities control the search they receive through `TryGetVariable`. The
standard resolver delegates to that method and uses its result.
[Variable scope contract](../Sources/TwinCAT.OpenFramework.Workflow/Variables/IVariableScope.TcIO) ·
[Condition contract](../Sources/TwinCAT.OpenFramework.Workflow/Conditions/ICondition.TcIO)

## Exchanging workflow variables over ADS

Use `ReadAdsVariableActivity` to fill a named workflow variable, `WriteAdsVariableActivity` to send
a named workflow variable, and `ReadWriteAdsVariableActivity` to send one variable and receive the reply into another
in a single ADS request. The activity finds its workflow variables through the usual workflow scope.
Use a fixed-size scalar, `STRING` or `WSTRING` declared on a workflow or activity with `CreateVariable`,
with a buffer size up to 4096 bytes. Fixed-size scalars require the same byte representation and
element type on both endpoints.

For `STRING` and `WSTRING`, writes send only the null-terminated string payload (text plus terminator), so shorter text
fits both longer and smaller remote string variables as long as it fits the remote buffer. Reads request up to the
target variable's buffer size, require a null terminator inside the received bytes, and zero-pad trailing target bytes;
unterminated replies fail without modifying the target.
`ReadWriteAdsVariableActivity` requires the source and target to have the same type class; non-strings also require the
same byte size, while `STRING` and `WSTRING` pairs may have different declared capacities. Its source is captured at the
first working scan and its target changes only after a complete reply.

```iecst
readPressure.ConfigureBySymbolPath(
	amsNetId := '1.2.3.4.5.6',
	amsPort := 851,
	symbolPath := 'GVL_Process.Pressure',
	targetVariableName := 'MeasuredPressure'
);
```

Set `amsNetId := ''` for the local router. For data exposed under a device-defined numeric address,
use `ConfigureByIndex` with that device's index group and offset. `ReadWriteAdsVariableActivity` sends a single
combined ADS ReadWrite request (`ADSRDWRTEX`), which requires a target endpoint that implements combined ReadWrite:
ordinary PLC data variables support only separate read/write requests and reject ADS ReadWrite, so use `ConfigureByIndex`
for device-defined ReadWrite services and `ConfigureBySymbolPath` only when the target ADS device supports ReadWrite
on the resolved symbol. ADS recipes carry `amsNetId`,
`amsPort`, `adsTimeout` and `target` (read), `source` (write), or both `source` and `target` (read-write).
The two address forms are `symbolPath` or the pair `indexGroup` and `indexOffset`.

A symbol path is read to its index group and offset with `PLC_ReadSymInfoByName` (symbol info) at the start of each run.
Each run then sends the ADS request to that address, so no handle is kept across runs.
A write uses the complete value captured at its first working scan. A read updates its destination after
a complete successful request.
The ADS timeout applies to each request, including the symbol info read. Use `ExecutionTimeout` for a separate active
execution budget. After a stop request, keep advancing the workflow while it waits for any submitted ADS request.
A confirmed write can finish during stopping. A lost reply can leave the remote outcome unknown. A cancelled
read-write discards its reply, so the device may have applied the write while the target keeps its previous value.
Drain the activity before Online Change or disposal.

## Comparing workflow variables

Use `ConfigureWithValue` when the comparison should keep a snapshot of the reference value.
Pass a typed ST variable as the source of the snapshot. Use `ConfigureWithVariable` when the
right-hand value should be read from a named workflow variable each time the condition is evaluated.

Automatic comparison is the default. For a custom comparer used only during execution,
call `SetComparer` and keep the comparer alive while the condition uses it. Pass zero to
restore automatic comparison. For a persisted custom comparer, use the
[recipe binding methods](#loading-and-saving-workflow-configurations-json).

## Reading and inspecting variables

`GetVariableByName` returns a writable borrowed `GENERIC_VALUE` for a variable by its `name` (raising
`WorkflowVariableNotFoundException` if absent). Pass `localOnly := TRUE` to restrict the lookup to the
node's own storage, and `returnInitialValue := TRUE` to borrow the reset image instead of the current value.
`TryGetVariable` provides the same options without throwing and resets its `variable` output on `FALSE`.
Current and initial values are independent: modifying the current value does not change the reset image,
and modifying the reset image (`returnInitialValue := TRUE`) changes what future successful resets restore
and what JSON serialization writes as `initialValue` without changing the current value.

To inspect all variables declared directly on a step or workflow, iterate `index` from `0` to
`scope.VariableCount - 1` and call `scope.GetVariableByIndex(index := index, returnInitialValue := ..., name => variableName)`.
An out-of-range index raises an exception, and storage order is not a serialization guarantee.
Identical types share one canonical name when saved: a `BYTE` is written as `USINT`, and `WORD` as `UINT`.

<a id="migrating-condition-variables"></a>

## Moving condition variables to an activity or workflow

A condition cannot declare variables. Move declarations to the activity or workflow that should restore
them. For example, declare the variable on the activity that holds the condition:

```iecst
_Wait.CreateVariable(name := 'Limit', initialValue := initialLimit);
_Check.Configure(monitoredVariableName := 'Limit', referenceValue := initialLimit);
_Wait.Configure(condition := _Check);
```

A name on an activity is visible to its conditions and descendants. Check which operands resolve the name
after moving a declaration. Conditions keep configured operands and private fields for condition-specific
settings.

JSON recipes omit the `variables` field on a condition. The loader rejects any condition `variables` field,
including an empty legacy array, with a configuration error. Delete the field and move each declaration to
the chosen owner, then update every affected workflow variable name. A recipe written by an older version
must be corrected before loading; there is no compatibility mode.

Rebuild consumers of the workflow library against the updated interfaces.

## Building a dynamic or mixed workflow

Start with an empty `TOF_Workflow.Workflow` named `workflow`. Build once in the
owning PLC task, outside the TwinCAT lifecycle methods. This example creates a sequence
containing one delay step.

Use `WorkflowElementFactory.CreateElement` to give the workflow ownership at creation.
It returns a borrowed interface after registering the node. Pass the built-in qualified PLC type
name or supply an optional `IWorkflowElementFactory` to create application-specific elements.

```iecst
VAR
	element : TOF_Workflow.IWorkflowElement;
	sequence : TOF_Workflow.ISequenceActivity;
	delay : TOF_Workflow.IDelayActivity;
END_VAR
```

```iecst
element := TOF_Workflow.WorkflowElementFactory.CreateElement(
	typeName := 'TOF_Workflow.SequenceActivity',
	workflow := workflow
);
__QUERYINTERFACE(element, sequence);

element := TOF_Workflow.WorkflowElementFactory.CreateElement(
	typeName := 'TOF_Workflow.DelayActivity',
	workflow := workflow
);
__QUERYINTERFACE(element, delay);

delay.Interval := LTIME#1S;
sequence.AddChildActivity(activity := delay);
workflow.Configure(rootActivity := sequence);
```

Both queries use the interfaces of the named built-in types. The attachment calls use the
default ownership flags because the workflow already owns both elements.

### Transferring ownership directly

The same graph can be built with manual `__NEW` and explicit transfers. The following
example shows the successful path with local concrete pointers.

```iecst
VAR
	sequence : POINTER TO TOF_Workflow.SequenceActivity;
	delay : POINTER TO TOF_Workflow.DelayActivity;
END_VAR
```

```iecst
sequence := __NEW(TOF_Workflow.SequenceActivity(workflow := workflow));
TOF_Core.DynamicMemoryManager.EnsureAllocated(address := sequence);

delay := __NEW(TOF_Workflow.DelayActivity(workflow := workflow));
TOF_Core.DynamicMemoryManager.EnsureAllocated(address := delay);
delay^.Interval := LTIME#1S;

sequence^.AddChildActivity(activity := delay^, transferOwnership := TRUE);
workflow.Configure(rootActivity := sequence^, transferOwnership := TRUE);
```

Pass `transfer*Ownership := TRUE` when attaching a dynamically allocated node (`Configure`,
`AddChildActivity`, `AddChildCondition`, or `AddBranch`). Leave the flag at its default
`FALSE` for static FB fields, externally managed instances, and dynamic elements already created and
registered through `WorkflowElementFactory.CreateElement`.

Attachment methods validate all arguments, topology and ownership preconditions (including non-zero
`SelfAddress` and `SelfSize`) before the first `IWorkflow.RegisterDynamicElement` call. Passing
`transfer*Ownership := TRUE` for `0`, a static instance, or an element with zero address or size raises
`WorkflowConfigurationException`. On any non-OOM validation failure, each node stays with its current owner
and existing graph links remain valid. Multi-slot methods (`WhileActivity.Configure`, `IfElseActivity.Configure`,
`TryCatchActivity.Configure`, and `WaitAndPickActivity.AddBranch`) validate all slots first and then register
requested transfers sequentially via `IWorkflow.RegisterDynamicElement` before mutating links or fields; a
fatal allocation failure (OOM) remains latched for the owning PLC task boundary.

Once registration succeeds, the workflow owns those nodes even if inserting into a child list,
setting a parent link or running `OnInitializeVariables` on first root assignment subsequently fails.
A manually allocated node belongs to its creator until registration accepts it. The creator
must dispose of any such nodes it still owns after a failed build.

Custom composite descendants of `Activity` and `Condition` can support the same ownership flags in their own
attachment methods by calling the `PROTECTED FINAL` helper `ValidateChildOwnershipTransfer` during argument
validation and then calling `Workflow.RegisterDynamicElement(element := ...)` directly under
`IF transfer*Ownership THEN` after all validations pass and before mutating child fields or parent links.

### An interrupted build

Create every dynamic node through `WorkflowElementFactory.CreateElement` when the entire unfinished
graph needs to be cleaned up with one call to `workflow.Clear()`. Call `Clear()` in the build's
exception handler and discard borrowed references and cached variable descriptors. The factory attempts
to release the current allocation if it fails to validate or register it. The workflow releases its
registered nodes, detaches `RootActivity` and clears owned variables and `FailError`. To repeat an
installed graph after completion, use `RequestReset()`. If dynamic memory is exhausted during
construction, the fatal allocation failure remains latched for the owning PLC task boundary.

In a mixed graph, pass `transfer*Ownership := TRUE` only for dynamically allocated nodes and leave the default
`FALSE` for static fields, keeping static fields alive for as long as the graph uses them. Static
interconnected nodes require reinitialization after relocation during Online Change.

For a larger example with a custom activity and named variables, see
[DemoWorkflowController](../Sources/TwinCAT.OpenFramework.Samples/DynamicWorkflow/Classes/DemoWorkflowController.TcPOU).

## Migrating a Workflow subclass

Move the body of the former `OnConfigure()` override to the owner's explicit build
method and invoke it before publishing the workflow for use. If the subclass uses
`OnInitializeVariables` or the execution hooks, it may still use those overrides.

Use `Workflows.IsTransitionAllowed` to query the workflow state table and
`Workflows.GetAllowedTargetStateNames` to include the permitted targets in diagnostics.

## Loading and Saving Workflow Configurations (JSON)

`TOF_Workflow` implements `TOF_Core.ISerializable` independently of file format.
`TOF_JSON` adds JSON support through `JsonSerializationReader` and `JsonSerializationWriter`.

For a recipe that uses built-in types and needs no application bindings, pass the active
reader and the root node to `WorkflowLoader.LoadWorkflow`.

```iecst
rootNode := reader.ParseDocument(document := jsonDocument);
loadedWorkflow := loader.LoadWorkflow(reader := reader, rootNode := rootNode);
```

`LoadWorkflow` returns a new dynamic workflow. Release it with `TOF_Core.Memory.TryReleaseDynamicObject`
when finished. If loading fails, the loader disposes of the partial graph before propagating the failure.

Pass the optional arguments when the recipe needs application support.

| Argument | When to pass it |
| --- | --- |
| `elementFactory` (`IWorkflowElementFactory`) | The recipe names an application-specific activity or condition. The same factory can create nodes through `WorkflowElementFactory.CreateElement` when assembling the graph from ST. |
| `dependencyFactory` (`IWorkflowDependencyFactory`) | The recipe names a custom root workflow or an embedded task or comparer. The factory supplies a fresh instance. |
| `dependencyResolver` (`IWorkflowDependencyResolver`) | A task or comparer is stored by key. The resolver returns an existing instance that the application keeps alive. |

### Upgrading to `1.1.0.0` and migrating JSON v1 recipes

* **Full reinitialization required**: Upgrading an existing PLC application from `1.0.x` to `1.1.0.0`
  requires a full application reinitialization (reset/download). Do not migrate a live `1.0.x` variable
  dictionary across Online Change, because legacy borrowed PLC entries had no reset-image copy at
  `Address + Size`.
* **JSON v1 recipes**: Recipes that previously relied on `IWorkflowLoadVariableBinder` may reference
  variables without declaring them. Before loading, add the required `name`, `type`, and `initialValue`
  entries to the workflow-level `variables` array for PLC exchange and verify there is no unintended name
  shadowing in nested activities. Any unresolved variable requirement fails `LoadWorkflow` and rolls back
  the partial graph.

To save a workflow, call `writer.WriteDocument(source := workflow, document := jsonDocument)` on a
`JsonSerializationWriter`. Variable declarations store their `initialValue` for the next load.
Condition nodes omit `variables`; the loader rejects a condition that has this field, even as `[]`.
Activity nodes with an enabled execution budget store the optional LTIME field `executionTimeout` in v1.
Older recipes without that field load with the budget disabled. Custom node serializers using
`WorkflowSerialization.ReadNodeHeader` and `WriteNodeHeader` get the same behavior.

A task supplied directly through `InvokeTaskActivity.Configure` is available for execution. To save that
step in a recipe, use `IInvokeTaskActivity.BindExternalTask` for an application-owned task resolved by key, or
`IInvokeTaskActivity.BindEmbeddedTask` for a fresh dynamic task owned directly by that activity. Embedded tasks
implement `ISerializable`, are allowed on standalone activities (`Workflow = 0`), and need a dependency factory
when the recipe is loaded. Replacing the binding or destroying the activity in non-relocating `FB_exit`
triggers one attempt to release the owned task. Rebinding the currently owned instance is rejected.
A custom task activity that supports these recipe bindings implements `IInvokeTaskActivity`.

For a comparer used in a saved recipe, use `ICompareVariableCondition.BindExternalComparer` with a stable key
for an application-owned instance, or `ICompareVariableCondition.BindEmbeddedComparer` for a fresh dynamic
serializable instance owned directly by that condition. Standalone conditions (`Workflow = 0`) are permitted.
For `BindEmbeddedComparer`, `BindExternalComparer`, and `SetComparer`, any enclosing activity must be in
`PASSIVE_READY` and any associated workflow must have `Busy = FALSE`. Replacement (including via
`SetComparer(comparer := 0)`) or non-relocating destruction triggers one attempt to release the owned comparer.
Rebinding the currently owned instance is rejected. A custom comparison condition that supports these bindings
implements `ICompareVariableCondition`.

Finish outstanding work and end all borrows before replacing or disposing of an embedded dependency.
Updates in the owning PLC task install the new binding before attempting to release the old dependency.
If `TryReleaseDynamicObject` returns `FALSE`, deallocation remains unconfirmed and the new binding stays
in effect. Discard references to the old dependency after the attempt. During dependency callbacks, including
task lifecycle methods, `Compare`, `Serialize`, and `FB_exit`, do not reenter configuration or disposal of
the node or graph using or releasing the dependency.

When upgrading from a build that still had `IWorkflow.AttachEmbeddedDependency`, finish active work on the
old graph and fully reinitialize the application by reset or download. An Online Change across the ownership
change could preserve old registry entries alongside the new owners. Custom `IWorkflow` implementations
must remove `AttachEmbeddedDependency`. Custom implementations of `IInvokeTaskActivity` or `ICompareVariableCondition`
that accept `EMBEDDED` dependencies must manage direct ownership, self-rebind rejection, and non-relocating
`FB_exit` release themselves.
`InvokeTaskActivity` and `CompareVariableCondition` rely on inherited `{attribute 'no_assign'}` from
`WorkflowLifecycleObject` and `Condition` respectively (pending XAE Build 4026 compile verification).

To migrate a saved v1 node of type `TOF_Workflow.WaitVariableValueActivity`, change its
`type` to `TOF_Workflow.WaitConditionActivity` and keep its nested `condition` object.

To migrate an existing JSON v1 recipe, update every condition object whose `type` is
`TOF_Workflow.VariableHasValueCondition` to `TOF_Workflow.VariableEqualsValueCondition`.
Include conditions nested in activity branches and inside other conditions. Keep the
recipe version and the `variable` and `value` fields. Load the migrated recipe with the
updated library. In ST, replace `VariableHasValueCondition` and `IVariableHasValueCondition`
with `VariableEqualsValueCondition` and `IVariableEqualsValueCondition`.

Custom `Serialize` and `Deserialize` implementations can use `TOF_Workflow.WorkflowSerialization`
to write and read node headers, nested elements, literals and dependency bindings. Use the
`WorkflowSerialization.FIELD_*` constants for shared version 1 field names; element-specific field names
are local constants of their element classes. Use `WriteNodeHeader` and `ReadNodeHeader` for the common
fields. `ReadOwnedLiteral` hands the
caller a buffer to release after use. This buffer has its own lifetime, while a descriptor from
`TOF_Core.SystemAnyTypes.CreateAnyTypeByAny` refers to an existing PLC variable.

In custom deserializers that need graph services, query `IWorkflowDeserializationContext` from the
`context` passed to `Deserialize` with `__QUERYINTERFACE` and reject a missing or incompatible context.
When migrating from `IWorkflowLoader`, replace `BindDependency` with `BindTask` or `BindComparer`
and pass the target's recipe-binding interface. Rebuild ST clients that use the former interface.

For existing ST consumers, switch configuration helpers previously on `Workflows` to
`WorkflowSerialization` and rebuild against the updated library. [WorkflowSerialization declarations](../Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowSerialization.TcPOU)
