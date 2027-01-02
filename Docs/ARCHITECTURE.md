# Architecture map

Updated **2026-12-30** (release `1.0.13.0`, TwinCAT 3.1 Build 4026). This is an overview map of the agreed
boundaries between subsystems; detailed contracts live beside the declarations in the code.

- **Solution**: `Sources/TwinCAT.OpenFramework.sln`. ST is stored in XML/CDATA (UTF-8 with BOM and CRLF); existing
  object IDs and `[TwinCAT Open Framework ...]` placeholders in `.plcproj` are preserved.
- **`Core` (`TOF_Core`)**: `Object`/`IObject` (`Equals`/`GetHashCode` by identity and address), `GENERIC_VALUE`
  (25 `GENERIC_TYPE_CLASS` categories, borrowing/cloning/adoption), `DynamicMemoryManager` (per-task registry,
  centralized `EnsureAllocated`/`AllocateBytes`, terminal OOM latch + `HasAllocationFailed`/`RaiseIfAllocationFailed`),
  `ExceptionManager` (per-task payload), `TOF_Core.Exceptions`
  (zero-allocation facade), `ERROR` and `ERROR_MESSAGE` (`WSTRING(Parameters.ERROR_MESSAGE_WIDE_CHAR_SIZE)` = 500),
  `System` (per-task readiness/time/cycle count), `LogManager` (task-local
  `CurrentTaskLogger`/`ExecuteCurrentTaskLogger` with per-task re-entry protection),
  `IEventLoggerMessage`/`EventLoggerMessage`/`FixedEventLoggerMessage`/`ConfigurableEventLoggerMessage`,
  `IAlarm`/`IEventLoggerAlarm`/`EventLoggerAlarm`/`FixedEventLoggerAlarm`/`ConfigurableEventLoggerAlarm`,
  `IAlarmGroup`/`IConfigurableAlarmGroup`/`AlarmGroup`/`FixedAlarmGroup<N>`/`ConfigurableAlarmGroup<N>`,
  `ISerializable` / `ISerializationReader` / `ISerializationWriter` /
  `IDeserializationContext`, base `Actions`/`Events` interfaces.
- **`Comparison` (`TOF_Comparison`) & `Collections` (`TOF_Collections`)**:
  - `Comparison` provides comparison and equality strategies for `GENERIC_VALUE`: `StandardComparers` exposes
    native `IComparer` instances (including compatibility `StringComparer`/`WStringComparer` for `STRING(255)` /
    `WSTRING(255)`), and `StringComparers` exposes 7 stateless, zero-allocation, capacity-bounded string
    comparers (`Ordinal`, `AsciiCaseInsensitive`, `WStringOrdinal`, `WStringAsciiCaseInsensitive`, `Natural`,
    `TrimmedOrdinal`, `TrimmedAsciiCaseInsensitive`) that each implement both `IComparer` and `IEqualityComparer`
    for lengths beyond 255 characters. `GENERIC_VALUE.CompareTo` implements NaN-first ordering, exact mixed
    integer/real comparison and full string comparison.
  - `Collections` (`List`, `ByteList`, `Dictionary`, `UniqueSet`, `Queue`, `Stack`) use `no_assign` (bitwise copy
    forbidden), a hash backend in `Dictionary`/`UniqueSet`, `AllocateBytes`/`EnsureAllocated` for dynamic storage
    and enumerators, an optional default `CompareTo` in `List.Sort`, and `IEnumerable.CreateEnumerator` cursors with
    explicit release.
