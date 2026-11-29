# Building a workflow

## Build and run a fixed procedure

`StaticWorkflowScenario` owns the `Workflow`, the sequence, the delay, and the assignment
as FB fields. The sequence is declared with `workflow := _Workflow`. The two steps
use `workflow := 0` and inherit that association when attached. Build once from the
owning PLC task during application initialization, outside the TwinCAT lifecycle methods.

```iecst
METHOD Build
_Workflow.DeclareVariable(name := 'Counter', initialValue := _InitialCounter);
_Wait.Interval := T#1S;
_SetCounter.Configure(targetVariableName := 'Counter', value := _CompletedCounter);
_Sequence.AddChildActivity(activity := _Wait);
_Sequence.AddChildActivity(activity := _SetCounter);
_Workflow.SetRootActivity(rootActivity := _Sequence);
```

`SetRootActivity` publishes the assembled sequence as the root at the end of `Build`.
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

* **Activities**: `SequenceActivity`, `WhileActivity` (single `Body : IActivity`), `IfElseActivity`, `WaitAndPickActivity`, `ParallelActivity`, `TryCatchActivity` + `CatchActivity`, `DelayActivity`, `WaitConditionActivity`, `WaitVariableValueActivity`, `AssignVariableActivity`, `InvokeTaskActivity` (supports `ConfigureEmbeddedTask` for tasks owned by the workflow and `ConfigureExternalTask` for existing tasks looked up by name).
* **Conditions**: `TrueCondition`, `NotCondition`, `CompositeCondition`, `VariableHasValueCondition`, `CompareVariableCondition` (supports `ConfigureEmbeddedComparer` / `ConfigureExternalComparer`, or compares numbers/strings/objects automatically with `GENERIC_VALUE.CompareTo` if no comparer is set).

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

In `MoveFromToActivity.OnStopping`, the first stopping `Execute` saves the time
remaining before the next coordinate change. The hook cancels and advances
the timer on the stopping path and returns `WORK_STOPPED` once the timer is no
longer running. Cancellation discards the run. A subsequent fresh start uses the
full interval. Coordinates keep the values written before stopping.
[MoveFromToActivity](../Sources/TwinCAT.OpenFramework.Samples/Workflow/Classes/MoveFromToActivity/MoveFromToActivity.TcPOU)

An ordinary exception takes the failure path. Use `OnFail` for immediate local
actions and `OnFailing` to drain pending operations. `TryCatchActivity` waits until
its Try child is passive and non-busy before handing a copied `ERROR` to Catch and
starting recovery. Design recovery for the effects that Try may have already applied.
The owning task continues calling `Execute` and performs task-boundary exception
cleanup. A terminal allocation failure propagates through that boundary.

For a borrowed `ITask`, `InvokeTaskActivity` has exclusive lifecycle control of
the same task instance during its run. Keep the task alive and leave its lifecycle
calls to that activity. During suspension the adapter advances the task toward its
final result without issuing Cancel. During cancellation it requests Cancel once
and continues driving the task until it can read the final result.

## Declaring a local variable in a workflow

`Workflow`, `Activity`, and `Condition` all implement `IDeclaredVariableContainer`.
During setup, pass a typed PLC variable holding the starting value (that local variable
only needs to exist during `DeclareVariable`, because its value is copied):

```iecst
VAR
	initialRetryCount : UINT;
END_VAR
```

```iecst
_Sequence.DeclareVariable(name := 'RetryCount', initialValue := initialRetryCount);
```

The sequence stores both the current value and a separate copy of the starting value.
Use `TryGetVariable` to get a pointer/reference to the variable while it runs (inner steps
can see variables declared on enclosing steps). Every time `_Sequence` resets, the value
is reset back to its starting value at the same memory address; resetting a single child
step inside a loop leaves `_Sequence`'s counter intact across loop iterations. Variables
declared on a `Condition` reset together with the step that owns that condition.

To link an existing external PLC signal instead of copying a value, use
`BindPlcVariable`. Declared variables and PLC bindings share the same name scope on that
step, so duplicate names throw an error. Basic numeric types, bit types, dates/times,
strings, and `BOOL` are supported (strings keep the declared max length of the initial
variable).

## Declaring and reading an array

`DeclareArray` takes a pointer to a table of `__SYSTEM.AnyType` descriptions (one per
array item) and the number of items (`elementCount > 0`). Make sure all referenced
variables stay alive during the `DeclareArray` call — the workflow copies all values
into its own storage.

```iecst
VAR
	firstLimit : UINT := 2;
	secondLimit : UINT := 5;
	elements : ARRAY [0..1] OF __SYSTEM.AnyType;
END_VAR
```

```iecst
elements[0] := TOF_Workflow.Workflows.GetValueDescriptor(value := firstLimit);
elements[1] := TOF_Workflow.Workflows.GetValueDescriptor(value := secondLimit);
_Sequence.DeclareArray(name := 'RetryLimits', initialValues := ADR(elements[0]), elementCount := 2);
```

Every item in the array must have the same PLC type and byte size (including string max
length). Call `GetDeclaredElement` to get a writable reference to one array item by
name and zero-based index. Even a 1-item array keeps its array shape. Looking up the
variable by name without an index returns the whole array block, so use indexed access
for reading or writing single elements.

