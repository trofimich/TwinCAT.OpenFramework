# Exceptions: E1–E9 summary and current contracts

Updated **2027-01-02**. Final state of the `Core/Exceptions` subsystem and the adjacent policies.

<a id="aggregate-fixed-capacity-array-2027-01-02"></a>

## 2027-01-02. Fixed-capacity embedded array and `Parameters` limit in `AggregateException`

With owner approval (2027-01-02), `TOF_Core.AggregateException` replaced its heap-allocated, geometrically growing
`_InnerExceptions` pointer buffer (`4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255`) with an embedded fixed-capacity array
configured via `TOF_Core.Parameters` (superseding the `AggregateException` buffer-growth entry of `2026-11-26` in
[Core.md](Core.md#dmm-aggregate-growth-2026-11-26)):

- **Embedded array and `Parameters` limit:** Added `Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT : UINT := 32`
  (`ParameterList="True"`), replaced `_InnerExceptions : POINTER TO IReadOnlyException` with
  `ARRAY [0..MAX(UINT#1, Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT) - 1] OF IReadOnlyException` (without
  `{attribute 'hide'}`), and removed `_InnerExceptionCapacity`, `INITIAL_INNER_EXCEPTION_CAPACITY`,
  `ensureInnerExceptionCapacity`, and public `AggregateException.MAX_INNER_EXCEPTION_COUNT` without a compatibility alias.
  Using `MAX(UINT#1, ...)` prevents `UINT` underflow if a consuming project overrides the parameter to `0`.
- **Recoverable overflow:** `AddInnerException` checks
  `_InnerExceptionCount >= Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT` before cloning or preparing a leaf
  cause and raises `StaticCollectionFullException` via `Exceptions.ThrowStaticCollectionFull`
  (`collectionName := "AggregateException"`, `capacity := TO_UDINT(...)`) instead of `RaiseAllocationFailure()`. This
  avoids tripping the fatal OOM latch on aggregate capacity overflow while preserving already stored entries; when the
  parameter is `0`, every leaf insertion is rejected before accessing slot `0`.
- **Lifecycle, `Clone`, and Online Change:** `Clear()` clears active slots `0..TO_DINT(_InnerExceptionCount) - 1`
  (`_InnerExceptions[i] := 0`), resets `_InnerExceptionCount := 0`, and calls `SUPER^.Clear()` without deleting
  borrowed dynamic causes. `CopyFields` drops buffer pre-reservation and delegates directly to `AddInnerException`.
  `Clone()` performs a single dynamic allocation (`SelfSize` includes the embedded array). Bitwise relocation during
  Online Change (`bInCopyCode = TRUE`) is safe between builds with the same capacity because no heap pointer or internal
  `ADR`/`REF=` binding is held; migrating from the prior `POINTER TO` layout or changing the parameter alters
  `SelfSize` and requires a full download/reinitialization.
- **Compatibility (breaking change):** External code referencing `AggregateException.MAX_INNER_EXCEPTION_COUNT` or
  catching `RTSEXCPT_OUT_OF_MEMORY` on aggregate overflow must migrate to
  `Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT` and `IStaticCollectionFullException`.

<a id="toerror-nothrow-and-logmanager-snapshot-2027-01-01"></a>

## 2027-01-01. Non-throwing `ToError` contract and unconditional `LogManager.TryLogException` stack snapshot

With owner approval (2027-01-01), the `IReadOnlyException.ToError` contract was clarified as explicitly non-throwing
and non-allocating across `TOF_Core`, enabling simplified diagnostic capture without redundant `Clone()` or
`__TRY ... __CATCH` wrappers at downstream catch boundaries:

- **Non-throwing `ToError` contract (`TOF_Core`):**
  - Updated DocGen on `IReadOnlyException.ToError`, `Exception.ToError`, `SystemException.ToError`,
    `GeneralException.ToError`, and `AggregateException.ToError` to declare that `ToError` must complete without
    raising exceptions or allocating dynamic memory (removing the obsolete `"formatting may follow the
    allocation-failure policy of the concrete formatter"` wording).
  - Descendants and external custom `IReadOnlyException` implementations invoked through `ToError` must handle empty
    or invalid states safely in `ToError`, `GetMessage`, `GetSourceDescription`, and `GetRootException` without
    allocating memory or raising exceptions. Standard acyclic inner-cause graphs are already enforced on `Throw` and
    `AddInnerException`.
- **Companion logging and workflow changes:**
  - `LogManager.TryLogException` now unconditionally copies the calling task's shared `SystemException` into
    call-local stack storage regardless of `_Filter <> 0`
    ([Core.md](Core.md#logmanager-unconditional-system-snapshot-2027-01-01)).
  - `Workflow.handleWorkflowException`, `TryCatchActivity.capturePendingError`, and `ParallelActivity.recordStopFailure`
    rely on non-throwing `GetLastException` and `ToError` directly without `__TRY ... __CATCH` conversion wrappers
    ([Workflow.md](Workflow.md#workflow-nothrow-catch-boundaries-2027-01-01)).
- **Compatibility:** Public signatures are unchanged; external custom `IReadOnlyException` implementations must
  respect the non-throwing, non-allocating `ToError` / `GetMessage` / `GetRootException` guarantee.

<a id="remove-exception-configure-2026-12-17"></a>

## 2026-12-17. Removal of `ConfigureDiagnostic` / `Configure` on exceptions and helper-based initialization throws

With owner approval, the diagnostic configuration methods added under V-2 were removed from `Core/Exceptions`, and
local initialization checks and timeout handling in `Automation` were moved into dedicated helpers that raise through
`TOF_Core.Exceptions.Throw*` for the enclosing `Initialize()` `__TRY/__CATCH` boundary:

- **`Core/Exceptions` cleanup (breaking change for external `Configure` callers):** `GeneralException.ConfigureDiagnostic`
  was removed with its body inlined back into `GeneralException.InternalThrow`, and the public `Configure` methods on
  `StandardException`, `TimeoutException`, `ClassInitializationException`, and `DataMemberNotSpecifiedException`
  (none of which were part of `I*Exception` interfaces) were removed. `SystemException.Configure` (`INTERNAL FINAL`)
  remains unchanged for native catch wrapping in `ExceptionManager.GetLastException`.
- **`Automation` initialization helpers:** `AutomationComponent.AdvanceInitializationTimer` (`PROTECTED FINAL`),
  `LeafAutomationComponent.validateParent`, and `BranchAutomationComponent` private helpers (`getRequiredChildByIndex`,
  `validateChildren` with `VAR_IN_OUT hierarchyError`, and `handleInvalidChild`) check preconditions, child
  diagnostics, and initialization timeout, raising `TimeoutException`, `DataMemberNotSpecifiedException`,
  `ClassInitializationException`, or `StandardException` when terminal `INVALID` occurs. `Initialize()` catches them
  through its existing `ProcessException` path (`CRITICAL` `_Error`, `LogManager.TryLogException`, and `INVALID`).
- **Tradeoffs and rejected alternative:** Eliminates DTO-style exception configuration and removes stack-allocated
  exception FBs from `Leaf`/`BranchAutomationComponent.Initialize`. Normal cycles and pending initialization scans
  allocate nothing; a terminal initialization failure occurs at most once per component and allocates one exception
  clone (turning into terminal OOM if dynamic memory is already exhausted). Direct `_Error.Fill` + `LogManager.TryLogError`
  without exceptions was rejected in favor of a single `ProcessException` / `TryLogException` reporting path.

<a id="exceptions-format-source-2026-12-13"></a>

## 2026-12-13. Shared qualified source formatting in `Exceptions.FormatSource`

With owner approval, `TOF_Core.Exceptions` received
`FormatSource(sourceNamespaceName, sourceClassName, sourcePOUName)` for the qualified diagnostic source. With a
non-whitespace class name and a POU name containing a dot, it uses the portion after the first dot as the method
name and appends `()` (`namespace.class.method()`). With equal class and dotless POU names it emits
`namespace.class()` without an extra dot. With a non-whitespace class name and a different dotless POU name it
emits `namespace.class.POU()`; a nonempty class with an empty POU name emits `namespace.class.()`. An empty or
whitespace-only class name selects the POU-only form `namespace.POU()`. Empty components retain the separator
implied by the preceding nonempty component, while parentheses are appended in every case, so all-empty
components return `()`. The result is `STRING(128)`, truncated without an ellipsis. The owner clarified on
2026-12-13 that `__POUNAME()` for properties can return `ClassName.PropertyName.Get`, so the full suffix must be
preserved, and confirmed the current equal-name and empty-component outputs on 2026-12-14 as correct.
Namespace and class inputs use default `STRING`; POU-name inputs and a single qualified POU path use
`STRING(128)`. `ERROR.TopSource` and `ERROR.RootSource`, plus `READ_ONLY_ERROR.GetSource` when combining both
layers, use `STRING(255)`.
`Exception.GetFullPOUName` originally delegated to it, `ERROR.FillSingle` delegates to it, and `Task.RecordChildError` calls
it directly instead of creating a synthetic `ERROR` with `EPOCH` timestamps; the private `Task.formatSource`
wrapper was removed. Source diagnostics now carry the exception-name form and the 128-character bound.

Update (2026-12-29): the owner approved removing the protected forwarding method
`Exception.GetFullPOUName`; exception implementations now call `Exceptions.FormatSource` directly with the same
arguments and result capacity. The formatting contract above is unchanged.

Rejected alternatives: keeping the synthetic `ERROR` (hidden dependency and an unnecessary object), duplicating
the concatenation in `Task` (two formatting rules), a generic `Strings` helper (the diagnostic-specific format
does not belong to a general string API), and keeping two formatter contracts (the original 255-character
`namespace.class.POU` form versus `GetFullPOUName`). Implemented in source code; `ExceptionsFormatSourceTest`
covers property-path extraction, empty components, separator behavior and 128-character truncation.

<a id="automation-runner-invalid-containment-2026-12-10"></a>

## 2026-12-10. AutomationRunner terminal INVALID containment and IErrorProvider diagnostics

The owner approved simplifying `AutomationRunner` and `IAutomationRunner` (superseding the non-OOM re-raise and
`ReadUnhandledException` clauses of `#automation-runner-boundary-2026-11-29`; terminal OOM priority,
`SystemDataWaitTime` behavior, and `STOPPED` output behavior remain unchanged):

- **Terminal `INVALID` containment for non-OOM errors.** Ordinary exceptions in controllers/components are handled
  by their own exception handlers. Because of this, no non-OOM exception may escape `AutomationRunner.Execute()`.
  Root configuration errors, root initialization transitions to `OPERATIONAL_STATE.INVALID`, and any unexpected
  non-OOM exception escaping `executeCycle` or `DynamicMemoryManager.CleanupMemory()` are recorded as a
  `CRITICAL` diagnostic, logged via `LogManager`, and transition the runner permanently to
  `AUTOMATION_RUNNER_STATE.INVALID` without re-raising.
- **Behavior while `INVALID`.** Subsequent `Execute()` cycles continue advancing `TOF_Core.System.Execute()`,
  `TOF_Core.LogManager.ExecuteCurrentTaskLogger()`, and `DynamicMemoryManager.CleanupMemory()` (with OOM latch
  checks), skip all root `Initialize`/`Execute` calls, and retain the initial failure diagnostic without
  overwriting `_Error` or spamming repeated logs.
- **Unified `IErrorProvider` diagnostics and `IAutomationRunner` contract.** `ReadUnhandledException` and
  `VAR_OUTPUT InitializationErrorMessage` (along with the secondary exception-code fields) are removed in favor of
  a single `_Error : TOF_Core.ERROR` exposed through `TOF_Core.IErrorProvider` (`Error`, `HasError`).
  `IAutomationRunner` extends `TOF_Core.IExecutable` and `TOF_Core.IErrorProvider`, and exposes
  `SystemDataWaitTime : LTIME`.
- **Terminal OOM priority preserved.** Fatal allocation failure (`DynamicMemoryManager.HasAllocationFailed` /
  `RaiseIfAllocationFailed`) continues to propagate `RTSEXCPT_OUT_OF_MEMORY` to the task boundary before
  transitioning to `INVALID`, building snapshots, or running normal `CleanupMemory()`.

<a id="copy-to-error-current-snapshot-2026-11-30"></a>

## 2026-11-30. Freshness of the CopyToError snapshot

The owner approved that every call to `ExceptionManager.CopyToError` produces a snapshot of
the current contents of the live exception and assigns the requested severity. This applies to
repeated copying of the same dynamic instance within one PLC scan, in particular
after an aggregate or an inner cause has changed. A previously copied `ERROR` remains
an independent snapshot. The lifetime and transport of the exception are defined by the current contract.

The identity-based cache from decision R-2 skipped payload changes. The agreed
semantics replace the R-2 caching rule. Handlers with the same context
may reuse an already copied `ERROR` if such an optimization becomes necessary based on failure-path measurements.
Direct copying without an identity cache is implemented, and a regression was added in
`AggregateExceptionPropagationTest`.

Update (2026-12-29): the owner approved removing `ExceptionManager.CopyToError` without a compatibility wrapper.
Call `IReadOnlyException.ToError` directly on a live, non-null exception, keeping it stable during conversion.
The freshness, severity and independent snapshot guarantees above stay unchanged.

<a id="registration-context-native-error-2026-11-30"></a>

## 2026-11-30. Rejection of registration outside a cyclic context

The owner approved retaining `RTSEXCPT_ACCESS_VIOLATION` for rejecting registration of a dynamic
object outside a cyclic context. Such a rejection neither sets nor clears the global
OOM latch. A failed actual allocation continues to use terminal OOM.

The owner approved keeping the manager responsible for attempting to release the passed
live dynamic object that belonged exclusively to the caller before the call. Using the old pointer
after a failure is forbidden. This preserves the behavior of direct `Clone` calls, which
register a freshly allocated object and rely on the manager on failure. The option of
checking in advance before `__NEW` and keeping ownership with the caller would require migrating
creation paths. The mandatory `FB_exit` contract is preserved.

With an invalid index, the native exception is now raised outside the terminal OOM handler.

## Lifetime and transport

- `Exception` is an event of the current PLC cycle; `ERROR` keeps a copied state longer (between cycles).
- Dynamic exceptions are created in `Clone` (`__NEW` → null guard → `DynamicMemoryManager.RegisterAutoDisposedObject`
  → payload copy) and belong exclusively to `DynamicMemoryManager` until `CleanupMemory` of the current task. Manual
  deletion, transfer between tasks or holding references after `CleanupMemory` is forbidden.
- `FB_init`, `FB_exit` and `FB_reinit` do not perform `Throw` and do not create dynamic exceptions (static templates
  are allowed without shared mutable use from several tasks).
- `ExceptionManager` has a per-task payload and a per-task `SystemException` wrapper; `DynamicMemoryManager` has a
  per-task auto-dispose registry. Outside a cyclic task, operations are rejected by a native guard without a heap
  exception.
- `Shutdown` (`CleanupAllTasks`) is allowed only with cyclic execution stopped.
- **Terminal OOM**: a global latch under a short critical section (`RaiseAllocationFailure`); after an allocation
  failure it is thrown immediately and again at the task boundary (`RaiseIfAllocationFailed`). The latch is not
  cleared in the next cycle (only application reinitialization does that). `Try*` methods contain a
  `HasAllocationFailed` check without clearing the latch and without raising an exception inside `Try`.
- Tasks without `AutomationRunner` perform the following at the end of every cycle, outside a recoverable catch:

```structuredtext
TOF_Core.DynamicMemoryManager.RaiseIfAllocationFailed();

TOF_Core.ExceptionManager.Cleanup();
TOF_Core.DynamicMemoryManager.CleanupMemory();
```

## Representation, zero-allocation throwing and nesting

- **Static facade `TOF_Core.Exceptions`**: `FormatSource` builds the bounded `namespace.class.method()` diagnostic
  source without allocation; exception implementations call it directly. `ThrowStandard`,
  `ThrowArgumentNotSpecified`, `ThrowArgumentOutOfRange`, `ThrowDataMemberNotSpecified`, `ThrowNullReference` and
  others format the message in a fixed stack buffer without a dynamic `StringBuilder`/`WideStringBuilder`.
- `ERROR_MESSAGE` = `WSTRING(Parameters.ERROR_MESSAGE_WIDE_CHAR_SIZE)` (by default **500** wide characters; the excess
  is truncated to `capacity - 1` + `WideStrings.ELLIPSIS` without a new overflow exception).
- Framework timestamps are captured on `Throw`; native timestamps — on `GetLastException` (for `SystemException` the
  date buffer was moved into `VAR_IN_OUT ERROR_MESSAGE`); `Clone` preserves timestamps.
- `SystemException` is a shared mutable wrapper of the current task: before nested handling that may trigger another
  native catch, call `Clone` or copy into `ERROR` via `ToError`.
- `ReThrowLastException` passes the caught code/context; a stored `IException` is passed via `Throw(exception)`.
- `Source` / `SourceMessage` are read-only references; `InnerException`, `GetRootException` and `GetInnerException`
  return `IReadOnlyException`. The graph of nested exceptions is checked for acyclicity before mutation
  (`StandardException`).
- `AggregateException`: at most `Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT` entries (default **32**),
  stored in an embedded fixed-capacity array (`MAX(UINT#1, ...) - 1`); exceeding the limit raises recoverable
  `StaticCollectionFullException` before preparing or cloning the next leaf element (without setting the fatal OOM
  latch); `Clear()` zeros active interface slots and resets `_InnerExceptionCount := 0`, and `Clone()` allocates the
  instance once without a separate inner-array allocation; `ToError` takes the root of the first cause and the
  message of the aggregate without throwing or allocating.
- For `Exception.ToError` and `SystemException.ToError`, the source and message are formatted once, and the root
  receives copies of the top; in `GeneralException`/`AggregateException` the top and the root may describe different
  objects.
- Former typos were renamed to `StringOverflowException` and `IncompatibleGenericValueTypeException` (the whole
  codebase was updated).
- Long diagnostic parameters (>255 characters) are passed via `VAR_IN_OUT CONSTANT`, and short ones
  (`STRING(255)` / `WSTRING(255)`) and `Concat`/`Append` helpers — by value.

## Policies, logging and a known runtime limitation

- `IExceptionHandlingPolicy` analyzes the context and returns `EXCEPTION_REACTION` without raising or handling nested
  exceptions; `IGNORE` keeps logging but does not record `ERROR` and does not stop the component (except the
  `Initialize`, `Reset` and `OnRecover` phases in `Automation`, which have fixed `CRITICAL`/`STOPPED` or `INVALID`
  behavior).
- Logging APIs accept `IReadOnlyException` (borrowed only for the duration of the call); `SimpleTextFileLogger` uses a
  zero-allocation ring buffer of 50 slots; `AdsLogger` passes `messageNumber` also for a singleton aggregate.
- **Principle of rational exception use**: normal expected results are expressed through a return value / state
  (`Try*`, absence, waiting), and exceptions only for interrupting an operation that is impossible under the contract
  (`Concepts/Exceptions/ExceptionsConcept.md#when-to-use-exceptions`).
- **Known limitation of Build 4026.27/28**: on the primary `F_RaiseException` the owner observed native code
  `3902013441` instead of `28`. The wrapper preserves the received code but cannot restore information lost before
  `__CATCH`.

<a id="error-snapshot-2026-11-24"></a>

## 2026-11-24. Exception lifetime and the ERROR copy

**Scope.** Six `Core/Data/Errors` objects, `IReadOnlyException`, `IException`, four `ToError` implementations,
passing and cleanup in `ExceptionManager` and `DynamicMemoryManager`, call sites in Automation,
Workflow and the loggers, the existing snapshot tests and the native wrapper. Specific `Clone` implementations of
other types were considered only as a dependency of this path. The check is static; the PLC and the tests were not run
in this pass.

| Area | What was confirmed by the code |
| --- | --- |
| `IReadOnlyException` and `IException` | `IReadOnlyException` borrows a live object or its nested causes. Some properties return an ST-mutable `REFERENCE TO` with a read contract. `IException.Clear` changes the source data. `GetMessage` and `GetSourceDescription` return values. |
| `ExceptionManager` and cleanup | The framework payload and the static `SystemException` are separate for each task. The next native catch in the same task overwrites the wrapper. `CleanupMemory` resets the framework payload before releasing registered instances. `IReadOnlyException` or references to its fields must not be carried across this boundary. |
| `ERROR.Fill`, `Clear` and access | Two copies of the message strings, two sources, severity and both timestamps are kept in their own fields. After `ToError` this data is retained while the `ERROR` itself lives and is not cleared or replaced. `IErrorProvider.Error` returns the component's live borrowed record. `HasError` of the `ERROR` itself checks `TopMessage`. |
| The four `ToError` | `Exception` and `SystemException` copy identical top/root. `GeneralException` copies the chain message and the deepest cause separately. `AggregateException` copies the aggregate message and the deepest cause of the first element. All four ignore an unbound target and collect diagnostics before `Fill`. |
| Consumers | `AutomationComponent.ProcessException` makes the required copy before `TryLogException`. `CatchActivity` retains `ERROR` before performing recovery. `StatefulWorkflowObject.CaptureExecutionException` stabilizes the static native wrapper by cloning before subsequent callbacks and records a fallback message when conversion fails. |

### Fixed — exception replaced by a filter in the log

[LogManager.TryLogException](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/LogManager.TcPOU)
previously read `exception.ClassName`, called the shared `ILogFilter.ShouldLog`, and then passed the same
`IReadOnlyException` to the backend. The filter may process another native exception without re-entering LogManager.
The [GetLastException](../../Sources/TwinCAT.OpenFramework.Core/Exceptions/ExceptionManager.TcPOU) call would then
fill the same wrapper with a new code, catch site and timestamps. The backend would read the second exception
as the first. The already copied `AutomationComponent.Error` would stay from the first, so the component state and
the log could diverge. `ILogFilter` forbids re-entry into LogManager but does not forbid nested exception processing.
`IExceptionHandlingPolicy` has a separate explicit prohibition of such nesting.

On 2026-11-24 a local `SystemException` was added. If a filter is configured and the incoming interface matches the
reloadable wrapper of the current task, the code, catch point and timestamps are copied to the local FB before the
callback. The backend reads this FB during the synchronous call. The type, format, signatures and the admissibility of
nested exception handling in the filter are preserved. The copy occupies stack space in the call and does not
allocate the heap. In `CurrentTaskLoggerRoutingTest` the filter overwrites the original and rejects the record, and
the fixture separately checks the replacement of the original code and the primary catch point in the queue message.

### EventLoggerMessage and terminal OOM — 2026-11-24

In Core, `InternalTrySend` could continue native `CreateEx` if the `EventEntry` getter caught terminal OOM and
returned an entry. A guard was added before the work, after the getter, after creating and setting the JSON, and after
Send. A successfully created native instance remains accounted for normal release. `Loggers.EventLogger`
already checks the latch near the native send and has a separate `ILogger` contract. The owner operates each
EventLoggerMessage instance in a single task. The forced-failure check is separated from the normal run.

### Confirmed formatting specifics

- On 2026-11-24 it was agreed to keep the edge messages. `GeneralException.ToError` takes the wrapper message with its
  error code and separately the deepest cause. In a leaf the fields are identical. `AggregateException.ToError` copies
  the entry count and the root of the first branch. `GetMessage()` preserves the chain or list format.
- `ToString()` prints identical text once. Different messages share the capacity after reserving the separator; the
  shorter one frees space for the longer one. Source and time are appended in the remainder. The expectation was
  updated in the main runner.
- `ToString` promises to stop formatting after truncation. `WideStrings.TryAppendFit` returns `TRUE` when it has
  truncated the text to an ellipsis normally, so `ToString` continues to process the remaining fields. A discrepancy
  between the DocGen and the call flow was confirmed. No incorrect final text caused only by continuing these
  appends was established. On 2026-11-24 the DocGen was refined to describe the result without promising early
  termination.

### Coverage and status

`AggregateExceptionPropagationTest` checks message copies and severity within one call.
`SystemExceptionCloneTest` checks that the first exception is preserved in the clone after the wrapper is reconfigured.
On 2026-11-24 `StandardExceptionChainTest` was converted to `MultiCycleTest`. It keeps the previous checks of the
chain and copies `ERROR` in the first cycle. In the next PLC cycle it checks the message, sources, severity,
timestamps, the formatted UTC and `Clear`. The fixture does not keep exception interfaces between cycles.

On 2026-11-24 the owner reported a failure of `ExceptionTest/StandardExceptions` in the capacity check.
The fixture wrote code units through a pointer and relied on zeros after the text. Now it explicitly
terminates the input string in both scenarios, builds the reference independently of `WideStrings.AppendFit255`
and compares the whole result including the zero word. The source and UTC are requested in both scenarios.

<a id="aggregate-buffer-growth-2026-11-26"></a>

### Geometric growth of the AggregateException buffer and the DynamicMemoryManager registry — 2026-11-26

- In `AggregateException`, reallocation of `_InnerExceptions` by `+1` on every `AddInnerException` was eliminated. A
  private field `_InnerExceptionCapacity : UINT`, a constant `INITIAL_INNER_EXCEPTION_CAPACITY : UINT := 4` and a
  private method `ensureInnerExceptionCapacity` were added; the latter expands the array in the sequence
  `4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255`.
- The limit check `_InnerExceptionCount >= MAX_INNER_EXCEPTION_COUNT` in `AddInnerException` remains before cloning or
  preparing the incoming cause. `Clear()` resets `_InnerExceptionCapacity := 0` together with releasing
  `_InnerExceptions`. `CopyFields` reserves capacity for the source elements before the add loop.
- In `DynamicMemoryManager` the cycle counter in `cooperativeCleanupMemory` is read directly from
  `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount`, and the registry buffer grows from
  `INITIAL_BUFFER_CAPACITY = 16` by doubling, with protection against overflow of the `UDINT` size in bytes.
- Regression scenarios were added: `AggregateExceptionGrowthTest` (`ExceptionTest/AggregateBufferGrowth`, the 13th test
  in `ExceptionTestGroup`) and `DynamicMemoryRegistryGrowthTest` (`ObjectLifetimeTest/RegistryGrowthAndReuse`, the 5th
  test in `ObjectLifetimeTestGroup`).
- *(Superseded for `DynamicMemoryManager` fallback cleanup on 2027-01-02: see
  [Core.md](Core.md#dmm-remove-cooperative-cleanup-2027-01-02) for the removal of `cooperativeCleanupMemory`,
  `MissedCleanupCount`, and `LastSystemTaskCycleCount`; see also
  [#aggregate-fixed-capacity-array-2027-01-02](#aggregate-fixed-capacity-array-2027-01-02) for `AggregateException`.)*

<a id="exceptions-cycle-impact-audit-2026-11-26"></a>

### End-to-end audit of rational exception use and the impact of failure paths on PLC cycle time — 2026-11-26

- Confirmed rule violations (P1/P2) — **fixed 2026-11-26**:
  - **V-1 (`SimpleTextFileLogger.Execute` and `processPendingMessages`)**: internal control flow through
    `ThrowStandard` with immediate catching in its own `__CATCH` was removed; it was replaced by a direct transition
    to the `FAILED` state.
  - **V-2 (`LeafAutomationComponent.Initialize` and `BranchAutomationComponent.Initialize`)**:
    `GeneralException.ConfigureDiagnostic` and `Configure(...)` were added on `StandardException`, `TimeoutException`,
    `DataMemberNotSpecifiedException`, `ClassInitializationException`; the local checks and the timeout in `Initialize`
    were moved to stack configuration without `__NEW`, `RegisterAutoDisposedObject` and `F_RaiseException`
    (superseded on 2026-12-17 by
    [#remove-exception-configure-2026-12-17](#remove-exception-configure-2026-12-17)).
  - **V-3 (`HowTo`)**: `DynamicMemoryManager.CleanupMemory()` was added to `BuildDiagnosticMessageExample` and
    `IOModelsExample`, and `TOF_Core.System.Execute()` to 5 standalone examples (`ExceptionSnapshotExample`,
    `JsonConfigurationExample`, `SingleCycleTestExample`, `MultiCycleTestExample`, `GroupedTestExample`).
- Architectural failure-path optimizations (approved by the owner and **implemented 2026-11-26**):
  - **R-1 (`FileSystem` + `Task.handleRunning`)**: native OS errors (`bError = TRUE`, `nErrId`) in `OnRunning` of all
    15 `FileSystem` tasks were converted from `ThrowFileSystem` to `processingState := TASK_PROCESSING_STATE.ERROR`
    with `stopReasonMessage` formatted via `TOF_Core.Exceptions.ERROR_CODE_PREFIX`, and logging
    `TryLogDiagnosticMessage` was added to `Task.handleRunning` on the transition to `TASK_STOP_REASON.FAILURE`
    (the invalid configuration checks `ThrowDataMemberNotSpecified` / `ThrowInvalidPath` and
    `FileHandleResourceManager.executeAcquire` are still left on exceptions).
  - **R-2 (`ExceptionManager.CopyToError` + `Workflow.LogStateChanges`)**: per-task caching of `ERROR` was added in
    `ExceptionManager.CopyToError` for dynamic exceptions (eliminating repeated `ToError` formatting when an exception
    is raised through the `Activity` -> `Workflow` / `CatchActivity` hierarchy) plus the
    `IWorkflow.LogStateChanges : BOOL` property (default `TRUE`) to control `INFORMATION` logging of state
    transitions.
  - **R-5 (`QueuedLogger.MaxMessagesPerExecute`)**: the constant
    `Parameters.QUEUED_LOGGER_MAX_MESSAGES_PER_EXECUTE : UINT := 16` and the
    `QueuedLogger.MaxMessagesPerExecute : UINT` property were added to limit the number of messages drained per
    `Execute()` cycle, and `QueuedLoggerAggregateTest` was updated.


<a id="automation-runner-boundary-2026-11-29"></a>

## 2026-11-29. AutomationRunner cycle boundary and behavior in STOPPED

The owner approved the following decisions in chat.

- One `AutomationRunner` owns the cyclic task boundary and receives the array of its roots. A regular
  unhandled exception from a cycle service or a root stops the traversal. The Runner copies `ERROR` before cleanup,
  clears the task-local payload and the auto-release registry, and passes the primary code from `__CATCH` to the
  native raise. Code transformation by the runtime itself remains a platform boundary.
- `ReadUnhandledException` on a concrete `AutomationRunner` copies the last completed snapshot into
  the caller's storage. Formatting and cleanup-exit failure codes are available separately. On a formatting
  failure the Runner keeps the primary code and records a fallback message. The snapshot does not borrow
  the task-local exception object. This method does not extend `IAutomationRunner`.
- Terminal OOM has priority. If the latch is already set, the Runner raises OOM outside the recoverable handler
  before forming the snapshot and performing the normal cleanup. Keep the current latch synchronization until
  non-variable synchronized reading is qualified on real targets.
- `SystemDataWaitTime` shows the time until the `Parameters.SYSTEM_DATA_WAIT_DIAGNOSTIC_DELAY` threshold (30 s by default)
  and keeps the last count after readiness. Waiting for readiness remains unbounded. At the threshold,
  one warning attempt is allowed.
- In `STOPPED`, the command source for `AnalogOutput` and `DigitalOutput` remains the application. A separate
  stop command requires the requirements of the specific equipment, in particular for the value on converter failure
  and for the moment the command is restored after `Reset`.

The Runner boundary is implemented and the DocGen of the wait time is refined.

## 2026-12-29. Non-throwing GetLastException and native FB error reporting

The owner confirmed that `ExceptionManager.GetLastException` must always return a non-null
`IException` without raising, allocating or calling user code (assuming valid memory). It uses the
calling cyclic task index with explicit bounds checks, retains the separate framework payload and native
wrapper in each task, and neither raises nor changes the fatal allocation latch. Native capture reads
the cached local and UTC clock values, not the clock acquisition path.

Outside the generated cyclic task table the manager returns a static internal `UnavailableException`.
This object has a fixed non-empty message, no captured original code or location, and default timestamps.
`Clear` is a no-op; source references remain read-only by contract. No task slot is read or overwritten.
Explicit cloning follows the usual cyclic task allocation and auto-disposal contract, outside the
no-throw retrieval operation. The throwing context requirements of `Throw`, `ReThrowLastException` and
`DynamicMemoryManager` are unchanged.

Standard Beckhoff FBs report operational errors through their outputs or HRESULT, rather than raising
exceptions in Build 4026 (owner-confirmed). Remove exception handlers that only wrap such native calls;
keep handlers protecting framework exceptions, callbacks and genuine throwing cleanup or formatting
operations. Native file-close status and EventLogger HRESULT checks remain in place.

<a id="oom-task-boundary-checks-2026-12-30"></a>

## 2026-12-30. OOM checked at PLC task boundaries; current cycle allowed to finish

The owner approved allowing the current PLC cycle to finish after a caught OOM and moving global latch checks
exclusively to PLC task boundaries (two synchronized reads per normal cycle under `AutomationRunner`):

- **Immediate detection preserved**: failed `__NEW` still latches `_AllocationFailed := TRUE` and raises
  `RTSEXCPT_OUT_OF_MEMORY` immediately via `EnsureAllocated` / `AllocateBytes` / `RaiseAllocationFailure`.
  Successful allocations do not read the latch.
- **Task boundaries**: `AutomationRunner.Execute()` calls `RaiseIfAllocationFailed()` outside recoverable handlers
  at entry (before services, logging, or roots) and as the final action after diagnostic handlers and
  `CleanupMemory()` across all states. All post-entry paths (including diagnostic or cleanup failures) reach the
  final check or propagate fatal OOM. Standalone tasks must enforce the same entry + final boundary.
- **Replaced prior guarantees**:
  - Replaces the per-phase, per-root, `CATCH`, and post-callback `RaiseIfAllocationFailed()` / `HasAllocationFailed`
    checks previously recorded in `AutomationRunner`, `AutomationComponent` hierarchies, `ExceptionManager.Throw` /
    `ReThrowLastException`, `SystemException.Clone`, `UnavailableException.Clone`, `DynamicMemoryManager.RegisterAutoDisposedObject`,
    and `Try*` methods.
  - After a caught OOM in a cycle, later roots, error policies, I/O, logging, `INVALID` transition, diagnostics,
    and `CleanupMemory()` may run before the final `RTSEXCPT_OUT_OF_MEMORY` escapes. Subsequent task entry while
    the latch is set still fails immediately before services, logging, or roots.
  - `Throw` / `ReThrowLastException` / `Clone` / `RegisterAutoDisposedObject` remain bounded without recursive OOM
    loops because failed `__NEW` calls `RaiseAllocationFailure()` directly without throwing a framework exception.