- **`Automation` (`TOF_Automation`)**: `MAIN → AutomationRunner → AutomationController<N> / CompositeAutomationComponent<N> / LeafAutomationComponent`.
  - `AutomationRunner` (`IAutomationRunner` extending `TOF_Core.IExecutable` and `TOF_Core.IErrorProvider`) takes the
    root array in `FB_init`, has `WAITING_FOR_SYSTEM_DATA`, `INITIALIZING`, `RUNNING`, and `INVALID` states, runs
    without nesting in one task, and on every `Execute()` enforces `DynamicMemoryManager.RaiseIfAllocationFailed()` at
    entry and as the final action after `System.Execute()`, `LogManager.ExecuteCurrentTaskLogger()`, root traversal,
    diagnostics, and task cleanup. Non-OOM root failures and uncaught non-OOM cycle/cleanup exceptions are contained by
    transitioning permanently to `INVALID` and recording a `CRITICAL` snapshot in `Error`; only terminal OOM escapes
    `Execute()` at the task boundary.
  - The fixed tree is validated before initialization hooks (mandatory constructor-bound `Parent`, non-zero and
    unique `Children` slots).
  - Controller cycle-service hooks (`OnCycleStart` / `OnCycleEnd` for `IAutomationControllerPlugin` /
    `HmiAutomationComponentElement`), events, `RequestActionAdmission`, and startup `Initialize` run
    independently of `Enabled`; technology I/O (`ProcessInput` / `ProcessOutput` on I/O leaves and composites)
    and work phases enforce `Enabled = TRUE` themselves. `Enable(includeChildren := FALSE)` propagates upward to
    preserve `child.Enabled => parent.Enabled`.
  - A state transition during the outputs phase stops further traversal of the branch outputs; during the input
    phase with `Enabled = TRUE` traversal continues.
  - `Reset` applies to enabled `STOPPED` components. A direct child call requires
    `Parent.OperationalState = OPERATIONAL_STATE.WORKING`. A branch calls `ResetFromParent` on
    `IChildAutomationComponent` to reset eligible children while the branch is still `STOPPED`.
    Branches traverse enabled `STOPPED` children through `IChildAutomationComponent.CheckResetInterlocks`.
    An initial `IResetInterlock` denial prevents reset hooks from running. A denial on recheck after a hook
    or during child reset blocks entry into `WORKING` without undoing completed hooks or child resets.
    Either denial records `ResetBlockReason` and preserves `OperationalStateReason` and the previous `Error`.
    Only a successful reset clears the previous error. The component catches guard exceptions (including OOM),
    attempts to log them at `ERROR` and denies reset. Fatal OOM is raised at the outer task boundary.
    Only application reinitialization clears the latch.
    `Reset` and `OnRecover` do not consult `ExceptionHandlingPolicy` for
    their own hooks — their failure always records a `CRITICAL` error and moves/keeps the component in `STOPPED`.
    For child errors in `Branch.Reset`/`doWork`, `IChildCriticalErrorHandlingPolicy` applies
    (`Ignore`/`SetErrorAndContinue` continue traversing the remaining children); `Branch.doWork` does not call
    `OnRecover` while an enabled child has an active critical error under `SET_ERROR_AND_CONTINUE`.
  - `OnAfterChildrenInitializing` is called through `AND_THEN` only after all children are ready;
    `InitializationTimeout` immediately replaces `LTIME#0S` in the setter and is extended in a branch to the maximum
    among children; `Stop` and the `advanceStoppedChildren` safety guard move `WORKING → STOPPED` regardless of
    `Enabled`, and `Enable` does not run an automatic `Reset`.
- **`IO.Models` (`TOF_IOModels`) & `Devices.IO` (`TOF_Devices_IO`)**:
  - `IO.Models` — passive mapping structures for EtherCAT terminals (`EL*`/`EP*` + `_EX`), verified against
    Beckhoff ESI; a single owner task, no built-in locks or link checks ([Guides/IOModels.md](../Guides/IOModels.md)).
  - `Devices.IO` — `DigitalInput`/`DigitalOutput`/`AnalogInput`/`AnalogOutput` devices and
    `Direct`/`StaticRange`/`DynamicRange` converters.
