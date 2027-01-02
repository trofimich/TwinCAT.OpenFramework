# Workflow: current status and implementation contracts

<a id="workflow-nothrow-catch-boundaries-2027-01-01"></a>

## 2027-01-01. Simplifying workflow catch boundaries using non-throwing `GetLastException` / `ToError` (`1.1.0.0`)

With owner approval (2027-01-01), building on the explicit non-throwing `IReadOnlyException.ToError` contract
([Exceptions.md](Exceptions.md#toerror-nothrow-and-logmanager-snapshot-2027-01-01)) and unconditional shared
`SystemException` stack copying in `LogManager.TryLogException`
([Core.md](Core.md#logmanager-unconditional-system-snapshot-2027-01-01)), diagnostic capture at workflow catch
boundaries was simplified without changing public signatures:

- **`Workflow.handleWorkflowException` and `IWorkflow.FailError`:**
  - Removed `Clone()` stabilization (`clonedObject`, `stabilizedException`, `snapshotAvailable`),
    `__TRY ... __CATCH ... __ENDTRY`, and the `"Workflow exception diagnostics are unavailable"` fallback branch
    (`_FailError.FillSingle` with `EPOCH` timestamps + `LogManager.TryLogMessage`).
  - `handleWorkflowException` now directly clears `_FailError`, retrieves the exception via non-throwing
    `ExceptionManager.GetLastException`, snapshots it via non-throwing `ToError(targetError := _FailError,
    severity := ERROR)`, and logs via `LogManager.TryLogException`. Eliminating `Clone()` removes an unnecessary heap
    allocation at the workflow boundary when dynamic memory is exhausted.
  - Updated `IWorkflow.FailError` DocGen to remove the obsolete diagnostic-conversion fallback sentence.
- **`TryCatchActivity.capturePendingError` and `ParallelActivity.recordStopFailure`:**
  - Removed `__TRY ... __CATCH ... __ENDTRY` around `GetLastException` + `ToError`, retaining only the lightweight
    `IF NOT *.HasError THEN *.FillSingle(...)` safeguard.
- **Preserved `Clone()` boundary:** `Activity.handleExecutionException` intentionally retains `Clone()` for
  non-dynamic exceptions because it invokes `OnFail` and `OnFailing` hooks before rethrowing via
  `ExceptionManager.Throw`.

<a id="workflow-failerror-catch-boundaries-2027-01-01"></a>

## 2027-01-01. Moving `FailError` to `IWorkflow` and keeping durable error snapshots at catch boundaries (`1.1.0.0`)

With owner approval (2027-01-01), `FailError` was removed from `IWorkflowLifecycle` and `WorkflowLifecycleObject`
(`Activity`), so durable `TOF_Core.ERROR` snapshots exist only at explicit catch boundaries (`IWorkflow.FailError`
and `ICatchActivity.CaughtError`):

- **Motivation**: Embedding `TOF_Core.ERROR` in every `Activity` and running `ToError` on every node during exception
  unwinding added per-activity memory footprint and redundant work, even though activities are designed to execute
  inside a `Workflow` and propagate failures upward through a single channel (exceptions).
- **Moved and removed APIs**:
  - Removed `PROPERTY FailError : REFERENCE TO TOF_Core.READ_ONLY_ERROR` from `IWorkflowLifecycle` and
    `WorkflowLifecycleObject`, together with `WorkflowLifecycleObject._FailError`,
    `WorkflowLifecycleObject.CaptureExecutionException`, and
    `WorkflowLifecycleObject.CaptureExecutionExceptionInto` (the workflow-boundary capture lives directly in
    `Workflow.handleWorkflowException`).
  - Moved `PROPERTY FailError : REFERENCE TO TOF_Core.READ_ONLY_ERROR` (`{attribute 'monitoring' := 'call'}`) to
    `IWorkflow`, preserving the existing member GUID `{cbaee25a-2751-4732-b020-6d6c3a3af683}` and Get GUID
    `{e1c5ea6d-a4fc-4699-ba7c-eb521f2d18ac}`.
  - Moved `{attribute 'hide'} _FailError : TOF_Core.ERROR` onto `Workflow` and preserved `Workflow.FailError` GUIDs
    (`{e7a8b006-53f5-4707-ae65-96e34a954950}` / `{241dbeba-018c-4dcc-ae83-a41da8c0e1e7}`).
- **Execution and diagnostic contracts**:
  - Activities are designed to execute inside a `Workflow` (not standalone outside a workflow). `Activity.handleExecutionException`
    stabilizes a non-dynamic native exception once via `Clone()` inside `__TRY ... __CATCH` (zero allocations/cloning
    on ancestors for already-dynamic exceptions), calls `OnFail` and `OnFailing`, transitions to `ACTIVE_FAILING` or
    `PASSIVE_FAILED`, and propagates the exception upward without `ToError` conversion on intermediate nodes.
  - `Workflow.FailError` returns `_FailError` directly (no fallback to `_RootActivity.FailError`).
    `Workflow.RequestStart` clears `_FailError` only after `_RootActivity.RequestStart()` returns `TRUE` (removing
    the stack-local `previousError : TOF_Core.ERROR` copy/rollback); refusal or veto preserves `_FailError`, while
    an exception is caught at the boundary and replaces `_FailError`. `Workflow.finishRootResetStep` clears
    `_FailError` and restores variables once `_RootActivity.State = PASSIVE_READY`.
  - `ParallelActivity` and `InvokeTaskActivity` preserve combined stop-failure diagnostics (`; initial error: ...`)
    using a lightweight scalar `_InitialFailureMessage : TOF_Core.ERROR_MESSAGE` captured in `PROTECTED FINAL OnFail`
    (`exception.GetMessage()`) and cleared on start/reset/throw. `ParallelActivity.throwBranchFailure` formats
    `reason (child.Name)` directly without reading `child.FailError`.
- **Compatibility (breaking change in `1.1.0.0`)**:
  - External callers reading `activity.FailError` must migrate to `workflow.FailError` or `catchActivity.CaughtError`.
  - External direct `IWorkflow` implementations must implement `FailError` (if not extending `Workflow`); direct
    `IActivity` implementations no longer implement `FailError`; `WorkflowLifecycleObject` descendants calling
    `CaptureExecutionException` or `CaptureExecutionExceptionInto` must retrieve and convert exceptions directly
    at their own catch boundary.
  - Instance layout of `WorkflowLifecycleObject`, `Workflow`, `Activity`, `ParallelActivity`, and `InvokeTaskActivity`
    changes; upgrading from earlier versions requires full application reinitialization.

<a id="workflow-configure-rename-2027-01-01"></a>

## 2027-01-01. Renaming `IWorkflow.SetRootActivity` / `Workflow.SetRootActivity` to `Configure` (`1.1.0.0`)

With owner approval (2027-01-01), `IWorkflow.SetRootActivity` and `Workflow.SetRootActivity` were renamed to
`Configure` to align with the other `Configure(...)` methods across `TOF_Workflow` and the `Configured` property:

- **Renamed APIs** (existing GUIDs and signatures preserved):
  - `IWorkflow.Configure(rootActivity : IActivity; transferOwnership : BOOL := FALSE)`
    (GUID `{f5f43f5f-59be-4ac4-a3f8-50bd5d2a40e8}`).
  - `Workflow.Configure` (`METHOD FINAL Configure`,
    `rootActivity : IActivity; transferOwnership : BOOL := FALSE`,
    GUID `{c98e2b1c-fc8c-4d20-ba30-5596dcd42dcd}`).
- **Unchanged**: validation order, ownership transfer, exception-safety contracts, `OnInitializeVariables`,
  `WorkflowSerialization.FIELD_ROOT`, and the JSON v1 recipe format.
- **Compatibility (breaking change in `1.1.0.0`)**: external callers and custom `IWorkflow` implementations must
  rename `SetRootActivity` to `Configure` and rebuild against the updated `TOF_Workflow` library. Earlier entries
  below retain `SetRootActivity` as historical context.

<a id="workflow-iloopcontrol-upward-channel-2027-01-01"></a>

## 2027-01-01. Public `ILoopControl` upward loop-control channel (`1.1.0.0`)

With owner approval (2027-01-01), the staged `ACTIVITY_COMPLETION_REASON` / `PublishLoopControl` /
`ReceiveChildLoopControl` mechanism was removed and replaced by a direct upward `ILoopControl` channel:

- **Removed APIs**: `ACTIVITY_COMPLETION_REASON` (`Activities/Enums/ACTIVITY_COMPLETION_REASON.TcDUT`),
  `IExclusiveCompositeActivity.ReceiveChildLoopControl`, `Activity.PublishLoopControl`,
  `Activity.StageChildLoopControl`, `Activity.exchangeLoopControlReason`, and
  `Activity.throwInvalidLoopControlPath`.
- **New public interface `ILoopControl`** (`Activities/LoopControl/ILoopControl.TcIO`, `EXTENDS IActivity`):
  - Exposes parameterless `HandleBreakLoop` and `HandleContinueLoop`.
  - No `childActivity` parameter is required: checking `State = ACTIVE_RUNNING` and `CurrentActivity <> 0`
    (or `_CurrentActivity = _Body` in loops) is sufficient in the single-task execution model.
- **Composite and loop implementations**:
  - `ExclusiveCompositeActivity` implements `IExclusiveCompositeActivity, ILoopControl` with public non-`FINAL`
    `HandleBreakLoop` and `HandleContinueLoop`. Both validate `State = ACTIVE_RUNNING` and `CurrentActivity <> 0`,
    resolve `ILoopControl` on `_ParentActivity` (else raise `WorkflowConfigurationException` with
    `"No enclosing loop"`), forward upward first, and set `_LoopControlTriggered := TRUE` only after the upward
    call returns without throwing (preserving post-failure state, including inside `TryCatchActivity`).
  - `ExclusiveCompositeActivity.AdvanceChildRunning` resets `_LoopControlTriggered := FALSE` on entry and before
    returning, and reports `VAR_OUTPUT loopControlTriggered : BOOL` when the child finishes with `WORK_COMPLETED`.
    `SequenceActivity` stops advancing to the next child when `loopControlTriggered` is `TRUE`; single-branch
    composites (`IfElseActivity`, `CatchActivity`, `TryCatchActivity`, `WaitAndPickActivity`) omit the optional
    output.
  - `ForActivity` and `WhileActivity` override `HandleBreakLoop` and `HandleContinueLoop` as `METHOD FINAL`
    without calling `SUPER^`, validate `State = ACTIVE_RUNNING AND_THEN _Body <> 0 AND_THEN _CurrentActivity = _Body`,
    and record `_BreakRequested : BOOL` on `HandleBreakLoop` (cleared on `startRunning`, `OnResetting`, and when
    consumed on `WORK_COMPLETED`).
  - `ParallelActivity` implements `IParallelActivity, ILoopControl, TOF_Core.ISerializable` with `METHOD FINAL`
    `HandleBreakLoop` and `HandleContinueLoop` that raise `WorkflowConfigurationException` with
    `"Parallel is a loop-control boundary"`.
  - `LoopControlActivity` provides `METHOD PROTECTED FINAL ResolveParentLoopControl : ILoopControl`; `BreakActivity`
    and `ContinueActivity` call `ResolveParentLoopControl().HandleBreakLoop()` / `HandleContinueLoop()` in
    `OnRunning` and return `WORK_COMPLETED`.
- **Compatibility (breaking change in `1.1.0.0`)**:
  - External custom loops (`ILoopActivity`) must override `HandleBreakLoop` and `HandleContinueLoop` instead of
    inspecting `ACTIVITY_COMPLETION_REASON`.
  - External custom loop-control leaves must resolve `ILoopControl` on `ParentActivity` and call `HandleBreakLoop`
    or `HandleContinueLoop` instead of `Activity.PublishLoopControl`.
  - Callers of `ExclusiveCompositeActivity.AdvanceChildRunning` that bound `loopControl =>` must switch to
    `loopControlTriggered =>` (`BOOL`).
  - Online Change / memory: only scalar `BOOL` flags (`_LoopControlTriggered`, `_BreakRequested`) are stored,
    with no dynamic allocations or self-address bindings.

<a id="workflow-public-single-register-dynamic-element-2027-01-01"></a>

## 2027-01-01. Public single-parameter `IWorkflow.RegisterDynamicElement` and pre-registration validation (`1.1.0.0`)

With owner approval (2027-01-01), superseding the `INTERNAL` three-parameter `RegisterDynamicElement` and
`*Transfer*OwnershipIfRequested` portion of
[2026-12-31](#workflow-ownership-on-attachment-and-clear-2026-12-31):

- **Public single-parameter `IWorkflow.RegisterDynamicElement`**:
  - `IWorkflow.RegisterDynamicElement` (GUID `{daa93ef1-488d-4258-915c-978eb1acbd9e}`) is now public (no
    `INTERNAL`) with a single parameter `VAR_INPUT element : IWorkflowElement; END_VAR`.
  - `Workflow.RegisterDynamicElement` (GUID `{d5ebe690-8ae4-4f6f-8bba-5616c293b52c}`) drops `{attribute 'hide'}`
    and removes `stageDynamicChildIfAbsent` (`{274c8acc-a07a-4739-8c3c-09c3acde1930}`), the 3-slot candidate array,
    two-phase borrowed staging, `__TRY/__CATCH` tail rollback, and the `SetGeneric` commit loop.
  - Behavior: `element = 0` or `NOT element.IsDynamicInstance` is a no-op; missing or foreign `Workflow` raises
    `WorkflowAttachmentException`; zero `SelfAddress` or `SelfSize` raises `WorkflowConfigurationException`;
    duplicate `SelfAddress` in `_DynamicChildren` is an idempotent no-op; otherwise directly calls
    `_DynamicChildren.AppendGeneric(..., STORE_ORIGINAL_REFERENCE_AND_OWNS_MEMORY)` followed by diagnostic logging
    inside `__TRY ... __CATCH` (logging failure does not undo accepted ownership).
  - Rationale: Terminal OOM is fatal at the PLC task boundary, so two-phase batch rollback for partial OOM
    registration is unnecessary complexity once all non-OOM checks run up front.
- **Pre-registration validation of `SelfAddress` and `SelfSize`**:
  - `WorkflowElementHelper.ValidateElementOwnershipTransfer` now checks `element.SelfAddress = 0 OR_ELSE
    element.SelfSize = 0` right after `NOT element.IsDynamicInstance` and throws
    `WorkflowConfigurationException` (with `argumentName`, `sourceClassName`, `sourcePOUName`).
  - All non-OOM ownership checks therefore execute before the first `RegisterDynamicElement` call in
    `Workflow.SetRootActivity` and all 11 standard composites (including multi-slot `IfElseActivity`,
    `WhileActivity`, `TryCatchActivity`, and `WaitAndPickActivity`).
- **Removed forwarding helpers and retained validator**:
  - Removed `WorkflowElementHelper.TransferElementOwnershipIfRequested`,
    `Activity.TransferChildOwnershipIfRequested`, and `Condition.TransferChildOwnershipIfRequested`; callers now
    call `RegisterDynamicElement(element := ...)` directly under `IF transfer*Ownership THEN`.
  - Retained `PROTECTED FINAL` `Activity.ValidateChildOwnershipTransfer` and
    `Condition.ValidateChildOwnershipTransfer` so external custom composites reuse the library's `INTERNAL`
    `WorkflowElementHelper` topology and ownership checks without duplicating them.
- **Compatibility (breaking change in `1.1.0.0` relative to `9bd03334`)**:
  - External `IWorkflow` implementations must expose the public single-parameter `RegisterDynamicElement` and
    rebuild. External `Activity`/`Condition` descendants that called `TransferChildOwnershipIfRequested` must
    switch to direct `Workflow.RegisterDynamicElement(element := ...)` under `IF transfer*Ownership THEN`.
  - Public signatures of the 12 attachment methods, `Workflow.Clear`, `WorkflowElementFactory.CreateElement`, and
    JSON v1 remain unchanged.

<a id="workflow-ownership-on-attachment-and-clear-2026-12-31"></a>

## 2026-12-31. Dynamic element ownership transfer on attachment and `Workflow.Clear` (`1.1.0.0`)

With owner approval (2026-12-31), superseding public `IWorkflow.RegisterDynamicElement` and
`Workflow.DisposeDynamicChildren`, dynamic workflow element ownership is now transferred directly through named
`BOOL := FALSE` parameters on attachment methods (or upfront via `WorkflowElementFactory.CreateElement`), and
`Workflow.DisposeDynamicChildren` was renamed to `Workflow.Clear` (preserving GUID
`{6b69ccba-15f0-48cc-974c-9c24c24bc45d}`):

- **Attachment ownership parameters (`: BOOL := FALSE`)**:
  - `IWorkflow.SetRootActivity` / `Workflow.SetRootActivity`: `transferOwnership`
  - `ISequenceActivity.AddChildActivity` / `SequenceActivity.AddChildActivity`: `transferOwnership`
  - `IParallelActivity.AddChildActivity` / `ParallelActivity.AddChildActivity`: `transferOwnership`
  - `ICompositeCondition.AddChildCondition` / `CompositeCondition.AddChildCondition`: `transferOwnership`
  - `INotCondition.Configure` / `NotCondition.Configure`: `transferOwnership`
  - `IWaitConditionActivity.Configure` / `WaitConditionActivity.Configure`: `transferOwnership`
  - `ICatchActivity.Configure` / `CatchActivity.Configure`: `transferOwnership` (after `recoveryActivity : IActivity := 0`)
  - `IForActivity.Configure` / `ForActivity.Configure`: `transferBodyOwnership` (after `step : DINT := 1`)
  - `IWhileActivity.Configure` / `WhileActivity.Configure`: `transferConditionOwnership`, `transferBodyOwnership`
  - `ITryCatchActivity.Configure` / `TryCatchActivity.Configure`: `transferTryActivityOwnership`, `transferCatchActivityOwnership`
  - `IWaitAndPickActivity.AddBranch` / `WaitAndPickActivity.AddBranch`: `transferConditionOwnership`, `transferActivityOwnership`
  - `IIfElseActivity.Configure` / `IfElseActivity.Configure`: `transferConditionOwnership`, `transferTrueActivityOwnership`, `transferFalseActivityOwnership`
- **Validation, exception-safety ordering, and lifetime**:
  - All arguments and topology rules (`PASSIVE_READY`, cycles, single parent, occupied slots, distinctness, and
    same non-zero `Workflow`) are validated before any ownership transfer or graph mutation. Passing
    `transfer*Ownership = TRUE` for `0` or a static instance (`NOT element.IsDynamicInstance`) raises
    `WorkflowConfigurationException` without mutating the graph or releasing the element; `FALSE` leaves ownership
    unchanged (for static nodes, externally owned instances, or elements already registered by
    `WorkflowElementFactory.CreateElement`).
  - In `Workflow.SetRootActivity`, `transferOwnership` validation runs before the `IF _RootActivity = rootActivity`
    early exit, and `Busy` / `PASSIVE_SUSPENDED` rejection applies whenever changing the root or requesting
    `transferOwnership = TRUE` (supporting idempotent ownership transfer for an already installed dynamic root when
    not busy or suspended). Ownership transfers after root validation and before `OnInitializeVariables` on first
    assignment so a hook failure keeps the root registered for `Workflow.Clear` / `FB_exit` while allowing retry.
  - Ownership registration runs after argument and topology checks and before mutating child lists, parent links,
    or child fields. A zero `SelfAddress` or `SelfSize` raises `WorkflowConfigurationException` during
    registration. A validation or registration failure leaves previous registrations and current owners intact.
    `WhileActivity.Configure`, `IfElseActivity.Configure`, `TryCatchActivity.Configure` and
    `WaitAndPickActivity.AddBranch` register all requested transfers together.
  - Once the registry accepts ownership, its entries survive subsequent graph-mutation or hook failures. Replaced
    dynamic elements also remain owned until `Clear()` or non-relocating `FB_exit`. The caller is responsible
    for manual `__NEW` instances until they are registered. `WorkflowElementFactory.CreateElement` registers
    from creation and attempts release if its validation or registration fails.
- **Internalized registration and custom composite support**:
  - `IWorkflow.RegisterDynamicElement` is now `METHOD INTERNAL`. Per Build 4026 compiler rules (which require public
    visibility on concrete FB methods implementing interface members; see
    [Tasks decision](Tasks.md#filesystem-and-online-change)), `Workflow.RegisterDynamicElement` is marked
    `{attribute 'hide'} METHOD FINAL`. The internal method accepts up to three candidates. It stages new addresses
    as borrowed list entries, removes that tail on failure and commits by replacing the same addresses with
    owning descriptors. Duplicate registrations are idempotent and diagnostics run after the whole transfer.
  - `WorkflowElementHelper` provides `ValidateElementOwnershipTransfer` and `TransferElementOwnershipIfRequested`, and
    base `Activity` and `Condition` expose `PROTECTED FINAL` helpers `ValidateChildOwnershipTransfer` and
    `TransferChildOwnershipIfRequested` (`Service methods\`) for external custom composite activities and conditions.
  - `Workflow.Clear()` replaces `Workflow.DisposeDynamicChildren()` on `Workflow` (not on `IWorkflow`), preserving
    unconditional no-throw `releaseDynamicChildren()` semantics (`_RootActivity := 0`, `_VariablesInitialized := FALSE`,
    `_VariableStorage.Clear()`, `_FailError.Clear()`, `_DynamicChildren.Clear()`).
- **Compatibility (breaking change in `1.1.0.0`)**:
  - External callers of `RegisterDynamicElement` and `DisposeDynamicChildren` must migrate to
    `transfer*Ownership := TRUE` on attachment methods (or `WorkflowElementFactory.CreateElement`) and
    `Workflow.Clear()`. Custom implementations of the 12 updated interfaces must adopt the new default parameters
    and rebuild. JSON v1 recipes and `WorkflowSerialization` / `WorkflowLoader` formats are unchanged.

<a id="workflow-direct-embedded-ownership-2026-12-31"></a>

## 2026-12-31. Removing `IWorkflow.AttachEmbeddedDependency` and direct ownership of embedded dependencies (`1.1.0.0`)

Superseding the `AttachEmbeddedDependency` portion of
[2026-12-05](#workflow-interface-consolidation-2026-12-05), `IWorkflow.AttachEmbeddedDependency` was removed from
`IWorkflow` and `Workflow`. Exclusive ownership of `EMBEDDED` dependencies now lives directly in
`InvokeTaskActivity` (`TOF_Tasks.ITask`) and `CompareVariableCondition` (`TOF_Core.IComparer`).

- **Motivation**: Keeping `EMBEDDED` dependencies in `Workflow._DynamicChildren` broke direct element ownership,
  created dangling references on static elements after `Workflow.DisposeDynamicChildren()`, retained replaced
  dependencies until workflow disposal, and prevented standalone `Workflow = 0` embedded bindings.
- **Direct ownership and cleanup**:
  - `_BindingKind = DEPENDENCY_BINDING_KIND.EMBEDDED` together with non-zero `_Task` / `_Comparer` is the single
    source of truth for ownership (no extra owner flags or global uniqueness registry).
  - Private no-throw helpers `InvokeTaskActivity.releaseEmbeddedTask` and
    `CompareVariableCondition.releaseEmbeddedComparer` detach the reference, clear `_Task`/`_Comparer`,
    `_BindingKind`, and `_ExternalKey`, and call `TOF_Core.Memory.TryReleaseDynamicObject(instance := ...)`.
  - `FB_exit` calls these helpers only when `NOT bInCopyCode`; Online Change relocation (`bInCopyCode = TRUE`)
    preserves ownership of the live dynamic dependency for the copied instance.
  - Disposing registered dynamic elements through `Workflow.Clear` or non-relocating `FB_exit` invokes their
    `FB_exit`, which attempts to release any owned embedded dependency. Static elements attempt release upon
    rebinding or in their own `FB_exit(bInCopyCode := FALSE)`.
- **Binding and exception-safety contract**:
  - `BindEmbeddedTask` and `BindEmbeddedComparer` allow standalone elements (`Workflow = 0`), symmetrically with
    `BindExternal*`, `Configure`, and `SetComparer`. Both `Bind*Task` methods, both `Bind*Comparer` methods,
    and `SetComparer` require `Busy = FALSE` on any associated workflow. The comparer methods also require
    `PASSIVE_READY` from the enclosing activity when one is present.
  - Callers transfer a fresh, exclusively owned dynamic instance implementing `TOF_Core.ISerializable` (not the
    element itself or its owning workflow). There is no cross-node uniqueness tracking.
  - Self-rebinding the currently owned `EMBEDDED` instance is rejected with `WorkflowConfigurationException` without
    mutation or release in `bindTask`, `Configure`, `bindComparer`, and `SetComparer` (when nonzero).
  - Validate before changing the binding. Save the previous owned reference locally, update the binding fields
    in sequence in the owning PLC task, then make one no-throw attempt to release the previous instance through
    `TryReleaseDynamicObject`. This includes `SetComparer(comparer := 0)`. If release returns `FALSE`, physical
    deallocation remains unconfirmed and the new binding stays in effect. Discard all references to the previous
    dependency after the attempt.
  - Finish outstanding dependency work and end all borrows before replacing or disposing of an embedded instance.
    Dependency callbacks, including task lifecycle methods, `Compare`, `Serialize`, and `FB_exit`, must avoid
    reentering configuration or disposal of the node or graph that uses or releases the dependency.
  - Existing JSON v1 recipes load through the same `WorkflowLoader` and `WorkflowSerialization` interfaces.
- **Compatibility (breaking change in `1.1.0.0`)**:
  - Finish active work on the old graph and fully reinitialize the application by reset or download to migrate
    from a build with `IWorkflow.AttachEmbeddedDependency`. An Online Change across the ownership change could
    preserve old registry entries alongside the new owners. External implementations of `IWorkflow` must
    remove `AttachEmbeddedDependency`, and consuming projects must rebuild.
  - Custom implementations of `IInvokeTaskActivity` or `ICompareVariableCondition` that accept `EMBEDDED`
    dependencies must manage direct ownership, self-rebind rejection, and non-relocating `FB_exit` release
    themselves.
  - `InvokeTaskActivity` and `CompareVariableCondition` rely on inherited `{attribute 'no_assign'}` from
    `WorkflowLifecycleObject` and `Condition` respectively (pending XAE Build 4026 compile verification).

<a id="workflow-owned-variables-only-2026-12-30"></a>

## 2026-12-30. Owned-only variable model and redesigned `IVariableScope` (`1.1.0.0`)

With owner approval (2026-12-30), borrowed external PLC variable bindings were removed from `TOF_Workflow` and
`IVariableScope` / `VariableStorage` were redesigned around owned variables only:

- **Removed APIs**: `IVariableScope.CreatePlcBoundVariable`, `IVariableScope.TryRebindPlcVariable`,
  `IVariableScope.GetOwnedVariableValue`, `IVariableScope.ReadNextVariableDeclaration`,
  `Workflow.OnReinitVariables` (and its call in `Workflow.FB_reinit`), `IWorkflowLoadVariableBinder`
  (`Configuration\IWorkflowLoadVariableBinder.TcIO`), and the `variableBinder` parameter of
  `WorkflowLoader.LoadWorkflow`.
- **Motivation**: Owned variables provide clean ownership, JSON serialization/deserialization, and deterministic
  in-place `Reset` semantics, whereas borrowed PLC bindings were non-serializable, required a separate load-time
  binder, and created a fragile Online Change rebinding contract (`TryRebindPlcVariable` / `OnReinitVariables`),
  especially for dynamically allocated (`__NEW`) workflows where `FB_reinit` is not invoked. Synchronous single-cycle
  PLC exchange is performed by the owning controller by copying values to/from workflow-level variables around
  `Execute()` (or via direct references in custom static activities/conditions).
- **Updated `IVariableScope` contract**:
  - `CreateVariable(name, initialValue)` and `CreateVariableFromBuffer(name, genericTypeClass, size, initialData)`
    (renamed from `CreateLocalVariable*`, preserving member GUIDs; still limited to elementary scalar and string
    types).
  - `VariableCount : DINT` (`{attribute 'monitoring' := 'call'}`) and `VariableCreationAllowed : BOOL`.
  - `GetVariableByIndex(index : DINT_INDEX, returnInitialValue : BOOL := FALSE, VAR_OUTPUT name : STRING) : GENERIC_VALUE`
    for $O(1)$ indexed access to owned variables in `0 .. VariableCount - 1` (invalid index raises; order is not a
    serialization guarantee). `WorkflowSerialization.WriteNodeHeader` iterates `0 .. scope.VariableCount - 1` with
    `returnInitialValue := TRUE`, eliminating the redundant lookup per variable.
  - `GetVariableByName(name, localOnly := FALSE, returnInitialValue := FALSE) : GENERIC_VALUE` (raises
    `WorkflowVariableNotFoundException` on miss) and non-throwing `TryGetVariable(name, localOnly := FALSE,
    returnInitialValue := FALSE, VAR_OUTPUT variable : GENERIC_VALUE) : BOOL` (resets `variable` on every `FALSE`
    path, including parent refusal and caught exceptions, while preserving terminal OOM handling).
  - Both current and initial values are writable in the owning task and independent: modifying the current value does
    not affect the initial value; modifying `returnInitialValue := TRUE` updates future successful resets and JSON
    `initialValue` without changing the current value.
  - Internal `VariableStorage` unconditionally borrows via `BORROW_ORIGINAL_REFERENCE` and restores all entries in
    `RestoreInitialValues` without `IsMemoryOwner` branches. `IWorkflowRebindTarget` (`RebindWorkflow`) and JSON v1
    schema keys (`variables`, `name`, `type`, `initialValue`) are preserved unchanged.
- **Compatibility and migration (breaking change in `1.1.0.0`)**:
  - External consumers, custom `IVariableScope` implementations, `Workflow` subclasses overriding `OnReinitVariables`,
    and `WorkflowLoader.LoadWorkflow(..., variableBinder := ...)` callers must migrate and rebuild.
  - Upgrading to `1.1.0.0` requires full application reinitialization; do not migrate an existing `1.0.x` variable
    dictionary across Online Change (borrowed entries have no second copy at `Address + Size`).
  - Cached descriptors acquired after `SetRootActivity` / `LoadWorkflow` remain valid across `Reset` and compatible
    Online Change of an already-upgraded graph, are invalidated for rolled-back entries on failed
    `OnInitializeVariables`, and must be discarded before `DisposeDynamicChildren()`.
  - `USER_DEFINED` and `OBJECT` PLC bindings have no direct replacement in standard scopes; pass scalar fields
    separately or access objects directly in custom static activities/conditions. JSON v1 recipes that relied on a
    binder must declare required workflow-level variables in `variables` before loading.

<a id="workflow-naming-alignment-2026-12-30"></a>

## 2026-12-30. Naming contract alignment (`TOF_Workflow`)

With owner approval (2026-12-30), breaking API and internal naming alignments were applied across `TOF_Workflow`
(preserving existing object and member GUIDs and runtime behavior):

- `Configuration\IWorkflowObjectFactory.TcIO` (`IWorkflowObjectFactory`) -> `IWorkflowDependencyFactory.TcIO`
  (`IWorkflowDependencyFactory`).
- `WorkflowLoader.Load(root, factory, resolver, binder)` ->
  `LoadWorkflow(rootNode, elementFactory, dependencyResolver, variableBinder)` (with `dependencyFactory : IWorkflowDependencyFactory`).
- `IVariableScope.GetOwnedVariableValue(variableName, initial)` -> `(name, returnInitialValue)`.
- `IWorkflow.AttachEmbeddedDependency(node)` -> `(element)`.
- `ICompareVariableCondition.Operator` -> `ComparisonOperator`.
- `WorkflowSerialization` `ReadActivity`/`ReadCatchActivity`/`ReadCondition` parameter `loader` -> `context`.
- Internal `VariableStorage.TryGetLocalVariable` -> `TryGetVariable` and `Restore` -> `RestoreInitialValues`.
- DocGen terminology aligned from `operand` to `workflow variable` in `VARIABLE_REQUIREMENT`,
  `IWorkflowDeserializationContext`, `IWorkflowLoadVariableBinder`, `ICondition`, and `Condition`.

Compatibility (breaking change): external callers, custom `IVariableScope`/`IWorkflow`/`ICompareVariableCondition`
implementations, and `IWorkflowObjectFactory` consumers must update references and rebuild.

<a id="workflow-ltime-migration-2026-12-27"></a>

## 2026-12-27. Migrating `ExecutionTimeout` and `DelayActivity.Interval` to `LTIME`

With owner approval, `IActivity.ExecutionTimeout`, `Activity` (`_ExecutionTimeout`, `_RemainingExecutionTime`,
`_ExecutionTimer : Tc2_Standard.LTON`), `IDelayActivity.Interval`, `DelayActivity` (`_Interval`,
`_ElapsedBeforeSegment`, `_Timer : Tc2_Standard.LTON`, `TYPE_LTIME`), and `WorkflowSerialization`
(`ReadNodeHeader` / `WriteNodeHeader`: `TYPE_LTIME`, `LongTimes.MIN_VALUE`) were migrated from `TIME` to `LTIME`
for consistency with `TOF_Timers` and `TOF_Automation`. `WorkflowSerialization.FORMAT_VERSION` remains `1`
(breaking JSON v1 recipes that store `TIME` literals in `executionTimeout` or `interval`; target verification on
Build 4026 `Tc3_JsonXml.SetSymbolFromJson` is queued in `Audit/VALIDATION.md`). `adsTimeout : TIME` in
`Activities/ADS/*` intentionally remains `TIME` because Beckhoff `ADSREADEX`, `ADSWRITEEX`, `ADSRDWRTEX`, and
`PLC_ReadSymInfoByName` require `TMOUT : TIME`.

<a id="workflow-check-start-permission-2026-12-26"></a>

## 2026-12-26. Replacing `ITaskRunAdmission` with `ITask.CheckStartPermission`

With owner approval, the optional `TOF_Tasks.ITaskRunAdmission` interface (`CanStartRun`) was removed and replaced by
`ITask.CheckStartPermission(VAR_OUTPUT refuseReason : TOF_Core.ERROR_MESSAGE) : BOOL` with a non-`FINAL` default
implementation on `TOF_Tasks.Task` returning `TRUE`. No `CanStart`, `CanCancel`, or `CanReset` properties were added.

- `Task.Start()` checks `CheckStartPermission` in `READY` before `OnBeforeStart()`.
- `Task.Reset()` keeps `READY` as a no-op (`TRUE`) and checks `CheckStartPermission` in `STOPPED` before `OnReset()`
  and clearing run state, preserving `StopReason`, `HasError`, and `Error` on denial.
- Both `Start()` and `Reset()` call `CheckStartPermission` through a private safe-call helper so exceptions or empty
  denial reasons produce fixed refusal text (`"Task start permission denied"`).
- `InvokeTaskActivity.acquireBorrowedTaskControl()` calls `_Task.CheckStartPermission(refuseReason => refuseReason)`
  directly without `__QUERYINTERFACE`.
- For `EMBEDDED` tasks, `InvokeTaskActivity.OnResetting` stays in `ACTIVE_RESETTING` when `Reset()` is refused until
  the owner permits recovery.

Compatibility (breaking change): remove `ITaskRunAdmission` references and implement `CheckStartPermission` on direct
`ITask` implementations; `Task` descendants override `CheckStartPermission` instead of implementing the removed
interface. See [Tasks decision](Tasks.md#task-check-start-permission-2026-12-26).

<a id="workflow-create-local-variable-from-buffer-signature-2026-12-26"></a>

## 2026-12-26. `CreateLocalVariableFromBuffer` typed parameters

With owner approval, `IVariableScope.CreateLocalVariableFromBuffer` (and `WorkflowLifecycleObject` /
`VariableStorage`) replaced `typeName : STRING` with `genericTypeClass : TOF_Core.GENERIC_TYPE_CLASS` and
`size : UDINT`:

- `VariableStorage.CreateLocalVariableFromBuffer` validates that the category is an elementary scalar or string and
  that `size` matches it (`1`/`2`/`4`/`8` for fixed scalars, `>= 1` for `STRING_8`, even `>= 2` for `STRING_16`)
  before calling `storeVariable`. This removes `VariableStorage`'s dependency on `WorkflowSerialization`.
- `WorkflowSerialization.ParseIecTypeName` now delegates to `TOF_Core.SystemAnyTypes.TryParse` (preserving
  `TYPE_BYTE`/`TYPE_USINT` and `TYPE_WORD`/`TYPE_UINT` for `JsonDatatypes`).
- `WorkflowSerialization.readDeclarationValue` maps the already parsed `__SYSTEM.AnyType` through
  `TOF_Core.GenericTypeClasses.GetGenericTypeClassBySystemAnyType`, avoiding double parsing.

Compatibility (breaking change): external callers and custom `IVariableScope` implementations must update
`CreateLocalVariableFromBuffer` to accept `(name, genericTypeClass, size, initialData)`.

<a id="workflow-remove-error-copy-wrappers-2026-12-25"></a>

## 2026-12-25. Removal of `CopyFailError` and `CopyCaughtError`

With owner approval, `IWorkflowLifecycle.CopyFailError` (`WorkflowLifecycleObject.CopyFailError`) and
`ICatchActivity.CopyCaughtError` (`CatchActivity.CopyCaughtError`) were removed directly without `Deprecated` stubs.
Both were thin wrappers around `ERROR.CopyFrom`. Callers now use `TOF_Core.READ_ONLY_ERROR.CopyTo` on `FailError` /
`CaughtError` (or `TOF_Core.ERROR.CopyFrom`).

Compatibility (breaking change): external callers must replace `CopyFailError(error := dst)` with
`FailError.CopyTo(destination := dst)` (or `dst.CopyFrom(source := ...FailError)`) and `CopyCaughtError(error := dst)`
with `CaughtError.CopyTo(destination := dst)` (or `dst.CopyFrom(source := ...CaughtError)`); custom implementations of
`IWorkflowLifecycle` and `ICatchActivity` must remove these methods.

<a id="workflow-variable-creation-allowed-2026-12-25"></a>

## 2026-12-25. `VariableCreationAllowed` and `CreatePlcBoundVariable`

The owner approved replacing the protected `IsVariableScopeBusy` property with the public `IVariableScope` property
`VariableCreationAllowed : BOOL` (`{attribute 'monitoring' := 'call'}`), renaming `BindPlcVariable` to
`CreatePlcBoundVariable`, and moving the busy guard out of `VariableStorage` into `WorkflowLifecycleObject`.

Contract and behavior:

- `VariableCreationAllowed` is `NOT Busy` on `WorkflowLifecycleObject` and `NOT Busy AND_THEN (_Workflow = 0 OR_ELSE
  NOT _Workflow.Busy)` on `Activity` (`FINAL`). It mirrors the existing `*Allowed` lifecycle properties.
- All three scope creation methods share the `Create*` prefix: `CreateLocalVariable`, `CreateLocalVariableFromBuffer`
  and `CreatePlcBoundVariable`. `CreatePlcBoundVariable` keeps borrowed-reference semantics (no value copy, no restore
  on reset, updated via `TryRebindPlcVariable`).
- `WorkflowLifecycleObject` checks `VariableCreationAllowed` first in all three methods, intentionally prioritizing
  the busy configuration error over empty-name, type, null-buffer, memory and terminal allocation checks.
- The `busyOwnerKind` distinction (`"<ClassName> is busy"` vs `"workflow is busy"`) is removed in favor of a single
  configuration error message via `WorkflowExceptions.ThrowWorkflowConfiguration`.
- `VariableStorage` no longer accepts `busy` or `busyOwnerKind` and keeps only its storage invariants
  (`RaiseIfAllocationFailed()`, empty/duplicate name, stack memory, type and size checks).
- `TryRebindPlcVariable`, lookup and enumeration methods are not restricted by `VariableCreationAllowed`.

Compatibility (breaking change): external callers must rename `BindPlcVariable` to `CreatePlcBoundVariable`; external
`IVariableScope` implementations must implement `VariableCreationAllowed` and `CreatePlcBoundVariable`; callers
relying on the old `busyOwnerKind` text or on empty-name/OOM precedence over busy rejection must update expectations.

<a id="workflow-ads-strings-and-simplification-2026-12-08"></a>

## 2026-12-08. Strings (`STRING` and `WSTRING`) and internal simplification in ADS activities

The owner approved supporting `STRING` and `WSTRING` workflow variables in the ADS activities (`ReadAdsVariableActivity`,
`WriteAdsVariableActivity`, `ReadWriteAdsVariableActivity`) up to the 4096-byte buffer limit, together with an
internal simplification of [Activities/ADS](../../Sources/TwinCAT.OpenFramework.Workflow/Activities/ADS).

String rules:

- Supported encodings are `STRING` (`STRING_8`, 1-byte terminator `0`) and `WSTRING` (`STRING_16`, 2-byte terminator
  `0x0000`) within 4096 bytes.
- Writes (including the source side of `ReadWriteAdsVariableActivity`) validate that the source string is null-terminated
  within its buffer and send only the null-terminated text bytes (text + terminator), so shorter text fits both
  longer and shorter remote variables as long as it fits the remote buffer.
- Reads (including the target side of `ReadWriteAdsVariableActivity`) request up to the local target's buffer size and
  accept replies up to that size containing a null terminator within the received bytes (even byte count >= 2 for
  `WSTRING`), zero-padding trailing target bytes. Replies without a terminator in the target buffer fail without
  modifying the target.
- In `ReadWriteAdsVariableActivity`, source and target must match type class (`STRING` with `STRING`, `WSTRING` with
  `WSTRING`) and may have different declared string capacities. Non-string scalars still require identical type class
  and byte size.

Internal simplification keeps the three concrete FBs and their public interfaces/JSON v1 format, removes the obsolete
`FINISHED` phase and deferred error-buffering state (`RecordAdsError`, `checkRequestFailure`, `_FailurePhase`,
`_AdsErrorCode`, `_ReplyTooShort`, `_RequestSucceeded`, `advanceRequest`), keeps `_CommandPending` private to
`AdsVariableActivity`, separates `DiscardsReplyOnCancel` from `PublishResult`, and extracts address/variable-name helpers.

Compatibility: non-breaking for existing numeric/boolean/temporal callers and recipes; extends supported types to
`STRING`/`WSTRING`. Note for Build 4026 target verification: in index/symbol reads of a shorter remote string into a
longer local buffer, verify whether `ADSREADEX` clamps `COUNT_R` to the remote symbol size or rejects `LEN > symbolSize`.

<a id="workflow-array-removal-2026-12-08"></a>

## 2026-12-08. Removal of array variables

The owner decided to remove one-dimensional array variables from Workflow and to merge duplicate IEC type names into one
canonical name. The reason is simplicity. Array shape cannot be carried by `GENERIC_VALUE`, so the arrays required a hidden
declaration record in each variable's allocation and a lookup by address. The public library has no known user need for
arrays, and the array ADS path was never verified on Build 4026.

Scope of the change:

- Removed `CreateLocalArray`, `VARIABLE_DECLARATION` and `IWorkflowLocalDeclarationLookup`, together with the metadata trailer
  and the address-matching lookup. Each variable now stores its live value and its reset image only.
- Dropped the index and element-count parameters from `GetOwnedVariableElement`, `CopyInitialElement` and
  `CreateLocalVariableFromBuffer`. `ReadNextVariableDeclaration` returns a borrowed `GENERIC_VALUE` with the stored category and size.
- ADS read, write and read-write activities accept scalars only and compare the element type and byte size.
- JSON v1 `variables` carry a scalar `initialValue`.
- Identical types share one canonical name when saved. For example, `BYTE` is written as `USINT` and `WORD` as `UINT`.
  The writer uses the canonical category, so the original name is not kept.

Alternatives considered:

- Add shape fields to `GENERIC_VALUE`. Rejected: this changes the base descriptor used by every collection and comparer.
- Keep arrays with an explicit shape record next to each variable. Possible later if a real need appears. It still needs
  the scope storage to change, so it is not a simplification.

Compatibility: breaking for the public `IOwnedVariableScope` and the ADS activities. Recipes with array `initialValue`
or with `BYTE` names are affected. Whether the reader still accepts array-valued `initialValue` for scalars or
legacy type names requires a recipe compatibility check.

This decision supersedes the array part of [2026-12-05](#workflow-ads-array-activities-2026-12-05).

<a id="workflow-condition-scope-and-evaluate-2026-12-08"></a>

## 2026-12-08. Condition scope removal and parameter-free Evaluate

The owner instructed simplifying `Condition` in two directions. First, `ICondition.Evaluate` no longer accepts an
activity. Second, conditions no longer declare or bind variables. Both changes remove duplicate context and make the
owner of every name explicit.

Scope of the change:

- `ICondition.Evaluate : BOOL` and `Condition.OnEvaluate : BOOL` take no parameters. Host activities and nested
  conditions call `Evaluate()` without a context argument.
- `Condition` no longer implements `IExternalVariableBinder` or the internal condition binding lookup. The
  `_PlcBindings` field, `BindPlcVariable`, `TryGetLocalVariable` and `IConditionLocalBindingLookup` were removed.
- `TryGetVariable` uses one path. An attached condition resolves through `EnclosingActivity.TryGetVariable`, which
  walks this activity, parent activities nearest first, then the associated workflow. A detached condition resolves
  through its associated workflow only. With neither context it returns `FALSE`.
- `Condition` is not an `IOwnedVariableScope`. Own declarations and borrowed PLC bindings live on `Activity` and
  `Workflow` only. Conditions keep configured operands, references and private state.
- JSON recipes omit the `variables` field on a condition. The loader raises a workflow configuration exception when
  any `variables` field is present on a condition, including an empty legacy array. The writer no longer emits the
  field. The owner accepted breaking old recipes; incorrect recipes must be corrected rather than migrated by the
  loader.

Compatibility: breaking for callers and custom implementations of `ICondition`, for code that called
`Condition.BindPlcVariable`, and for recipes that still contain a condition `variables` field.

Alternatives considered:

- Keep an empty `variables` array for recipe compatibility. Rejected by the owner: no compatibility layer is needed.
- Keep the `activity` argument as a fallback for a detached condition. Rejected: it duplicates the tree and lets a
  caller evaluate a condition in an unrelated activity.

This decision supersedes the condition-binding and condition-`variables` parts of
[2026-12-03](#workflow-activity-variable-scopes-2026-12-03) and removes the role introduced by the
[2026-12-05 renames](#workflow-interface-renames-2026-12-05).

<a id="workflow-ads-activity-redesign-2026-12-07"></a>

## 2026-12-07. Symbol lookup and the read-write ADS activity

The owner approved replacing the symbol handle with a lookup. In symbol mode each run resolves the path with
`Tc2_Utilities.PLC_ReadSymInfoByName` and transfers the value by the returned index group and offset. This replaces the
handle part of the [decision of 2026-12-05](#workflow-ads-variable-activities-2026-12-05). The handle requests,
the release phase and the release diagnostics were removed. A run uses two requests instead of three.

The owner accepted the risk that the index is not validated by the device during a run. An Online Change between
the lookup and the transfer can direct the write to a stale offset without an ADS error. The window is one run.
Each new run performs a new lookup.

The shared base keeps address configuration, lookup and the lifecycle. `ReadAdsVariableActivity` and
`WriteAdsVariableActivity` each contain one ADS request. The new `ReadWriteAdsVariableActivity` with
`IReadWriteAdsVariableActivity` uses `ADSRDWRTEX` with the semantics chosen by the owner: one remote object receives the
source value and returns the reply, which is stored in the target. Source and target must have the same element type,
byte size and array shape. The JSON v1 fields are `source` and `target`. Read and write keep their existing fields.
A cancelled read-write discards its reply, so the device may have applied the write while the target keeps its
previous value.

A failed remote request no longer counts as a completed transfer. Note (2026-12-09): live Build 4026 execution confirmed
that ordinary TwinCAT PLC data symbols reject `ADSRDWRTEX` (`ADSERR_DEVICE_SRVNOTSUPP`, `1793`); the owner confirmed
retaining `ConfigureBySymbolPath` on `IReadWriteAdsVariableActivity` for ADS targets that support ReadWrite on symbols,
documenting the PLC limitation, and exercising `ConfigureByIndex` loopback in `AdsReadWriteTransferTest` via an in-PLC
`ADSRDWRTIND`/`ADSRDWRTRES` responder.
[Guide](../../Guides/WorkflowConstruction.md#transferring-workflow-variables-over-ads)

<a id="workflow-ads-array-activities-2026-12-05"></a>

## 2026-12-05. Arrays in ADS activities

Superseded by the [2026-12-08 decision](#workflow-array-removal-2026-12-08). The array support described below was removed.

The owner instructed supporting one-dimensional fixed-length arrays in the two
existing activities. A local array must be declared as an own variable of the
Workflow or Activity. Lookup first determines the variable by the current scope
rules, and the internal role provides metadata only for its exact buffer.
Because the shape is validated early, arrays can use the same addressing API
and JSON v1 format as scalars.

The fixed embedded buffer holds up to 4096 bytes per activity.
This limit bounds the copying time per cycle and allows the whole buffer to be
prepared without allocating memory during the exchange. The configuration owner
matches the type and element count with the remote variable. A write uses a
snapshot of all elements; a read transfers data after a successful complete
response. The current Online Change contract is preserved.

<a id="workflow-ads-variable-activities-2026-12-05"></a>

## 2026-12-05. ADS read and write activities

The owner instructed implementing the proposed `ReadAdsVariableActivity` and
`WriteAdsVariableActivity`. Both types support an explicit choice between an
exported symbol name and a numeric ADS pair. The name is the recommended
PLC variable address because it survives a change of that address. The numeric
mode is needed for devices and services with their own ADS map. Automatic
fallback to the numeric address after a symbol error could write a different variable.

Symbol mode uses a handle within one execution (superseded by the [decision of 2026-12-07](#workflow-ads-activity-redesign-2026-12-07)). A cache across executions would
save requests but would require separate invalidation and resource maintenance.
The first version transfers fixed scalars, takes a snapshot for writing and defers
publication of a read until complete success. After a write is sent, a lost response
leaves its remote result unknown. There is no automatic retry.
Before Online Change or destruction, the owner brings the operation to a passive state.

Two activity types were added to JSON v1 on the existing `Tc2_System` dependency.
[Guide](../../Guides/WorkflowConstruction.md#transferring-workflow-variables-over-ads)

<a id="workflow-execution-timeout-2026-12-05"></a>

## 2026-12-05. Optional IActivity execution limit

The owner instructed adding `ExecutionTimeout` to `IActivity` after discussing
limits for a leaf, a composite, Try and Catch. The property is shared by all
activities. A composite limit is needed for the total time, even if each
individual step fits its own budget. A leaf-only option would not give such
a limit for a sequence, a loop or recovery.

`Activity` checks the enabled budget before the work step and uses the
regular failure and cleanup path. Phases outside `ACTIVE_RUNNING` do not consume
the budget. A composite's own limit counts its time in `ACTIVE_RUNNING`,
including internal waiting for children while the composite is in that phase. Stopping after
a failure remains the responsibility of the same lifecycle hooks. A separate
Catch limit bounds only recovery, and its expiry is propagated outward. Try
diagnostics remain in the `CaughtError` of the Catch branch until Reset.

The interface change requires a rebuild and implementation of the property in
external FBs that implement `IActivity` directly. JSON v1 received an optional
`executionTimeout` field. If it is absent, the limit is disabled.

<a id="workflow-binding-targets-and-condition-name-2026-12-05"></a>

## 2026-12-05. Binding targets and the equality condition

The owner approved `IWorkflowTaskBindingTarget` and `IWorkflowComparerBindingTarget`.
They name the activity and the condition that accept a binding. The `BindTask`
and `BindComparer` methods, the borrowing rules and the ownership transfer are preserved.

The owner also approved `VariableEqualsValueCondition` and `IVariableEqualsValueCondition`
with the migration of the existing recipes. The comparison semantics and the rest of the JSON v1
configuration are preserved. In each respective nested condition the `type` field changes from
`TOF_Workflow.VariableHasValueCondition` to `TOF_Workflow.VariableEqualsValueCondition`.
This is an explicit data migration before loading. The embedded recipe in the test fixture
was migrated. Custom ST consumers switch to the new names and are rebuilt.
The decision on the factory name awaits discussion.
[Recipe instructions](../../Guides/WorkflowConstruction.md#loading-and-saving-workflow-configurations-json)

<a id="workflow-interface-renames-2026-12-05"></a>

## 2026-12-05. Refined names of Workflow interfaces and members

The owner approved seven renames in chat. The names clarify lookup locality,
ownership transfer, logging scope, the Parallel completion criterion, the assignment
source, deferred variable validation and external dependency lookup.

| Area | Previous name | New name |
| --- | --- | --- |
| Internal condition role | `IConditionBindingLookup` | `IConditionLocalBindingLookup` |
| `IWorkflow` | `RegisterChild(child := …)` | `RegisterDynamicElement(element := …)` |
| `IWorkflow` | `LogStateChanges` | `LogLifecycleRequestsAndTransitions` |
| `IParallelActivity` | `Mode` | `JoinMode` |
| `IAssignVariableActivity` | `Configure(targetVariableName := …, value := …)` | `ConfigureFromValue(targetVariableName := …, value := …)` |
| `IWorkflowDeserializationContext` | `AddRequiredVariable` | `RegisterVariableRequirement` |
| `IWorkflowDependencyResolver` | `ResolveExternal` | `FindExternalDependency` |

The condition-local binding lookup from the first row was removed by the
[2026-12-08 decision](#workflow-condition-scope-and-evaluate-2026-12-08).

The migration is direct. Custom calls and implementations of the public interfaces
switch to the new names and are rebuilt. Symbolic references to the renamed
properties in ADS or Watch should be updated. Declaration GUIDs, instance fields,
method and field semantics and JSON v1 recipe type identifiers are preserved.

<a id="workflow-interface-consolidation-2026-12-05"></a>

## 2026-12-05. Dependency ownership and diagnostics copying in the core interfaces

The owner approved the move in chat and instructed implementation. `AttachEmbeddedDependency`
belongs to `IWorkflow`, because both standard bindings already work with this type, and
`Workflow` descendants inherit dependency acceptance. `CopyFailError` belongs to
`IWorkflowLifecycle` next to `FailError`, because copying is shared by Workflow and
activities. The removed `IEmbeddedDependencyOwner` and `IWorkflowDiagnostics`
allowed implementations of the base interfaces to skip these operations.

Signatures and method bodies are preserved. Successful attachment transfers exclusive ownership
until Workflow cleanup. An exception leaves the fresh dependency with the caller. The
`RegisterChild` contract with separate responsibility for node cleanup is preserved.
`CopyFailError` copies the current snapshot into independent caller storage.
The JSON v1 recipe format and the `IConfigurationSerializable` contract are preserved.

External consumers of the removed types switch to `IWorkflow` and
`IWorkflowLifecycle` or derived types. Custom implementations of these base
interfaces must support the respective methods. Consumer projects require
a rebuild.

<a id="workflow-task-boundary-oom-2026-12-05"></a>

## 2026-12-05. Terminal OOM at the Workflow boundary

The standard `Workflow` raises terminal OOM on entry to `Execute` and
`Request*` and before continuing after a callback that may return with
a set latch. After such a return from the before-hook, the root is not called.
After such a return from the root, Workflow does not restore its own declarations and does not
call the after-hook. After a regular exception before the after-hook, the current diagnostics
path is preserved. The checks occur in the owner task. The cost of the synchronized
checks on target remains an open measurement.

<a id="workflow-configuration-simplification-2026-12-05"></a>

## 2026-12-05. Workflow deserialization context

The owner instructed implementing the configuration API simplification. `WorkflowLoader.Load` is
the entry point for loading a recipe. For a standard graph, the reader and the root
node are enough. Four optional arguments keep factories, lookup of borrowed dependencies
and PLC variable binding independent.

Inside `Deserialize`, nodes receive `IWorkflowDeserializationContext` through the
Core context. The typed `BindTask` and `BindComparer` accept the respective role
for a recipe. They call the same binding operations as the `Workflows` facade.
A private method reads the embedded configuration or an external key and releases the fresh
embedded object on a failure before ownership transfer. The external dependency remains
borrowed. The JSON v1 format and the `Load` signature are preserved.

External ST implementations that used `IWorkflowLoader` or `BindDependency`
switch to the new interface and the typed methods.
[Guide](../../Guides/WorkflowConstruction.md#loading-and-saving-workflow-configurations-json)

<a id="compare-variable-configuration-api-2026-12-05"></a>

## 2026-12-05. Variable comparison configuration

The owner instructed implementing a simpler interface without compatibility with the old ST calls.
`ICompareVariableCondition` accepts a copy of the reference through `ConfigureWithValue` or the name
of a live variable through `ConfigureWithVariable`. A single method with a universal operand
would require an additional type or checks of mutually exclusive parameters. The operator is set
together with the operands. The `Operator` and `Comparer` getters remain available.

`SetComparer` sets a borrowed strategy for execution. Zero selects automatic
comparison. For an ST recipe use `Workflows.BindEmbeddedComparer` or
`Workflows.BindExternalComparer`. These calls and the loader pass the binding through
`IWorkflowComparerBinding`. An embedded
comparer becomes owned by the Workflow only after successful acceptance.
For an external one, the recipe keeps the key and the application ensures the lifetime.

The ST migration changes call names and replaces `Comparer` assignment with `SetComparer`.
Recipes use the current JSON v1 format.

<a id="activity-state-publication-2026-12-05"></a>

## 2026-12-05. The base Activity publishes state

The owner instructed replacing the protected `SetNewState` with a private `setState` and removing
`_PreviousState` and `_StateChanged` without compatibility for these members.
The base FB publishes the state after an accepted command or a phase-hook result.
Descendants report the result through `OnRunning`, `OnStopping`, `OnResetting`
or `OnFailing`. The log describes a transition that has already happened.

A successful Reset restores the own values at the same addresses before `PASSIVE_READY`.
A successful work step delivers a prepared Break or Continue to the active exclusive
parent before `PASSIVE_COMPLETED`. A delivery failure goes
to exception handling, and terminal OOM has priority. The command belongs to one
work step and is also cleared after its exception. This preserves the current lifecycle
APIs, the propagation route and the recipe format.

<a id="activity-configured-api-2026-12-05"></a>

## 2026-12-05. Configuration state of individual activities

The owner instructed removing `Configured` from `IAssignVariableActivity`, `IWaitConditionActivity`
and `IInvokeTaskActivity` and the respective FBs. The public getter can be returned if a
specific consumer needs it. The `Configure` calls and the `IWorkflow.Configured` and
`ICondition.Configured` contracts are preserved. Consumers of the removed getters must update their code.

In `InvokeTaskActivity`, the absence of `_Task` defines the unbound state. Both binding
paths write the task after successful checks. In `WaitConditionActivity` and
`AssignVariableActivity`, an internal flag distinguishes successful configuration from partial:
assignment of the parent activity to the condition or creation of a literal copy can end with
an exception while the fields still contain data from an incomplete or previous configuration.

<a id="invoke-task-binding-api-2026-12-05"></a>

## 2026-12-05. Assembling task bindings for a recipe

The owner instructed leaving `Configure(task)` as the only configuration method of `IInvokeTaskActivity`.
It binds an `ITask` for execution. For a stored recipe, ST uses
`Workflows.BindEmbeddedTask` or `Workflows.BindExternalTask`. These calls and the loader
pass the binding through `IWorkflowTaskBinding`, which is implemented by custom activities
that support such recipes.

The recipe author explicitly chooses the recovery method. An embedded task stores the type and configuration
through `IConfigurationSerializable`. After a successful binding it is owned by `Workflow`. An external
task remains with the application owner, and the recipe keeps the key. The current JSON v1 format and the rules
of exclusive task control and reset are preserved. ST calls `ConfigureEmbeddedTask` and
`ConfigureExternalTask` on the activity switch to the respective `Workflows.Bind*Task`.

<a id="parallel-child-stop-recovery-2026-12-05"></a>

## 2026-12-05. Parallel stop recovery belongs to child activities

The owner instructed applying the policy agreed for Try to Parallel. `RequestBranchCancelRetry`
and the retry queue were removed. The command required knowing the position of Parallel in the
graph and the branch index. Predictable transient failures during stop are handled by the activity that
knows the protocol of its operation.

Parallel advances the stop or cleanup of the other branches independently. A branch that, after a rejected
or crashing Cancel, remains in `ACTIVE_RUNNING` or `PASSIVE_SUSPENDED`, is held
without a repeated command or work step. After all branches finish, a failed run
transitions to `PASSIVE_FAILED` with the retained diagnostics. This also applies to a branch cancel
failure after a winner is selected in `WAIT_ANY`. Terminal OOM has priority
and interrupts traversal to the next branch.

This decision replaces the manual Parallel retry rules of 2026-12-03 and 2026-12-04.

<a id="trycatch-child-stop-recovery-2026-12-05"></a>

## 2026-12-05. Try stop recovery belongs to the child activity

The owner instructed implementation in chat. Predictable transient failures are handled by the activity that
knows the protocol of the external operation. It drives the stop through `Execute` and reports the
exception when its own recovery is exhausted or impossible. This also works in nested
loaded graphs without looking up the node from application code.

`RequestTryStopRetry` was removed. A command at the composite level required knowing the graph structure,
and an automatic retry there would require knowledge of the child protocol. After a stop failure, the composite
retains the causes and holds the busy child. It performs the child's stop or cleanup step through
`Execute` no more than once per scan and transitions to `PASSIVE_FAILED` after the child leaves
`Busy`. A child that, after a rejected or crashing Cancel, remains in `ACTIVE_RUNNING`,
is held without performing work steps until the actual stop. In case of a stop failure, Catch
is skipped for this run.

This replaces the manual Try retry rule of 2026-11-30 and its move to the interface
of 2026-12-05.

<a id="workflow-trycatch-interface-consolidation-2026-12-05"></a>

## 2026-12-05. Diagnostics and retry in the Catch and TryCatch contracts

The owner approved the move in chat. `CopyCapturedError` was moved to `ICatchActivity`, and
`RequestTryStopRetry` to `ITryCatchActivity`. Catch already owns the diagnostics snapshot,
and the standard TryCatch supports an explicit stop retry. The base types now provide access to both
operations. The option of separate roles would allow implementations of the base interfaces to skip these
operations.

Signatures, method bodies, the borrowed `Error` getter, the copying rules and the deferred retry
are preserved. Consumers of `ICatchDiagnostics` and `ITryStopRetry` switch to the base types.
Custom implementations of the base interfaces must add the respective method. The changed consumer projects
require a rebuild. The JSON v1 format is preserved.

In a separate instruction in chat, the owner approved renaming `ICatchActivity.Error` to
`CapturedError`, so that the property name describes the state.

The owner approved the final names `CaughtError` and `CopyCaughtError`, to tie the diagnostics
to the `CatchActivity` role. `CaptureError` still names the operation that stores the passed snapshot.
The property returns the same borrowed reference, and the copying method writes the snapshot into caller
storage. Calls and custom implementations of `ICatchActivity` must switch to the new names.

<a id="workflow-parallel-cancel-api-2026-12-04"></a>

## 2026-12-04. Cancel retry in the Parallel contract

The owner instructed consolidating the interfaces in chat. The single Parallel implementation already supports
`RequestBranchCancelRetry`, so the method was moved into `IParallelActivity`. A node obtained
as `IActivity` gives access to the branches and the retry through a single `__QUERYINTERFACE`. The previous
separate type `IParallelCancelRetry` was removed. Its consumers switch to `IParallelActivity`.

The signature, the rules for accepting the request and execution on a later scan are preserved.

<a id="workflow-type-simplification-2026-12-04"></a>

## 2026-12-04. Workflow type simplification

The owner instructed simplifying the API and migrating the internal consumers. The decision concerns
the source code, examples, tests and recipes of the repository. Compatibility with third-party
consumers and recipes using the old type is not required.

1. `IWaitAndPickActivity` inherits the single `CurrentActivity` declaration from
   `IExclusiveCompositeActivity`. The getter returns `0` during waiting or idle,
   and after selection returns the activity of the selected branch.
2. `IExclusiveCompositeActivity` and `IParallelActivity` directly extend
   `IActivity`. `ICompositeActivity`, which served as an intermediate base, was removed.
   The roles of recognizing Parallel, forwarding loop control and stop retry are preserved.
3. Waiting for a value consists of `WaitConditionActivity` and a nested
   `VariableHasValueCondition`. Dynamic nodes are registered by a shared factory in Workflow.
   In JSON v1 the condition is written to the `condition` field. The specialized activity,
   its interface and `ReadVariableHasValueCondition` were removed.

<a id="workflow-program-api-2026-12-04"></a>

## 2026-12-04. Separate PROGRAMs for Workflow assembly and configuration

The owner instructed splitting the static ST API by client task. `Workflows` keeps creation and
registration of elements, the borrowed PLC variable descriptor, the transition predicate and formatting of
its diagnostics. `WorkflowConfiguration` gathered the operation implementations for the stored scenario
representation, in particular the rules for IEC types and operators. The final API has 19 configuration methods
after the agreed [removal of the specialized reader](#workflow-type-simplification-2026-12-04).
This boundary replaces the [single facade decision of 2026-11-11](#workflow-single-facade-2026-11-11).

The new names are applied in all repository consumers. External ST consumers must switch to the new
paths and rebuild. For supported nodes, the JSON v1 format, ownership rules and execution behavior are
preserved. Recipes with the removed `WaitVariableValueActivity` require replacing the type with
`TOF_Workflow.WaitConditionActivity` while preserving the nested `condition`.
[Guide](../../Guides/WorkflowConstruction.md#loading-and-saving-workflow-configurations-json)

<a id="workflow-interface-follow-up-2026-12-03"></a>

## 2026-12-03. Access to recovery and diagnostics

The owner instructed re-checking the previous findings after the refactoring and fixing the current ones.
The standard Parallel and TryCatch received additional roles `IParallelCancelRetry` and `ITryStopRetry`.
Moving the command to `IParallelActivity` on 2026-12-04 became historical after the
[removal of the manual Parallel retry](#parallel-child-stop-recovery-2026-12-05).
Since 2026-12-05 the TryCatch command and Catch copying are part of the
[base interfaces](#workflow-trycatch-interface-consolidation-2026-12-05).
The application requests the role on the found activity and submits the current command in the owner task.
The rule of one submitted request and execution on a later scan is preserved.

`IWorkflowDiagnostics.CopyFailError` and `ICatchDiagnostics.CopyCapturedError` provided access to copies of
the diagnostics in caller storage.
The borrowed getters are preserved for compatibility. `ICondition.Configured` describes
the local configuration. Child conditions and operand names are checked during evaluation in the context.

Replacing or detaching a suspended root is rejected. The caller can cancel it through Workflow
and advance the stop before changing the root. Setting the same activity again remains allowed.
At the embedded binding boundary, a successful return means ownership transfer, and an exception leaves it with the caller.

Implemented in the source code. The JSON v1 format and variable lookup are preserved.

<a id="workflow-activity-variable-scopes-2026-12-03"></a>

## 2026-12-03. Activity and Workflow variables

Superseded for condition bindings and condition `variables` by the
[2026-12-08 decision](#workflow-condition-scope-and-evaluate-2026-12-08). Conditions no longer bind or declare
variables; the paragraphs below describe the previous contract.

The owner confirmed in chat that own scalars and arrays are declared only by `Workflow`
and `Activity` through `IOwnedVariableScope`. The owner keeps the initial copy and restores
the current bytes at the same address. `Activity` does this in its own transition
`ACTIVE_RESETTING → PASSIVE_READY` before publishing the state. `Workflow` restores
its data after successful completion of an accepted root reset. Request acceptance,
waiting and owner rejection keep its current values. A composite advances the reset of
child activities through their lifecycle. A separate reset tree was removed, so the node itself
updates the memory at the moment of readiness.

`Condition` supports borrowed PLC bindings through `IExternalVariableBinder`.
Their memory belongs to the application. First the bindings of the current condition and
the parent conditions are checked, starting from the nearest. Then an attached condition delegates
the lookup to the nearest activity regardless of the `Evaluate` argument. A detached condition uses the passed
activity or the bound Workflow if no activity is passed. `IWorkflowLifecycle.TryGetVariable`
is the shared operation of an activity and the Workflow. A standard activity checks itself,
then the parent activity or the Workflow for a root. A custom `IActivity.TryGetVariable`
defines its own lookup policy. Before publication, the loader verifies the references
of attached conditions with the same lookup.

In JSON v1 the declarations with their initial values are written to the `variables` of the
owner. Conditions write operands, references and nested conditions, and their `variables` field
remains empty. The loader accepts an empty or missing array
and returns a configuration error for a declaration in a condition. Recipes with such
declarations require manual migration to the owner.

[Migration](../../Guides/WorkflowConstruction.md#migrating-condition-variables)

<a id="workflow-owned-variable-names-2026-12-03"></a>

## 2026-12-03. API names for Workflow-owned variables

The owner instructed implementing the proposed renaming in chat. The name `IOwnedVariableScope`
shows that the node owns the variable memory. `CreateLocalVariable` and `CreateLocalArray`
create an own scalar and array, `GetOwnedVariableElement` gives access to the current element,
`ReadNextVariableDeclaration` reads the metadata, `CopyInitialElement` copies the initial value.

`CreateLocalVariableFromBuffer` remains available through the interface. The public
`Workflows.ReadConfigurationHeader` and `Workflows.ReadDeclarations` need this method
to accept decoded values into the passed area, including in custom implementations.
Separating this method would require migrating the role accepted by the public facade.

The migration of sources and examples is complete. External ST code must switch to the new type and method names.
Ownership, lookup, Reset and the JSON v1 recipe format are preserved.

<a id="workflow-external-variable-binder-2026-12-03"></a>

## 2026-12-03. Interface for binding external PLC variables

The owner approved in chat renaming `IVariableBinder` to `IExternalVariableBinder`.
`BindPlcVariable` registers a borrowed reference in the local namespace. The variable memory
remains in the application. The name clarifies this role next to `IOwnedVariableScope`, which manages
the node's own variables. `IWorkflowVariableBinder` belongs to the `WorkflowLoader` API and
is called after the tree is loaded to configure its bindings.

The rename is applied to the public type, its implementations and the project registration.
The interface ID, the `BindPlcVariable` signature and the binding behavior are preserved.

<a id="workflow-loop-control-contract-2026-12-05"></a>

## 2026-12-05. Shared loop control contract

The owner instructed making Break and Continue forwarding part of the `IExclusiveCompositeActivity`
contract consistently and moving command delivery into the shared child execution step. This replaces the separate
`ILoopControlForwarder` and `IActivityCompletion` interfaces. The nearest active `ILoopActivity` is the target, and
`IWhileActivity` adds condition configuration. Own leaves based on `Activity` keep
`PublishLoopControl`. Every intermediate composite checks the child result before selecting the next one.
Direct loop notification would leave intermediate composites a separate mechanism for skipping subsequent steps.

The command is confirmed by successful completion of the child. The loop consumes it locally, and Parallel preserves
the transfer boundary. Third-party exclusive composites must accept the new contract. For descendants of the base FB
the migration path goes through `AdvanceChildRunning`. JSON keeps the same types and configuration fields.

[Guide](../../Guides/WorkflowConstruction.md#ending-or-continuing-a-loop)

<a id="workflow-loop-control-2026-12-03"></a>

## 2026-12-03. Transition to the nearest loop boundary

Historical description of the first implementation. The current contract is given in the
[decision of 2026-12-05](#workflow-loop-control-contract-2026-12-05).

The owner approved the behavior and instructed implementation. `BreakActivity` successfully completes the nearest
`WhileActivity` without the next condition check. `ContinueActivity` skips the rest of the iteration and uses
the standard loop boundary on the next `Execute`, including multi-cycle reset.
`SequenceActivity` passes the reason before selecting the next child, so that ordinary grouping of steps
does not change the transition target. A separate exit from the sequence remains outside this decision.

The leaf checks the actually active edges during the first work `Execute`. The transition works in a loop
inside a Parallel branch. A path through Parallel to an outer loop or a path without a loop gives
a configuration error. State and lifecycle commands are preserved. The optional `IActivityCompletion`
reports the completion reason of the current run. The explicit `ILoopControlForwarder` describes the composite's
obligation to pass the active child's reason. JSON keeps the leaf configuration.
The paired `IBreakActivity` and `IContinueActivity` interfaces extend `IActivity` and allow
distinguishing these roles via `__QUERYINTERFACE`.

After the audit, the owner clarified the extension boundaries. A custom leaf based on `Activity` creates the transition
through `PublishLoopControl`. An independent provider of `IActivityCompletion` is responsible for checking
the active path for a custom transition. `ForwardChildLoopControl` passes the already checked result of
the selected child. The nearest `IWhileActivity` without an internal target role gives a configuration error,
even if it supports forwarding. The target is supported by the standard `WhileActivity` and descendants that
keep the consumption contract. If Reset in an iteration fails, the composites advance
the cleanup of the specific reset child and keep the primary diagnostics.

[Guide](../../Guides/WorkflowConstruction.md#ending-or-continuing-a-loop)

<a id="workflow-execute-first-step-2026-12-01"></a>

## 2026-12-01. The first Workflow step in Execute

The owner approved the migration in chat after analyzing timer accuracy. An accepted Request immediately publishes
the state ACTIVE_RUNNING, ACTIVE_SUSPENDING, ACTIVE_CANCELLING or ACTIVE_RESETTING. The nearest
Execute performs the first application step, including in the same PLC scan. A pause before the first
application action keeps a fresh start, and cancellation skips this action. Delay starts or
resumes TON in the first work Execute and records the remainder in the first stopping Execute.
Reset keeps the diagnostics until completion or a new failure. The moment of restoring
own data is defined by the [variable scope contract](#workflow-activity-variable-scopes-2026-12-03).

Composites advance the first step in their own Execute after an accepted child command. If the child
already received Execute in this pass, a cancel request in Parallel and TryCatch is advanced
by the next call. At the While boundary, a successful Reset and the first step of the new iteration can occur
in different phases of one parent Execute. Sequence keeps the child selection after completion of
the previous one and the start on the next Execute. Protected admission hooks and immediate OnFail remain
synchronous. The explicit RequestTryStopRetry rule uses the next PLC scan.

For a deadline from an exact event, use a separate task timer.
[Guide](../../Guides/WorkflowConstruction.md#migrating-command-callers)

<a id="workflow-condition-lookup-2026-12-01"></a>

## 2026-12-01. Shared condition variable lookup

The historical priority contract was replaced by the [decision of 2026-12-03](#workflow-activity-variable-scopes-2026-12-03),
then superseded for conditions by the [decision of 2026-12-08](#workflow-condition-scope-and-evaluate-2026-12-08).
The text below describes the historical contract.

The owner confirmed the order of the standard tree and instructed removing the discrepancy for individual
TryGetVariable implementations. The base Condition uses the shared order for direct
lookup, which WorkflowLoader calls, and for normal Evaluate. First come the direct
bindings of the condition and its nearest ancestors. Legacy providers remain a fallback before
Workflow. Evaluate can additionally receive an explicit context with the current priority.
Format v1 keeps the check for the presence of the name.

<a id="workflow-request-acceptance"></a>

## 2026-11-30. Workflow command acceptance

The owner instructed passing the actual root result regardless of the decision on the moment of the first action.
`Workflow.RequestStart`, `RequestSuspend`, `RequestCancel` and `RequestReset` return FALSE
when admission rejects the command or the root does not accept it. TRUE means the command was accepted.
On a rejected Start or Reset, Workflow keeps its previous snapshot. The time of snapshot cleanup
for an accepted Reset is defined in the decision of 2026-12-01. Workflow restores its declarations
after successful completion of an accepted Reset in READY.

<a id="external-workflow-construction"></a>

## 2026-11-30. External assembly of static scenarios

**Status.** The owner approved the architectural direction and instructed implementation in chat. For self-configuration, this entry replaces the decision of 27–28 November.

**Contract.** The application FB contains a `Workflow` instance and static steps and conditions as fields. During explicit initialization the owner configures the nodes, connects them and at the end passes the ready root through `SetRootActivity()`. In the same way external code can assemble a dynamic graph, and the loader restores a recipe through deserialization. All three paths use the shared types and execution mechanism. The first `Execute()` or `RequestStart()` must only perform its standard operation. With a ready root, a repeated run uses `RequestReset()`.

**Consequences.** The protected `Workflow.OnConfigure()` and its automatic call were removed. This is a breaking change for descendants that overrode the hook. External assembly uses the current attachment and ownership API. The application owner reports an assembly error before Workflow publication. Fixed composite capacity and static variable storage remain separate proposals. The example with static FBs allocates memory during configuration. The `FB_init` rules also apply to this scenario. [Assembly guide](../../Guides/WorkflowConstruction.md#building-a-dynamic-or-mixed-workflow)


<a id="parallel-cancel-retry-2026-12-03"></a>

## 2026-12-03. Explicit cancel retry for a Parallel branch

The owner approved in chat an explicit retry for a specific branch that remained active or
suspended after a cancel failure. The application removes the cause and calls
ParallelActivity.RequestBranchCancelRetry with the branch index in the owner task
outside the tree Execute. An accepted command places one request for the whole composite.
The first Execute on a later scan consumes the request and re-checks whether Cancel is possible.
A request whose branch has already started stopping or completed is consumed by the standard traversal by its state.

A repeated failure before stopping leaves the branch available for a new explicit request. The remaining branches
advance the stop in the normal order. The composite holds ACTIVE_FAILING until the branches
stop and then completes in PASSIVE_FAILED with the primary diagnostics and the first
recorded stop failure. Terminal OOM has priority and interrupts traversal to the next branch.

An automatic attempt at a fixed moment would require guarantees of Cancel repeatability and
resource readiness. Observing FALSE or an exception does not give such guarantees. The chosen contract
leaves child advancement in the composite and the decision on the retry moment in the application.

<a id="trycatch-stop-fault-policy-2026-11-30"></a>

## 2026-11-30. Failure before the start of Try cancellation in TryCatchActivity

The owner approved in chat a rule for an exception from `TryActivity.RequestCancel` before the stop begins.
`TryCatchActivity` keeps the reference to the child and both failure causes and remains
in `ACTIVE_FAILING` with `Busy = TRUE` while the child is busy. There is no automatic retry of
`RequestCancel` after this failure. The child's regular `Execute` and `Catch`
are not started. Cyclic calls for draining are appropriate after the stop has actually begun.
After the child leaves `Busy` in a confirmed way, the parent transitions to `PASSIVE_FAILED`.

The owner also approved an explicit retry command on a specific `TryCatchActivity`. The application
submits the request after the cause is removed, and the composite accepts at most one request while it waits
because of a failure before the stop begins. The next `Execute` in the owner task makes one attempt of
`TryActivity.RequestCancel`. Accepting the command means placing the request. If the stop
has begun, the composite continues it one step per scan. If the attempt is rejected again or
throws before the stop begins, it keeps the diagnostics and waits for a new explicit decision. `Catch` is not started.

During an already started stop, the owner approved the behavior by the child state after a regular exception.
If the child transitioned to `ACTIVE_FAILING`, subsequent scans automatically advance its `OnFailing`
as a new cleanup path, one step at a time. If the child remained busy and there is no such transition,
the composite keeps the diagnostics and pauses draining. The same explicit command allows one next
step of an already started stop. In this case the child's `Execute` is performed when its state allows
a stop step. A new `RequestCancel` applies to a failure before the stop begins under the rule above.

This leaves driving the child lifecycle in the composite and the decision on retrying a failed step
in the application. `RequestTryStopRetry` and the scan number check in the owner task are implemented.
The first shared snapshot of causes remains in `FailError`; subsequent stop failures go to the log.

<a id="invoke-task-conflict-2026-11-30"></a>

## 2026-11-30. Conflict when starting a shared external ITask

The owner approved in chat an immediate failure with diagnostics if a second `InvokeTaskActivity`
tries to start the same `ITask` instance that another activity already controls.
Shared binding for non-overlapping runs is allowed. Waiting for the resource or
serialization is set explicitly by the scenario author. A rejected activity does not call `Start`,
`Execute`, `Cancel` or `Reset` for someone else's run, including its own `OnFailing` path.
`ParallelActivity` handles a child branch failure under the current contract and, if needed,
refers to the branch that controls its own run.

The owner approved the check boundary. It covers all `InvokeTaskActivity` instances of one PLC task,
including across different `Workflow` instances, and defines a conflict by the specific `ITask` instance.
The resolution key and membership in a Workflow graph do not define task identity.
Shared control between different PLC tasks requires a separate contract.

The owner approved the moment of transferring the right for normal completion and cancellation. The activity holds the right
until the `ITask` completes in `STOPPED` and the required result is transferred into the state and diagnostics of the
activity. After the last access to the result of this run, the right is released in the same scan.
During `STOPPING` the right remains with the current executor. If a late `Cancel` returns FALSE,
the activity continues to advance the run and after `STOPPED` transfers the required diagnostics.
A terminal `OnStopping.ERROR` reaches `FailError` before the next admission to the run.

During the repeated audit, the owner approved handling `Reset` from the child `OnAfterStop`.
If `READY` is visible after execution, the final result has already been lost. Both on the working path
and during stopping, `InvokeTaskActivity` publishes a diagnosed failure. After the last read of the
borrowed instance it releases the slot before handling the error. The former executor, including
`OnFailing` and a local `RequestReset`, no longer advances this run and does not interfere with the next one.
For tasks that return a Workflow result, keep it available in `STOPPED` until it is read.
(Update 2026-12-08: `Task.OnAfterStop` was removed from `TOF_Tasks.Task`; `InvokeTaskActivity` retains the
lost-result guard for general `ITask` implementations, tested with `SelfResettingContractTask`.)

The owner approved a separate admission for reuse after a known release failure.
A completed run keeps the diagnostics and gives up control after `STOPPED`.
A new run is allowed only after an explicit readiness confirmation from the resource owner.
An `ITask` provider can pass this admission to Workflow. A general `FAILURE` and
the file flag `FileHandle = 0` by themselves do not establish the failure cause or physical readiness.
A normal work failure with standard cleanup uses the agreed transfer rule.

The owner approved a local `RequestReset` of a completed activity with an external `ITask`.
The activity resets its own state and diagnostics. `PASSIVE_READY` means that it is ready to request
a new run. If during a new run the external `ITask` needs `Reset`, the new executor performs it after obtaining control
and checking admission, before `Start`.
A failure of the external `Reset` manifests during preparation of the new run.

The owner approved passing admission through an optional interface of the external
`ITask` instance itself. The interface provides the current decision and the failure reason for reading, equally
for direct binding and JSON resolution. The resource owner changes admission and confirms readiness
after a known release failure. Resetting the activity or the task does not restore admission.
`InvokeTaskActivity` checks it before changing the state of the external task. The guarantee of such
blocking applies to instances that provide admission.

The owner approved a fixed-capacity registry of active runs per PLC task.
An entry links a specific `ITask` instance with the activity that controls it. The lookup during
right acquisition has a bounded time and does not allocate memory. On the standard cycle the executor
uses the already acquired slot. If there are no slots, a new attempt receives separate diagnostics
before the `ITask` state changes. Runs that already hold the right keep their slots.

A shared registry of up to 32 active borrowed `ITask` instances per PLC task is implemented. The typed
`ITask` identifies the instance, and the row and slot indexes belong only to the owner activity.
The same contract extends to borrowed execution through `Configure`. Embedded dependencies
have an exclusive owner under the attachment contract and are reset as before. The provider admission
is represented as `TOF_Tasks.ITaskRunAdmission`. The capacity of 32 is an implementation limit that must be
confirmed on the target together with the transfer of live bindings.

## 2026-11-28. Structural closure of `TryCatchActivity`, `ACTIVE_FAILING` and `ICatchActivity.CaptureError`

- **Structural closure (`ACTIVE_FAILING` / `OnFailing`)**:
  - The active state `ACTIVE_FAILING` (`Activity.Busy = TRUE`) was added to `WORKFLOW_ELEMENT_STATE` and included in `WorkflowElementHelper` (`ValidateTransition`, `DISPLAY_ORDER`, `ResetChildActivity`) and `ExclusiveCompositeActivity.MapChildResettingState`/`MapChildStoppingState`.
  - `ACTIVITY_FAILING_STATE` (`WORK_IN_PROGRESS`, `WORK_FAILED`) and the protected method `Activity.OnFailing(startFailing : BOOL)` were added. Composites (`ExclusiveCompositeActivity`, `ParallelActivity`, `WhileActivity`) and `InvokeTaskActivity` complete the stop of active child activities / the task before transitioning to `PASSIVE_FAILED`. In `ParallelActivity` cancellation is unified through `ValidateTransition` (`tryCancelChild`/`cancelRemainingBranches`); in `OnStopping` the return of `WORK_COMPLETED` for `WAIT_ANY` is ensured when the remaining branches finish stopping, and `PASSIVE_SUSPENDED` is cancelled during `ACTIVE_CANCELLING`; a branch stop failure in `OnFailing` keeps both error contexts in `"Parallel branch failed to stop: ...; initial error: ..."`.
- **Three-phase state machine of `TryCatchActivity` (`TRY_CATCH_PHASE`: `RUNNING_TRY`, `ABORTING_TRY`, `RUNNING_CATCH`)**:
  - In `RUNNING_TRY`, success of `TryActivity` completes the composite; with `_CatchActivity = 0` the exception is propagated further (`ReThrowLastException`), and `ExclusiveCompositeActivity.OnFailing` drains the asynchronous `TryActivity` to `PASSIVE_FAILED`.
  - If `_CatchActivity` exists, the `TryActivity` exception is copied into the long-lived `_PendingError : TOF_Core.ERROR` (no cyclic `IException` reference is carried across the task cleanup boundary), and the composite transitions to `ABORTING_TRY` without starting `Catch`.
  - In `ABORTING_TRY`, on the first admissible step `RequestCancel` is called (once via `_TryCancelRequested` under `Workflows.ValidateTransition`), then `Execute` is called on `TryActivity` until a stable passive state (`PASSIVE_CANCELLED`, `PASSIVE_FAILED` or `PASSIVE_READY`) with `Busy = FALSE`. Without a stop timeout (as in `ParallelActivity` and `TaskQueue`). An exception in the stop step resets `_PendingError`, zeroes `CurrentActivity` and raises `"Try failed to stop"` with the text of the initial error and `innerException`; `CatchActivity` does not start. Terminal OOM (`RaiseIfAllocationFailed`) keeps priority in all phases.
  - After `TryActivity` stops, `_CatchActivity.CaptureError(error := _PendingError)` is called and `RUNNING_CATCH` starts. `CurrentActivity` during `ABORTING_TRY` points to `TryActivity`.
  - In `OnStopping` for `ABORTING_TRY`: `Cancel` waits for `Try` to stop, clears `_PendingError`/`CurrentActivity` and completes the stop without `Catch`; `Suspend` waits for `Try` to stop and moves `TryCatchActivity` to `PASSIVE_SUSPENDED` before `Catch` starts (resume via `RequestStart` starts `Catch`; cancel from `PASSIVE_SUSPENDED` skips `Catch`).
- **Public contract change (`ICatchActivity.CaptureException` → `CaptureError`)**:
  - With the owner's approval, the method `ICatchActivity.CaptureException(exception : TOF_Core.IReadOnlyException)` and its implementation in `CatchActivity` were replaced by `CaptureError(VAR_IN_OUT CONSTANT error : TOF_Core.ERROR)`, because `DynamicMemoryManager` releases dynamic exceptions at the end of every task cycle.
- **Tests and checks**: in `WorkflowContractTestGroup`, `TestCatchCleanupBoundary`, `TestTransitionDiagnostics` were updated and 7 scenarios were added (43 in total in the group, including `TestParallelFailureDrain` and `TestParallelStoppingEdges`), and 3 terminal OOM scenarios for all three phases were added to `IsolatedOomTestProgram`.

## 2026-11-28. The `IWorkflow.Configured` property and a non-throwing `RequestReset` before configuration

- The property `Configured : BOOL` was added to `IWorkflow` and `Workflow` (`_ConfigurationState = WORKFLOW_CONFIGURATION_STATE.CONFIGURED AND_THEN _RootActivity <> 0`).
- `StartingAllowed`, `ResettingAllowed`, `CancellingAllowed` and `SuspendingAllowed` check `NOT Configured` (in particular, they also return `FALSE` during `CONFIGURING`).
- `Workflow.RequestReset()` with `NOT Configured` (after the `CONFIGURING` reentrancy check and request logging) returns `FALSE` without calling `OnConfigure()` and without `DataMemberNotSpecifiedException`, preserving `FailError`. `RequestStart()`, `RequestCancel()` and `RequestSuspend()` with `_RootActivity = 0` (`_ConfigurationState <> FAILED`) still throw `DataMemberNotSpecifiedException`.
- The `TestWorkflowConfiguredContract` scenario (36 in the group) was added to `WorkflowContractTestGroup` and the `StaticConfiguration` scenarios were extended.

## 2026-11-27. Self-configuration of static and mixed scenarios (`Workflow.OnConfigure`)

- Added the internal state `WORKFLOW_CONFIGURATION_STATE` (`UNCONFIGURED`, `CONFIGURING`, `CONFIGURED`, `FAILED`)
  and the protected hook `Workflow.OnConfigure` for building a graph of static (declared as fields with `workflow := THIS^`
  or `0`) and mixed scenarios in `Workflow` descendants.
- One-time configuration through the private `ensureConfigured` starts automatically from `Execute()` (before
  `OnBeforeRootActivityExecute()`) or `RequestStart()` in the `UNCONFIGURED` state and is skipped if
  a non-zero `RootActivity` was already set externally through `SetRootActivity` (in particular during `Deserialize`).
- Reentrant calls of `Execute`, `RequestStart`, `RequestSuspend`, `RequestCancel`, `RequestReset`
  and `DisposeDynamicChildren` during `CONFIGURING` are forbidden (`WorkflowConfigurationException`).
- A non-terminal failure of `OnConfigure()` forcibly resets `_RootActivity := 0`, latches `FAILED` /
  `PASSIVE_FAILED` without recovery through `RequestReset()`, keeps the primary `_FailError` (subsequent `Request*`
  return `FALSE`, `SetRootActivity`/`AttachEmbeddedDependency` throw `WorkflowConfigurationException`).
- Cleanup in `FB_exit` and `DisposeDynamicChildren` is separated through the non-throwing `disposeDynamicChildrenInternal`;
  repeated runs of static fields are performed through `RequestReset()`, not `DisposeDynamicChildren()`.

## Plan step 5 — execution, serialization and diagnostics

`InvokeTaskActivity`, `CatchActivity.CaptureException` and `StatefulWorkflowObject.CaptureExecutionException`
were checked against the contract of borrowed tasks, task-scoped exceptions and the `ERROR` copy.
`Guides/WorkflowConstruction.md` now
explains the choice of Workflow, Task or cyclic code and the recovery boundary with respect to already performed actions.

At the JSON boundary, `JsonConfigurationReader.Parse`/`ReadValue`, the writer `Serialize` and the Try wrappers
of `AutomaticJsonSerializer` were checked. The purpose of the two APIs, the cursor lifetime and the consumption of
the result were clarified. This extends to the Workflow configuration through `IConfigurationSerializable`. WCET
boundaries require separate runs.

## 2026-11-24. Partial change of VariableHasValueCondition on failure

As part of the Comparison consumer check, `Configure`, `configureInternal`, `Deserialize`,
`Configured`, the state properties and `OnEvaluate` were checked. Previously, a failed preparation of a new copy changed the name
while keeping the previous value. Now `Configure` records the name after successful copying. The signature,
variable lookup and the required release of the partial object after a failed `Deserialize` are preserved.

Updated **2026-11-19** (version `1.0.12.0`, 89 objects). The refactoring of the Workflow library (Steps 0–7), the naming
alignment and the configuration serialization redesign (Stage 5) are done in the source code. Historical diagnostics of
the old `_Libraries/` caches and intermediate prototypes were removed.

<a id="workflow-single-facade-2026-11-11"></a>

## Workflow library refactoring (2026-11-10 – 2026-11-11) — done

1. **Step 0**: CRLF/BOM encoding was checked, and long lines (>120–140 characters) were moved.
2. **Step 1**: `InternalConfigure` was made private in `configureInternal` (`VariableHasValueCondition`).
3. **Step 2**: the typo `AddBarnch` → `AddBranch` was fixed in `IWaitAndPickActivity`, `WaitAndPickActivity` and the tests.
4. **Step 3**: the composition model between `Condition` and `StatefulWorkflowObject` through `VariableScope` was preserved.
5. **Step 4**: `IVariableContainer` was removed and split into `IVariableLookup` and `IVariableBinder`; `IVariableResetScope` and `IWorkflowLifecycle` were separated; local lookup was moved to `ILocalVariableLookup`.
6. **Step 5**: `ICondition.EnclosingActivity` was added for transitive parent activity lookup; `Condition.ParentActivity` was symmetrized.
7. **Step 6**: `IWhileActivity` and `WhileActivity` were moved to a pure loop model with a single `Body : IActivity` body (inheritance from `ExclusiveCompositeActivity` instead of `SequenceActivity`).
8. **Step 7 and naming (2026-11-11)**: the thin public facade `Workflows` with internal decomposition in `Internal/` was preserved; a concrete `CatchActivity` was implemented (optional recovery action); documentation and naming were aligned (`IWorkflowDependencyFactory` / `IWorkflowElementFactory`); W5 was fixed (`VariableScope.TryGetLocalVariable` `__CATCH` cleanup).

## Configuration serialization unification (Stage 5) — done

- **Core**: nodes and values were typed (`CONFIGURATION_NODE`, `ConfigurationNodes.EMPTY_NODE`, `CONFIGURATION_VALUE_TYPE` with 25 elementary IEC 61131-3 types), `IConfigurationReader` and `IConfigurationWriter` were updated, and the single `IConfigurationSerializable` contract with `IConfigurationDeserializationContext` was introduced.
- **JSON**: `JsonConfigurationReader` and `JsonConfigurationWriter` (`BeginDocument` / `EndDocument`, `Parse` / `Serialize`) implement the Core contracts with buffer checks via `valueTypeToDatatype`.
- **Workflow**: the construction and binding roles were split by ISP (`IWorkflowElementFactory`, `IWorkflowDependencyFactory`, `IWorkflowDependencyResolver`, `IWorkflowVariableBinder`, `WorkflowLoader`); serialization and deserialization were embedded through `IConfigurationSerializable` of activities, conditions and the root `Workflow`.

## Agreed architectural and design contracts

This overview keeps the type list of the previous implementation. The current type composition is given
in the [decision of 2026-12-04](#workflow-type-simplification-2026-12-04).

- **Lifecycle and exceptions**: `FailError : REFERENCE TO TOF_Core.ERROR` (`_FailError`) in `IActivity`/`Activity`; at the `Workflow` boundary (`Execute`, `RequestStart`, `RequestSuspend`, `RequestCancel`, `RequestReset`) work exceptions are caught, copied into `_FailError` and logged through `LogManager.TryLogException` without crashing the outer `AutomationController` (terminal OOM `RaiseIfAllocationFailed` is always propagated).
- **States and transitions**: 11 `WORKFLOW_ELEMENT_STATE` states including `ACTIVE_RESETTING` and `ACTIVE_FAILING` (`ACTIVITY_RESETTING_STATE` and `ACTIVITY_FAILING_STATE`); a transition from the `PASSIVE_SUSPENDED` pause is possible via `Resume` or `Cancel`, from completed states — `Reset`. `Workflows.GetAllowedTargetStateNames` builds diagnostics from the `IsTransitionAllowed` table.
- **Activities and conditions**:
  - `SequenceActivity` (tracks `_CurrentActivityStartPending`, passes `HaltReason`), `WhileActivity` (1 step per cycle, single `Body`), `IfElseActivity`, `WaitAndPickActivity` (two matched collections `_BranchConditions`/`_BranchActivities` with rollback on a failed `AddBranch`), `ParallelActivity` (`WAIT_ANY` cancels active branches and waits for them to leave `Busy`; `OnFailing` drains the branches before `PASSIVE_FAILED`), `TryCatchActivity` + concrete `CatchActivity` (`CaptureError(VAR_IN_OUT CONSTANT error : TOF_Core.ERROR)` and `_Error : TOF_Core.ERROR`, `Catch` starts only after `TryActivity` fully stops in a passive non-busy state without a stop timeout), `DelayActivity` (counts only active time and keeps the remainder on pause), `WaitConditionActivity`, `WaitVariableValueActivity`, `AssignVariableActivity`, `InvokeTaskActivity`.
  - Conditions (`Condition`, `CompositeCondition`, `NotCondition`, `TrueCondition`, `VariableHasValueCondition`, `CompareVariableCondition`): conditions declare no variables, and `Evaluate` takes no activity. Named operands resolve through `EnclosingActivity.TryGetVariable` (activity, nearest parents, workflow) or through the associated workflow when detached; `CompareVariableCondition` uses `GENERIC_VALUE.CompareTo` for numeric/text pairs.
- **Dynamic assembly, variables and dependencies**:
  - `WorkflowElementFactory.CreateElement` registers dynamic elements in `Workflow` immediately after the allocation check and before returning the borrowed interface ([Guides/WorkflowConstruction.md](../../Guides/WorkflowConstruction.md)).
  - `CreateLocalVariable` (scalars of simple types, retention of initial values and reset on a successful owner `Reset`) and `CreatePlcBoundVariable` (a borrowed PLC signal) on an `Activity` or `Workflow`; the shared local namespace rejects duplicates. Conditions have no local variable scope.
  - Dependencies of `InvokeTaskActivity` and `CompareVariableCondition` are explicitly split into embedded (Workflow takes ownership, checks `SelfAddress` uniqueness, stores the type and configuration) and external (the recipe keeps a stable key, ownership stays with the application). See binding assembly for [comparers](#compare-variable-configuration-api-2026-12-05) and [tasks](#invoke-task-binding-api-2026-12-05).

## Architectural assessment and open boundaries

- The `Activity → Composite/Leaf → Workflow` composition suits nested multi-cycle recipes; `Condition.TryGetVariable` performs one lookup through `EnclosingActivity` or through the associated workflow when detached (WCET estimation on deep trees — on the target PLC).
- Assembling a scenario from code without JSON (`DemoWorkflowController.addMoveFromToActivity`) requires consistent creation, registration, configuration and attachment; to simplify this, `WorkflowElementFactory.CreateElement` and an example in `Guides/WorkflowConstruction.md` are provided.

<a id="workflow-schema-field-constants-2026-12-15"></a>

## 2026-12-15. Schema field constants in `WorkflowConfiguration`

The owner approved exposing shared version 1 workflow configuration field names as `VAR_OUTPUT CONSTANT`
members of `WorkflowConfiguration` (`FIELD_*`) together with `FORMAT_VERSION : UINT := 1`.
`WorkflowConfiguration`, `WorkflowLoader` and `Workflow` use these shared constants; element-specific field
names are `VAR CONSTANT` members of the owning function block or its common base. All built-in activities
and conditions use constants instead of duplicated string literals. The values are unchanged, so existing
v1 recipes remain compatible. `FORMAT_VERSION` is shared by `Workflow.Serialize` and `WorkflowLoader.Load`.

New field placement rule: shared node-header, literal, dependency-binding and cross-element fields belong to
`WorkflowConfiguration.FIELD_*`; an element-specific field is a `VAR CONSTANT` in its FB or nearest common base
(for example, ADS fields in `AdsVariableActivity`). Do not add element-private fields to `WorkflowConfiguration`;
custom elements define local constants. Keep values unchanged when extracting constants; do not change
`FORMAT_VERSION` for a literal-only refactor.


## 2026-12-24. Simplification of `TOF_Workflow` interfaces and serialization naming

The owner approved simplifying `TOF_Workflow` for readability without changing runtime behavior or the JSON v1
recipe format:

- **`WorkflowLifecycleObject`** (renamed from `StatefulWorkflowObject`): explicitly `IMPLEMENTS IWorkflowLifecycle,
  IVariableScope` and declares the 8 previously missing `IWorkflowLifecycle` members (`RequestStart`,
  `RequestSuspend`, `RequestCancel`, `RequestReset`, `StartingAllowed`, `SuspendingAllowed`, `CancellingAllowed`,
  `ResettingAllowed`) as `ABSTRACT`.
- **`IVariableScope`**: merges `IExternalVariableBinder`, `IOwnedVariableScope`, and
  `IWorkflowLifecycle.TryGetVariable` into one cohesive interface (8 methods backed by `_VariableScope`).
  `IWorkflow` extends `IWorkflowLifecycle, IVariableScope`; `IActivity` extends `IWorkflowElement,
  IWorkflowLifecycle, IVariableScope`. `ICondition.TryGetVariable` remains on `ICondition` (conditions have no
  own variables or PLC bindings).
- **Merged recipe binding targets**: `IWorkflowTaskBindingTarget.BindTask` moved into `IInvokeTaskActivity` and
  `IWorkflowComparerBindingTarget.BindComparer` moved into `ICompareVariableCondition` (zero external uses
  outside `TOF_Workflow`; resulting interfaces remain small and cohesive).
- **Renames**: `IWorkflowVariableBinder` -> `IWorkflowLoadVariableBinder` (distinguishes one-shot load callback
  from variable scope), `IWorkflowDependencyFactory` -> `IWorkflowObjectFactory`, `WorkflowConfiguration` ->
  `WorkflowSerialization`. `WorkflowLoader`, `IWorkflowDeserializationContext`, `IWorkflowElementFactory`,
  `IWorkflowDependencyResolver`, `WorkflowConfigurationException`, `VariableScope` (internal), and
  `IWorkflowRebindTarget` (hidden internal) keep their names.
- All cross-library `TOF_Core` serialization contracts updated to `ISerializable`, `IDeserializationContext`,
  `ISerializationReader`, `ISerializationWriter`, `SERIALIZATION_NODE`, `SERIALIZATION_VALUE_TYPE`, and
  `SerializationValueTypes`.

## 2026-12-24. ASCII case-insensitive workflow variable names and IEC type parsing

The owner approved making workflow variable names and elementary IEC type parsing case-insensitive while keeping
qualified element/dependency type names, JSON field names, and `IWorkflowDependencyResolver.FindExternalDependency`
keys unchanged:

- **Variable key comparer**: `VariableScope._Variables` (`Dictionary<0>`) and `VariableScope.TryRebindPlcVariable`
  use the shared `TOF_Comparison.StringComparers.AsciiCaseInsensitive` instance (including its
  `EqualsAsciiIgnoreCase` buffer helper), replacing the former internal
  `Variables/Internal/AsciiCaseInsensitiveKeyComparer`. It folds only ASCII letters (`A`–`Z` to `a`–`z`) with
  masked 64-bit FNV-1a hashing and zero dynamic allocations; non-ASCII UTF-8 bytes stay byte-exact.
  The originally declared key casing is preserved for enumeration, JSON serialization, and diagnostics. Names
  differing only by ASCII case are treated as duplicates within the same scope.
- **`WorkflowSerialization.ParseIecTypeName`**: normalizes input with `Tc2_Utilities.F_ToUCase`, matching
  `ParseComparisonOperator` and `ParseLogicalOperator`. `FormatIecTypeName` continues writing canonical uppercase.
- **Unchanged**: qualified element/dependency type names (`TOF_Workflow.*`), JSON member names, and external
  dependency resolver keys.

## 2026-12-25. Moving recipe binding methods from `Workflows` onto target interfaces

The owner decided to move `BindEmbeddedTask` / `BindExternalTask` and `BindEmbeddedComparer` /
`BindExternalComparer` from `Workflows` directly onto `IInvokeTaskActivity` / `InvokeTaskActivity` and
`ICompareVariableCondition` / `CompareVariableCondition`, replacing the low-level `BindTask(task, kind, key)` and
`BindComparer(comparer, kind, key)` methods:

- **`IInvokeTaskActivity` / `InvokeTaskActivity`**: exposes `BindEmbeddedTask(task)` and
  `BindExternalTask(task, key)` backed by the private helper `bindTask` (with the existing validation and
  `DEPENDENCY_BINDING_KIND` state updates unchanged).
- **`ICompareVariableCondition` / `CompareVariableCondition`**: exposes `BindEmbeddedComparer(comparer)` and
  `BindExternalComparer(comparer, key)` backed by the private helper `bindComparer`.
- **`Workflows`**: removed the 4 wrapper methods, the 2 private `bindPersisted*` helpers, and the unused
  `Service methods` folder.
- **`WorkflowLoader`**: dispatches `EMBEDDED` vs `EXTERNAL_KEY` in `attachDependencyToTarget` to the new methods.
- **Compatibility**: breaking for ST callers of `Workflows.Bind*Task` / `Workflows.Bind*Comparer` and custom
  implementations of `IInvokeTaskActivity` / `ICompareVariableCondition`. JSON v1 format, ownership transfer,
  borrowing rules, and `Configure` / `SetComparer` execution-only contracts are unchanged.

## 2026-12-25. Promoting `WorkflowElementFactory` and removing `Workflows.CreateElement`

The owner decided to remove the pass-through `Workflows.CreateElement` wrapper and expose
`PROGRAM WorkflowElementFactory` directly from `Configuration/` (keeping the name without renaming for now):

- **`WorkflowElementFactory`**: moved from `Configuration/Internal/` to `Configuration/`, dropped `INTERNAL`, and
  converted declaration and public member comments to DocGen. It remains a `PROGRAM` coordinator that checks
  built-in types, falls back to an optional `IWorkflowElementFactory`, validates the result, and registers it with
  the owning `Workflow`; it does not implement `IWorkflowElementFactory`.
- **`Workflows`**: removed `CreateElement` and updated `<description>` to point to `$WorkflowElementFactory`.
- **Callers and docs**: updated `WorkflowLoader`, `DemoWorkflowController`, `WorkflowContractTestFixture`,
  `WorkflowOnlineChangeLifecycleTest`, DocGen comments, and `Guides/WorkflowConstruction.md`.
- **Compatibility**: breaking for ST callers of `Workflows.CreateElement` (use `WorkflowElementFactory.CreateElement`).
  Runtime behavior, ownership rules, and JSON v1 format are unchanged.

<a id="workflow-state-helpers-and-target-names-2026-12-25"></a>

## 2026-12-25. `Workflows.IsStoppingState`, `IsTransitionAllowed` and `GetAllowedTargetStateNames`

The owner moved the state-classification and transition-table helpers directly into `PROGRAM Workflows` (removing
them from `WorkflowElementHelper`) and renamed `FormatAllowedTargetStateNames` to `GetAllowedTargetStateNames`:

- **`Workflows.IsStoppingState(state)`**: promoted from `WorkflowElementHelper.IsStoppingState` with the same
  body (`ACTIVE_CANCELLING`, `ACTIVE_SUSPENDING`, `ACTIVE_FAILING`) and no side effects.
- **`Workflows.IsTransitionAllowed(currentState, newState)`**: moved into `Workflows` directly (replacing the
  delegating wrapper to `WorkflowElementHelper`).
- **`Workflows.GetAllowedTargetStateNames(currentState)`**: replaces `FormatAllowedTargetStateNames` and iterates
  `WORKFLOW_ELEMENT_STATE.PASSIVE_READY TO WORKFLOW_ELEMENT_STATE.ACTIVE_FAILING` in enum declaration order instead
  of the former `DISPLAY_ORDER` constant array.
- **Compatibility**: breaking for ST callers of `Workflows.FormatAllowedTargetStateNames` (use
  `Workflows.GetAllowedTargetStateNames`) and any caller expecting the previous `DISPLAY_ORDER` string order.

<a id="workflow-explicit-non-zero-owner-2026-12-25"></a>

## 2026-12-25. Explicit non-zero workflow association (removing `workflow := 0` inheritance)

The owner removed parent-inherited workflow resolution from `IWorkflowElement` / `Activity` / `Condition` and
required an explicit shared non-zero workflow on both parent and child:

- **`Activity.Workflow` and `Condition.Workflow`**: now return `_Workflow` directly in `O(1)` instead of walking
  `_ParentActivity` / `_ParentCondition`.
- **`WorkflowElementHelper.ValidateElementAttachment`**: rejects attachment whenever `parentWorkflow = 0`,
  `childWorkflow = 0`, or `childWorkflow.SelfAddress <> parentWorkflow.SelfAddress` (replacing the previous rule
  that allowed an unassociated child subtree to inherit a parent's workflow).
- **`Activity` and `Condition` internal lookups**: read `_Workflow` directly (removing local `ownerWorkflow` lookups);
  `RebindWorkflow` continues leaving a zero association unchanged.
- **Compatibility**: breaking for callers that passed `workflow := 0` to child activities or conditions attached to
  a workflow graph; pass the owning `workflow` explicitly. `Guides/WorkflowConstruction.md` and the `IWorkflowElement`,
  `IActivity` and `ICondition` DocGen contracts are updated.

<a id="workflow-oom-task-boundary-2026-12-30"></a>

## 2026-12-30. Workflow OOM checks moved to task boundaries and centralized allocation

With owner approval, `TOF_Workflow` adopted the repository-wide allocation and task-boundary OOM model:

- **Centralized allocation**: `WorkflowSerialization` and `VariableStorage` byte allocations use
  `TOF_Core.DynamicMemoryManager.AllocateBytes`; `WorkflowElementFactory` (all 22 built-in types),
  `WorkflowLoader`, and all Workflow exception `Clone()` methods use `EnsureAllocated`. `WorkflowElementFactory`
  assigns the interface unconditionally in each branch after `EnsureAllocated` and drops the trailing null check
  (unknown type names still return `0`).
- **Replaced prior guarantees**:
  - Replaces `#2026-12-05` internal `RaiseIfAllocationFailed()` polling in `Workflow`, `Activity`,
    `ExclusiveCompositeActivity`, `TryCatchActivity`, `ParallelActivity`, `AdsVariableActivity`,
    `AssignVariableActivity`, `InvokeTaskActivity`, `CompareVariableCondition`, `VariableEqualsValueCondition`,
    `WorkflowElementFactory`, `WorkflowLoader`, and `VariableStorage`.
  - `Activity.TryGetVariable`, `Condition.TryGetVariable`, `VariableStorage.TryGetLocalVariable`, and
    `VariableStorage.TryRebindPlcVariable` no longer poll `HasAllocationFailed`; they contain directly caught OOM
    and otherwise follow nested operation results.
  - When OOM is caught inside a workflow or activity boundary, remaining workflow actions or cleanup may run in the
    current cycle before the owning PLC task boundary (`AutomationRunner.Execute` or standalone task epilogue)
    raises `RTSEXCPT_OUT_OF_MEMORY`.