To inspect all declared variables on a step or condition, set `position := 0` and keep
calling `ReadNextDeclaration` until it returns `FALSE` (this skips bound external PLC
signals). `ElementType` gives the exact TwinCAT type (for example `BYTE` vs `USINT`),
`ElementSize` gives its byte size, and `IsArray` distinguishes a single value from a
1-item array. To read each starting element from `0` to `ElementCount - 1`, pass a
matching destination variable wrapped with `Workflows.GetValueDescriptor(value := destination)`
to `CopyInitialElement`.

## Building a dynamic or mixed workflow

This example creates a sequence containing one delay step. The sequence controls the
order in which its child steps run, and the `Workflow` owns and frees the memory of both
dynamically created blocks. You follow the same steps whether you create blocks in code
or load them from a recipe.

When creating steps from type names in a recipe (such as JSON), call
`Workflows.CreateElement`. Pass your `Workflow` and an optional
`IWorkflowElementFactory` (for your own custom step or condition types). It creates the
object, registers it in the workflow automatically, and returns an interface you can cast,
configure, and attach to a parent step (`SequenceActivity`, etc.). The code below shows
how to do the same thing directly with `__NEW`.

Start with an empty `Workflow` dedicated to this build. Run this setup code once from
the workflow's own PLC task, outside `FB_init`/`FB_exit`/`FB_reinit`. Below, `workflow`
is your `TOF_Workflow.Workflow` variable, and `sequence` / `delay` are local pointers.

```iecst
VAR
	sequence : POINTER TO TOF_Workflow.SequenceActivity;
	delay : POINTER TO TOF_Workflow.DelayActivity;
END_VAR
```

```iecst
sequence := __NEW(TOF_Workflow.SequenceActivity(workflow := workflow));

IF sequence = 0 THEN
	TOF_Core.DynamicMemoryManager.RaiseAllocationFailure();
END_IF

workflow.RegisterChild(child := sequence^);
delay := __NEW(TOF_Workflow.DelayActivity(workflow := workflow));

IF delay = 0 THEN
	TOF_Core.DynamicMemoryManager.RaiseAllocationFailure();
END_IF

workflow.RegisterChild(child := delay^);
delay^.Interval := T#1S;
sequence^.AddChildActivity(activity := delay^);
workflow.SetRootActivity(rootActivity := sequence^);
```

Call `RegisterChild` right after `__NEW` for every new step or condition. If it raises,
discard the local pointer. Before ownership transfers, `RegisterChild` attempts to
release the instance. Terminal allocation failure can also surface after registration,
when the instance already belongs to the workflow. Once registered, configure the block
through the pointer, attach
it to its parent (`AddChildActivity`), and finally set the root (`SetRootActivity`). After
that, you can start the workflow and run it cyclically.

### An interrupted build

If setup, adding a node, or initializing the root throws an error, any nodes
registered earlier still belong to the workflow. You can clean up this unfinished
build with `DisposeDynamicChildren()` and stop using any old pointers to it. Note
that `DisposeDynamicChildren()` clears the whole workflow — including its root and
variable bindings — so only call it when abandoning the entire workflow. If the PLC
runs out of dynamic memory during construction, the global out-of-memory flag is set
and `RaiseIfAllocationFailed()` at the end of the cycle will stop the task safely.

In a mixed graph, register dynamically created nodes with `RegisterChild()` and keep
the static fields alive for as long as the graph uses them. Static interconnected nodes
require reinitialization after relocation during Online Change.

For a larger example with a custom activity and named variables, see
[DemoWorkflowController](../Sources/TwinCAT.OpenFramework.Samples/Workflow/Classes/DemoWorkflowController.TcPOU).

## Migrating a Workflow subclass

Move the body of the former `OnConfigure()` override to the owner's explicit build
method and invoke it before publishing the workflow for use. If the subclass uses
`InitializeVariables` or the execution hooks, it may still use those overrides.

## Loading and Saving Workflow Configurations (JSON)

`TOF_Workflow` implements `TOF_Core.IConfigurationSerializable` independently of file format, and `TOF_JSON` adds JSON support (`JsonConfigurationReader` and `JsonConfigurationWriter`):

* **Saving**: pass a `TOF_Workflow.Workflow` and a `TOF_Core.JSON_DOCUMENT` to `JsonConfigurationWriter.Serialize(source := workflow, document := jsonDocument)`. Variables save their starting `initialValue`, not temporary runtime values.
* **Loading**: parse the text with `JsonConfigurationReader.Parse(document := jsonDocument)` to get a root `TOF_Core.CONFIGURATION_NODE`, then call `TOF_Workflow.WorkflowLoader.Load(reader := reader, root := rootNode, factory := ..., dependencyFactory := ..., resolver := ..., binder := ...)`.
  * `Load` creates a new dynamic `Workflow` object that you own — remember to free it with `TOF_Core.Memory.TryReleaseDynamicObject` when you are done with it.
  * Optional helpers (`IWorkflowElementFactory`, `IWorkflowDependencyFactory`, `IWorkflowDependencyResolver`, `IWorkflowVariableBinder`) let you supply custom steps/conditions, embedded tasks/comparers, named external tasks/comparers, and external PLC variable bindings.
  * Required PLC variable bindings and embedded helpers are checked before returning; if anything fails, `Load` automatically frees the partially built workflow.