- **`Tasks` (`TOF_Tasks`), `Timers` (`TOF_Timers`), `FileSystem` (`TOF_FileSystem`), `Loggers` (`TOF_Loggers`)**:
  - Cooperative `Task` state machine with `PROCESSING` and `STOPPING` phases, single immutable `StopReason`,
    `Succeeded`, and `TOF_Core.IErrorProvider` (`HasError`, `Error`). `TaskQueue` advances the current child and
    propagates errors via `RecordChildError`.
    [Decision](Decisions/Tasks.md#2026-12-09-unifying-taskstopreason-into-stopreason-and-implementing-ierrorprovider-on-itask) ·
    [API migration](../Guides/TaskLifecycleMigration.md)
  - `Timers` provides a shared `ITimer` / `Timer` (`EXTENDS TOF_Tasks.Task`) base for `LTIME` interval
    timers (`Interval`, `ElapsedTime`, `RemainingTime`, `Restart`, `SetIntervalAndRestart`) and five concrete
    roles: `DelayTimer` (`IDelayTimer`), `PausableTimer` (`IPausableTimer EXTENDS IDelayTimer`),
    `WatchdogTimer` (`IWatchdogTimer`), `PeriodicTimer` (`IPeriodicTimer`), and `SignalStabilityTimer`
    (`ISignalStabilityTimer`). See [Guides/Timers.md](../Guides/Timers.md).
  - `FileSystem` executes file and directory tasks asynchronously. `FileContentManager` owns open, draining the
    file queue and close. Before an online change the owner completes these operations
    ([Guides/FileSystemOnlineChange.md](../Guides/FileSystemOnlineChange.md)).
  - `Loggers` implements `SimpleTextFileLogger` (ring buffer without dynamic memory and self-contained Beckhoff
    file/directory state machine), `EventLogger` (wraps `Tc3_EventLogger.FB_TcEventLogger` directly) and
    `QueuedLogger` (a safe bridge to a shared backend with a single owner task).
- **`JSON` (`TOF_JSON`) & `Workflow` (`TOF_Workflow`)**:
  - `JSON`: `AutomaticJsonSerializer` (`ANY`/`VAR_INFO`) and `JsonSerializationReader` / `JsonSerializationWriter`
    (streaming read/write of `ISerializable`). These classes, the `Fixed*`/`Configurable*`
    EventLogger message and alarm classes, and `FixedAlarmGroup<N>`/`ConfigurableAlarmGroup<N>` require one owner task
    per instance, without reentrancy ([Guides/JsonAndEventLoggerOwnership.md](../Guides/JsonAndEventLoggerOwnership.md)).
  - `Workflow` executes scenarios of activities, conditions, and variable scopes of activities and of the Workflow
    (`IVariableScope` — owned elementary scalar/string variables with current and initial values, indexed access,
    and hierarchical or local lookup). Activities are designed to execute inside a `Workflow` and propagate
    failures upward through a single channel (exceptions); durable `TOF_Core.ERROR` snapshots live only at catch
    boundaries (`IWorkflow.FailError` and `ICatchActivity.CaughtError`). The application owner
    assembles a static or dynamic graph in ST, and `WorkflowLoader` restores the graph from configuration through
    `ISerializable`. A set root marks readiness in all three cases.
    [Workflow decisions](Decisions/Workflow.md#external-workflow-construction) ·
    [FailError boundaries](Decisions/Workflow.md#workflow-failerror-catch-boundaries-2027-01-01)
  - `ILoopControl` (`HandleBreakLoop`, `HandleContinueLoop`) carries Break and Continue upward from loop-control
    leaves through active `ExclusiveCompositeActivity` ancestors to the nearest `ILoopActivity` (`While`, `For`).
    `ExclusiveCompositeActivity` forwards upward before marking local completion for `AdvanceChildRunning`,
    `ILoopActivity` consumes the command locally, and `ParallelActivity` rejects it as a transfer boundary.
    [Decision](Decisions/Workflow.md#workflow-iloopcontrol-upward-channel-2027-01-01)
  - `IReadAdsVariableActivity` / `IWriteAdsVariableActivity` / `IReadWriteAdsVariableActivity` transfer a fixed-size
    scalar, `STRING` or `WSTRING` workflow variable (up to 4096 bytes) over ADS by symbol path or index pair. A
    read-write request sends one variable and receives the reply into another. Fixed-size scalars share the same byte
    representation on both ends, while `STRING` and `WSTRING` pairs may differ in buffer capacity. One task remains
    the owner.
    [Decision](Decisions/Workflow.md#workflow-ads-activity-redesign-2026-12-07) ·
    [Array removal](Decisions/Workflow.md#workflow-array-removal-2026-12-08)
  - `IActivity.ExecutionTimeout` limits the active execution of each run; the remaining budget is retained across
    Suspend, and expiry follows the regular failure path.
    [Decision](Decisions/Workflow.md#workflow-execution-timeout-2026-12-05)
  - `Workflows` provides assembly operations from ST and access to the transition table.
    `WorkflowSerialization` reads and writes shared node fields, nested configurations and
    bindings, and interprets the IEC types and operators of the stored scenario.
    [API split decision](Decisions/Workflow.md#workflow-program-api-2026-12-04)
- **`Testing` (`TOF_Testing`), `Tests`, `Samples`, `HowTo`**:
  - `Testing`: one FB per test (`SingleCycleTest`/`MultiCycleTest` with `TEST_CYCLE_RESULT` `BUSY`/`DONE`),
    abstract `TestGroup<N>`/`TestRunner<N>` with fixed `Children` and `GetPath()`, 26 typed assertion contexts +
    generic `AssertionContext`, `AdsReporter` and `JUnitXmlReporter`
    ([Testing README](../Sources/TwinCAT.OpenFramework.Testing/README.md)).
  - `Tests`: regression suites of `TwinCAT.OpenFramework.Testing` and a separate `TestRunnerContractTest` that
    verifies the framework itself.
  - `Samples`: complete application demonstrations (`Intersection`, `Workflow`).
  - `HowTo`: short self-contained learning examples without test frameworks inside the examples themselves
    (`IO/IOModelsExample`, `Testing/*`).

Current detailed decisions: [Core](Decisions/Core.md), [Tasks/FileSystem](Decisions/Tasks.md),
[Exceptions](Decisions/Exceptions.md). Open questions and boundaries: [BACKLOG.md](../BACKLOG.md).
