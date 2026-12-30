# Tasks and FileSystem: current decisions

<a id="tasks-fs-loggers-naming-alignment-2026-12-30"></a>

## 2026-12-30. Naming contract alignment (`Tasks`, `FileSystem`, `Loggers`)

With owner approval (2026-12-30), breaking API renames were applied across `TOF_Tasks`, `TOF_FileSystem`, and
`TOF_Loggers` (preserving existing GUIDs and runtime behavior):

- **`Tasks` (`TOF_Tasks`)**: `TaskStopReason` `BOOL` properties `ExternalCancel` -> `CancelledExternally`,
  `Failure` -> `Failed`, and `InternalAbort` -> `AbortedInternally`.
- **`FileSystem` (`TOF_FileSystem`)**: `ReadString255FromFile.ReadString` -> `ResultString`;
  `ReadBytesFromFile` `ActuallyReadBytes`/`BytesCountToRead` -> `BytesRead`/`ByteCountToRead`;
  `WriteBytesToFile` `ActuallyWrittenBytes`/`BytesCountToWrite` -> `BytesWritten`/`ByteCountToWrite`;
  `LoadFile.LoadedBytesCount` -> `LoadedByteCount`; `FileContentManager.Enqueue(fileHandleTask)` -> `(fileContentTask)`;
  internal `IFileContentManagerBinding.ClearFileBinding` -> `ClearFileContentManager`.
- **`Loggers` (`TOF_Loggers`)**: `SimpleTextFileLogger.RequestReset` -> `Reset`;
  `Parameters.MAX_PENDING_LOG_MESSAGES` -> `SIMPLE_TEXT_FILE_LOGGER_MAX_PENDING_MESSAGES`.

Compatibility (breaking change): external callers and subclasses must update references and rebuild.

<a id="timers-ltime-and-specialized-timers-2026-12-27"></a>

## 2026-12-27. Migrating `TOF_Timers` to `LTIME`, introducing `ITimer` / `Timer` hierarchy, and adding four specialized timers

With owner approval, `TOF_Timers` remains a separate library, was migrated completely from `TIME` /
`Tc2_Standard.TON` to `LTIME` / `Tc2_Standard.LTON` / `TOF_Core.LongTimes.MIN_VALUE` (breaking change, no
parallel `TIME` wrappers), and was refactored onto a shared `ITimer` / `Timer` base hierarchy covering
all five concrete timer roles (without `LongTimer` or `DeadlineTimer`):

- **`ITimer` (`EXTENDS TOF_Tasks.ITask`) & `Timer` (`FUNCTION_BLOCK ABSTRACT EXTENDS TOF_Tasks.Task IMPLEMENTS ITimer`)**:
  common root interface and base FB in `Timer/` exposing `Interval : LTIME` (get/set), `ElapsedTime : LTIME`,
  `RemainingTime : LTIME`, `Restart() : BOOL`, and `SetIntervalAndRestart(interval : LTIME) : BOOL`.
  `Timer` owns `_Timer : Tc2_Standard.LTON`, provides virtual default implementations of `Interval`,
  `ElapsedTime`, `RemainingTime` (`THIS^.Interval - THIS^.ElapsedTime` with underflow protection), and `OnReset`
  (`_Timer(IN := FALSE)`), and implements `PRIVATE prepareRestart`, `FINAL Restart`, and `FINAL
  SetIntervalAndRestart` (`THIS^.Interval := interval;` after `prepareRestart()`). Eliminates duplicated
  restart/reset/remaining-time plumbing across concrete timers while leaving `OnBeforeStart` and `OnRunning` to
  each concrete role.
- **`DelayTimer` (`IDelayTimer EXTENDS ITimer`)**: replaces the former concrete `Timer` as the one-shot delay role
  (`Elapsed`, `Triggered`), extending `Timer`. Anchors positive intervals in `OnBeforeStart`; zero interval
  completes on the first `Execute()`.
- **`PausableTimer` (`IPausableTimer EXTENDS IDelayTimer`)**: extends `DelayTimer` with non-persistent (RAM
  only) `Pause`/`Resume` and overflow-safe `LTIME` accumulation across repeated pauses; `OnStopping` clears
  `_Paused` so cancelling while paused never leaves `Paused = TRUE` in `STOPPED`.
- **`WatchdogTimer` (`IWatchdogTimer EXTENDS ITimer`)**: extends `Timer` (inheriting `_Timer`,
  `Restart`, `SetIntervalAndRestart`, and `SUPER^.OnReset()`). Rejects `Interval <= LTIME#0S` via
  `ThrowArgumentValueNotSupported` in `OnBeforeStart` (so `Start`, `Restart`, and `SetIntervalAndRestart` with
  `<= LTIME#0S` return `FALSE`); latches `_ActiveInterval` on `Start` and accepted `Feed` so changing `Interval`
  to `LTIME#0S` while running cannot trigger a false immediate timeout; `Feed` refuses `Interval <= LTIME#0S`
  without altering the active countdown; expiration in `OnRunning` returns `TASK_PROCESSING_STATE.ERROR` with
  `stopReasonMessage` (no throw/catch inside `Task`).
- **`PeriodicTimer` (`IPeriodicTimer EXTENDS ITimer`)**: extends `Timer` (inheriting `_Timer`,
  `ElapsedTime`, `RemainingTime`, `Restart`, `SetIntervalAndRestart`, and calling `SUPER^.OnReset()`). Implements
  **fixed-delay only** (no `MissedTicks`, no fixed-rate), consistent with `LinearRamp`, `MoveFromToActivity`, and
  `IntersectionController`. Stays `RUNNING` until `Cancel()`; `Triggered` is cleared on the next `Execute()`, in
  `OnStopping()`, `OnReset()`, `OnBeforeStart()`, and `Restart()`. `LTIME#0S` resets `LTON` and ticks once per
  `Execute()`, so switching from `LTIME#0S` to a positive `Interval` while running starts the new period cleanly
  from zero.
- **`SignalStabilityTimer` (`ISignalStabilityTimer EXTENDS ITimer`)**: extends `Timer` (inheriting
  `_Timer`, `Interval`, `ElapsedTime`, `RemainingTime`, `Restart`, `SetIntervalAndRestart`, and `OnReset`).
  Exposes `Signal`, `TargetState` (default `TRUE`), `Stable`, and `Triggered`. `OnBeforeStart` resets `LTON`
  without arming it; inherited `OnReset` resets `LTON` while preserving `Interval`, `TargetState`, and `Signal`.

See [Guides/Timers.md](../../Guides/Timers.md).

<a id="task-check-start-permission-2026-12-26"></a>

## 2026-12-26. Replacing `ITaskRunAdmission` with `ITask.CheckStartPermission`

With owner approval, `TOF_Tasks.ITaskRunAdmission` (`CanStartRun`) was deleted and replaced by
`ITask.CheckStartPermission(VAR_OUTPUT refuseReason : TOF_Core.ERROR_MESSAGE) : BOOL` directly on `ITask` and as a
non-`FINAL` method on `Task` returning `TRUE` by default. No `CanStart`, `CanCancel`, or `CanReset` properties were
added.

- `CheckStartPermission` is a read-only, non-throwing check independent of `State.Ready`; `Reset` does not reopen
  permission.
- `Task.Start()` enforces it in `READY` before `OnBeforeStart()`, and `Task.Reset()` enforces it in `STOPPED` before
  `OnReset()` and clearing run state (leaving `READY` `Reset()` as a no-op returning `TRUE`). Refusal preserves
  `StopReason`, `HasError`, and `Error`.
- A private safe-call helper converts an empty denial reason or a callback exception to refusal using
  `"Task start permission denied"` (or the exception message when available) without clearing terminal OOM.

Compatibility (breaking change): direct `ITask` implementations must add `CheckStartPermission`; consumers referencing
`ITaskRunAdmission` must migrate to `ITask.CheckStartPermission` / overriding `Task.CheckStartPermission`.

<a id="task-stop-reason-and-error-provider-2026-12-09"></a>

## 2026-12-09. Unifying TaskStopReason into StopReason and implementing IErrorProvider on ITask

With owner approval (without backward compatibility), the two-view stop reason model (`OriginalStopReason` and
`FinalStopReason`) was replaced by a single immutable `StopReason`, `ITask` was extended with
`TOF_Core.IErrorProvider` and `Succeeded`, and uncaught exceptions in `OnStopping` no longer retry automatically:

- **`ITask` (`TOF_Tasks`)**: extends `TOF_Core.IExecutable`, `TOF_Core.INamed`, `TOF_Core.IErrorProvider`. Replaced
  `OriginalStopReason` and `FinalStopReason` with a single `StopReason : REFERENCE TO TaskStopReason` and added
  `Succeeded : BOOL` (`State.Stopped AND_THEN StopReason.WorkDone AND_THEN NOT HasError`).
- **Orthogonal lifecycle axes**:
  - `State` / `RunningSubstate`: current lifecycle phase (`READY`, `RUNNING` with `PROCESSING`/`STOPPING`, `STOPPED`).
  - `StopReason` (`TASK_STOP_REASON` + `Message`): frozen once on entry to `STOPPING` (`WORK_DONE`, `INTERNAL_ABORT`,
    `EXTERNAL_CANCEL`, `FAILURE`) and preserved unchanged until `Reset`; `Message` always reads from the task's
    own `_StopReasonMessage` field (copying `TopMessage` on entry for `FAILURE`, or `"Work done"` / default phase text
    when empty).
  - `HasError` / `Error` (`TOF_Core.ERROR`, severity `ERROR`): records whether processing or stopping failed.
    `HasError` reports error status, not lifecycle completion. Cleared on successful `Start` and `Reset`; refused
    `Start`, `Cancel`, and `Reset` calls leave `Error` and `StopReason` untouched.
- **Double-failure preservation and child error propagation**:
  - If `OnRunning` failed (`_Error` already populated) and `OnStopping` also fails (returns `ERROR` or throws),
    `RootSource`/`RootMessage` retain the primary processing failure while `TopSource`/`TopMessage` and timestamps
    record the stopping failure. If stopping fails after `WORK_DONE`, `INTERNAL_ABORT`, or `EXTERNAL_CANCEL`,
    `StopReason` remains unchanged and `Error` records the stopping failure (`Root* = Top*`).
  - Added `Task.RecordChildError` (`PROTECTED FINAL`) so composite tasks (`TaskQueue`, `FileContentManager`) propagate a
    child's `ERROR` while preserving the child's `Root*` and setting the composite's `TopSource`.
- **No automatic retry on `OnStopping` exceptions**: an exception escaping `OnStopping` is captured into `_Error`
  (with fallback text on formatting/OOM failure, preserving any fatal allocation latch) and transitions the task
  immediately to `STOPPED`. Explicit multi-step stopping and retry belong to `TASK_STOPPING_RESULT.BUSY`.
- **Owner-confirmed clarifications (2026-12-09)**:
  - `Succeeded` is kept so that consumers (`TaskQueue`, `Timer`, FileSystem) do not repeat the expression. It is
    always `FALSE` before `STOPPED`; unlike `HasError`, it implies completion. `WORK_DONE` plus an `OnStopping`
    failure yields `Succeeded = FALSE`.
  - Every `Task` failure uses severity `ERROR` (caught exceptions, `ERROR` results, invalid child `Error`, OOM
    fallback text). `CRITICAL` is reserved for unrecoverable cases (terminal OOM, allocation latch). Severity
    gradation is an optional improvement tracked in `BACKLOG.md`.
  - `RecordChildError` writes a fallback `ERROR` for an invalid child reference (never throws), ignores an empty
    child error (no repeated `Root*` copy), and forces severity `ERROR`. The caller passes `__POUNAME()` as
    `sourcePOUName`; `Top*` is the composite's, `Root*` the child's.
  - The `OnStopping` exception no longer repeats (`REPEATED_EXECUTE_FAILURE` becomes `STOPPING_EXECUTE_FAILURE`):
    the `OnStopping` call count is 1 and `StopReason` is unchanged.
- **Rejected alternatives**:
  - Keeping the automatic retry of `OnStopping` exceptions (`REPEATED_EXECUTE_FAILURE`): rejected in favor of
    immediate `STOPPED` (invariant 6). Owner re-confirmed on 2026-12-09 after considering a bounded, configurable
    retry limit (for example `StoppingRetryLimit`, default 0): not adopted; an `OnStopping` exception always ends
    in `STOPPED` without repetition.
  - Building `Task` diagnostic texts with `Concat255`: replaced by `formatNamedMessage` (`AppendFit` into a full-width
    `ERROR_MESSAGE`, 500 code units) so a long task name does not lose the message suffix.
  - Storing `EXTERNAL_CANCEL` or `INTERNAL_ABORT` text in `Error.RootMessage` with a mutable `StopReason`: rejected
    because cancellation/abort are not errors and mixing them into `Root*` obscures programmatic checks and logs.
  - Keeping conditional `REF=` in `TaskStopReason.Message` to point directly at `_Error.TopMessage`: rejected to keep
    `TaskStopReason` and `FB_reinit` simple with one backing field.
  - Adding a base retry counter for `OnStopping` exceptions: rejected because `TASK_STOPPING_RESULT.BUSY` already
    models explicit multi-scan cleanup and deterministic exceptions cannot be cured by blind cycle retries.

<a id="task-diagnostic-logger-removal-2026-12-08"></a>

## 2026-12-08. Removing Task.DiagnosticLogger, Task automatic logging, and SimpleTextFileLogger FileSystem coupling

With owner approval, the diagnostic-logger bypass and automatic task logging were removed across `Tasks`, `FileSystem`,
`Loggers`, and `Samples`:

- **`Task` (`TOF_Tasks`)**: removed `DiagnosticLogger`, `_DiagnosticLogger`, `TryLogDiagnosticMessage`,
  `TryLogDiagnosticException`, `_StoppingExceptionReportAttempted`, and all automatic logging from
  `transitionToState` and `handleRunning`. Tasks report outcomes strictly through `State`, `OriginalStopReason`,
  `FinalStopReason`, and refusal/reason strings; callers decide what to log through `TOF_Core.LogManager`.
- **`FileSystem` (`TOF_FileSystem`)**: removed `DiagnosticLogger` and `INFORMATION` trace messages from
  `FileHandleResourceManager` and `FileContentManager`. Real runtime `ERROR` diagnostics (late open errors in
  `FinishPendingOpen`, close errors in `AdvanceClose`, and directory enumeration abort errors in `CheckDirectoryExists`,
  `CreateDirectoryIfNotExists`, and `RemoveEmptyDirectoryIfExists`) route directly via `TOF_Core.LogManager.TryLogMessage`.
- **`SimpleTextFileLogger` (`TOF_Loggers`)**: removed `TOF_FileSystem` dependency, `_InternalDiagnosticLogger`, and
  embedded `Task` helpers (`CreateDirectoryIfNotExists`, `FileContentManager`, `WriteBytesToFile`), replacing them with
  a private flat non-blocking Beckhoff state machine (`FB_EnumFindFileEntry`, `FB_CreateDir`, `FB_FileOpen`,
  `FB_FileWrite`, `FB_FileClose` + `TEXT_FILE_LOGGER_DIRECTORY_STEP`) protected by `LogManager` re-entry handling.
- **`Samples`**: removed the obsolete `Timer` topic suppression workaround from `LogFilter`.

<a id="task-mapping-visibility-2026-12-08"></a>

## 2026-12-08. Narrowing Task state/stop-reason mapping helpers to PRIVATE

With owner approval, the two `PROTECTED` conversion helpers on `Task` were removed from its protected API:

- `Task.GetStopReasonByProcessingState` was narrowed to `METHOD PRIVATE getStopReasonByProcessingState` (called
  only by `Task.handleRunning`).
- `Task.GetProcessingStateByStopReason` was removed from `Task` (which did not call it) and moved to `TaskQueue`
  as `METHOD PRIVATE getProcessingStateByStopReason` (called only by `TaskQueue.OnRunning`).
- Decisions on `Task.TryLogDiagnosticMessage` (currently called by three `FileSystem` directory tasks) and
  `Task.TryLogDiagnosticException` (currently unused) were deferred unchanged.

<a id="task-onrunning-return-value-2026-12-08"></a>

## 2026-12-08. Returning TASK_PROCESSING_STATE directly from Task.OnRunning

To remove the remaining signature asymmetry between `Task.OnRunning` and `Task.OnStopping`, the owner approved
converting `OnRunning` from `VAR_OUTPUT processingState : TASK_PROCESSING_STATE` to a method return value
(`METHOD PROTECTED ABSTRACT OnRunning : TASK_PROCESSING_STATE`), matching `OnStopping : TASK_STOPPING_RESULT`
and the `Workflow.Activity` hooks.

- Both lifecycle step hooks now share the same parameter list (`VAR_IN_OUT stopReasonMessage`) and return their
  typed step outcome directly, with `BUSY` (`0`) remaining the implicit default on early `RETURN`.
- Updated `Task`, `TaskQueue`, `Timer`, all 16 `FileSystem` task classes (including `FileContentManager`'s
  `SUPER^.OnRunning` call), `CopyValueTask`, and 6 test tasks.

<a id="task-hook-simplification-2026-12-08"></a>

## 2026-12-08. Simplifying Task hooks to four lifecycle callbacks

After an independent review of `Task`, the owner approved reducing the six `Task` hooks to four symmetric
callbacks: `OnBeforeStart` (for `Start`), `OnRunning` (for `PROCESSING`), `OnStopping` (for `STOPPING`), and
`OnReset` (for `Reset`). `OnAfterStop` (zero production overrides; self-reset during `Execute` complicated
callers) and `OnCancelRequest` (duplicated `TaskQueue.OnStopping` forwarding) were removed.

- Callers observe termination through `State.Stopped` and `FinalStopReason` after `Execute`; `Task` descendants
  no longer self-reset during `Execute`.
- `Cancel` records `EXTERNAL_CANCEL` and enters `STOPPING` synchronously; callers that need the first
  stopping step in the same PLC scan without losing a tick call `Execute` after `Cancel`.
- `TaskQueue` forwards `Cancel` to its active child in `OnStopping`.
- Internal `Task` cleanup removed the per-instance `_TemporaryErrorMessage` field, unified state transition and
  exception-message fallback helpers, fixed empty `OnRunning = ERROR` diagnostic fallback text before
  `enterStopping`, fixed the `GetStopReasonByProcessingState` parameter typo, and added `{attribute 'hide'}` on
  internal backing fields.
- Preserved `OnRunning`'s existing `VAR_OUTPUT` signature to avoid churning all descendants; `Timer` keeps
  `OnBeforeStart` to anchor positive intervals at `Start`.

<a id="task-queue-fixed-capacity-2026-12-03"></a>

## 2026-12-03. Fixed TaskQueue capacity

After the review, the owner instructed to implement the worthwhile changes. Capacity is set by a descendant through
`EXTENDS TaskQueue<N>`. A positive `N` reserves slots inside the instance and includes the current task.
`N = 0` selects dynamic storage and preserves the behavior of `StandardTaskQueue` and `FileContentManager`.
The `Dynamic` property reflects the storage mode, as in the collections. A full static queue uses
the existing `List` failure through `StaticCollectionFullException`.

The protected `EnqueueTask` keeps descendant control over admission, in particular binding of a file
resource. `ClearWaitingTasks` keeps the current entry during `STOPPING`; the implementation of the method was verified
and preserved. Static slots reuse `List` without a separate storage mechanism.

<a id="task-lifecycle-direction"></a>

## 2026-11-30. Direction of the next Task API review

The owner approved simplifying the general contract to cyclic work and a controlled stop. Acquiring and releasing
the handle move to FileContentManager. The primary cause is recorded on entry to STOPPING; a late Cancel returns
FALSE. The goal is that the author of an ordinary task can implement it by understanding only the work and its
completion. For current consumers of resource sub-states this is a breaking change. The option of a separate
universal ResourceTask is deferred until an independent consumer with the same failure and ownership rules appears.

The owner also approved a typed OnStopping result with three states: stop in progress, completed, or completed with an
error. The last result publishes FAILURE with its own diagnostics and retains the primary cause and its message. This
contract allows a one-shot close attempt with an unknown physical outcome to be completed.
[Consumer guide](../../Guides/TaskLifecycleMigration.md)

## 2026-12-03. Numeric encoding of Task sub-states

The owner approved `PROCESSING = 0` and `STOPPING = 1` in chat, so that the two work phases have consecutive values
starting from zero. The previous option kept `1` and `3` for ADS compatibility. The new encoding requires updating the
numeric mappings of ADS clients together with the libraries.
[Consumer guide](../../Guides/TaskLifecycleMigration.md#update-ads-and-online-change-clients)

## 2026-11-30. Propagating a child error during stop

The owner approved in chat retaining the primary cause and message of the parent task. If `TaskQueue`
sees the final `FAILURE` of a child for the first time during `OnStopping`, it copies the child text and returns
`ERROR` after draining. An error already propagated by `OnRunning` remains the primary cause of the queue.
The next child remains `READY`.

`FileContentManager` retains the drain result until the submitted open completes and, if a handle exists, the
one-shot submitted close completes. A native `close.bError` is logged with `nErrId` under the best-effort
contract and does not replace a child failure. Native close reports failures through outputs rather than
exceptions (owner-confirmed for Build 4026, 2026-12-29); the physical result on an error is unknown.

## Plan step 3 — completion, restart and I/O

`Task.Cancel`/`Reset`/`handleRunning`, `TaskQueue.OnRunning`/`OnStopping`/`OnReset`, the `Timer.prepareRestart`
stages, `FileContentManager.OnStopping`, opening and closing in `FileHandleResourceManager`,
`WriteBytesToFile` and `QueuedLogger.Execute` were checked. The existing `TaskStoppingTestGroup`,
`TaskQueueCleanupTestGroup`, `TimerTimingTestGroup`, `FileContentManagerOperationsTest` and `LoggerContractTestGroup`
cover these paths.

- `Task` is intended for a cyclic operation with state and controlled completion. `Timer` fits when
  the delay has the same lifecycle; for a local delay without such a contract, native TON is enough.
- A timer restart advances completion once and returns a failure if it is in progress. It can be repeated
  after further `Execute` calls. The queue waits for the current child to finish, and its `Reset` does not reset
  child instances.
- FileSystem fits sequential control of asynchronous I/O and the file lifetime. The DocGen of
  `FileContentManager.OnStopping` was clarified: first the child is drained, then the outstanding open, and after that
  close starts. Native close errors are logged under the best-effort contract. A short write is a failure.
  Physical closing requires independent observation.
- `QueuedLogger` fits when several tasks send diagnostics to one backend. Enqueueing
  means only that the message was accepted. Processing happens once in the owner task; the backend is called outside
  the lock. No new guarantees are established for cross-task access to other loggers or for online change.

Runtime draining, physical closing and multi-task operation remain separate target checks.

Updated **2026-11-19**. This is a summary of the agreed contracts of the `Tasks`, `Timers`, `FileSystem` subsystems
and their integration with `Loggers`.

## Task diagnostics (no built-in logger)

- `Task` has no `DiagnosticLogger` property and performs no automatic logging during state transitions or errors.
- Callers inspect `State`, `StopReason` (`StopReason.Message`), `HasError`, `Error`, `Succeeded`, and method refusal
  diagnostics, and log explicitly via `TOF_Core.LogManager`. Re-entry loops in logging backends are prevented by
  `LogManager` itself ([Core decisions](Core.md#logmanager-reentrancy-protection-2026-12-08)).

## Task and Timer — shared completion

- **Metadata (`Name` / `ClassName`)**: `_ClassName` is stored in `VAR_STAT` (`__POUNAME()`), ready for `FB_init`.
  `Task.FB_init` immediately copies the non-empty `name : WSTRING` or `Object.GetDefaultName()`; `Start`/`Reset` do
  not change the name.
- **The `STOPPING` phase** begins after the final result of `OnRunning`, a work exception or an accepted `Cancel`.
  - After a normal final result, the first `OnStopping` happens in the same `Execute`.
    After a work exception or an accepted `Cancel`, it happens in the next `Execute`.
  - `Cancel` is accepted only in `PROCESSING`. The initiating cause and text (`StopReason`) are recorded before the
    callback and kept unchanged until `Start` or `Reset`.
  - `OnStopping` returns `BUSY`, `DONE` or `ERROR`. Returning `ERROR` records the failure in `Error` without changing
    `StopReason` (retaining any prior processing failure in `Error.Root*` and recording the stopping failure in
    `Error.Top*`). An uncaught exception escaping `OnStopping` is recorded in `Error` and transitions immediately to
    `STOPPED` without automatic retry.
- **Obtaining the exception message**: protected; on failure the fallback `"Task '<Name>' processing failed"`,
  `"Task '<Name>' stopping failed"`, or the fixed `Start`/`Reset` refusal text is used, preserving any fatal
  allocation latch.
- **`Timer` (`TOF_Timers.Timer`)**:
  - A positive `Interval` starts LTON in `Start` (`Triggered` in the same `Execute` that detected `LTON.Q`). A
    refused `Start` that already performed the base preparation leaves no stale anchor: the next accepted
    `Start` clears retained LTON timing and re-anchors the interval at zero.
  - A zero `Interval` is evaluated in the first `Execute` after `Start` and immediately yields
    `Elapsed`/`Triggered`.
  - `ITimer` exposes `Restart` for repeating the configured interval and `SetIntervalAndRestart` for applying a
    new one; both return FALSE without scheduling a deferred restart.
  - `Triggered` is not consumed by reading; it is reset by the next `Execute`, `Reset` or `Restart`.

## TaskQueue

- `OnRunning` only selects and advances the active child task and evaluates its completion via `Succeeded` /
  `HasError` / `StopReason` (propagating child failures through `RecordChildError`); exceptions are passed to the base
  `Task`.
- `OnStopping` requests `Cancel` of the active child and advances it by one `Execute` per call. After draining, it
  propagates any child failure not yet recorded via `RecordChildError` and returns `ERROR` without changing
  `StopReason`. The next child remains `READY`.
- `Reset` from `STOPPED` removes the list entries and the current reference without resetting or deleting children
  (`READY` - no-op, `RUNNING` - rejected). Entry capacity is retained for reuse.
- `Enqueue` requires `READY` and uniqueness; children have borrowed lifetime. `ClearWaitingTasks` in `RUNNING`
  (including `STOPPING`) keeps only the actual current task, if present.
- `OnTaskRemoved(task : ITask)` is a protected, non-throwing hook invoked once per normal removal, including successful
  completion and clearing. The base does nothing; overrides must not mutate the queue, execute/reset the child or
  reenter queue operations. Clear removes entries from the tail. Destruction releases owned list storage without
  invoking hooks on borrowed child addresses.

## FileSystem and Online Change

- `FileContentManager` owns the handle and lends it to children until their I/O completes.
  A native `close.bError` is logged under the best-effort contract; physical closure on an error requires
  independent confirmation. The general `Task.OnStopping` exception contract remains unchanged.
- All 7 file operations and directory tasks (`LoadFile`, `DeleteFile`, `RenameFile`, `CreateDirectory`,
  `RemoveEmptyDirectory`, `CheckDirectoryExists`, `CreateDirectoryIfNotExists`, `RemoveEmptyDirectoryIfExists`) drain
  the pending native FB in `OnStopping` until `NOT bBusy` (with a one-shot abort edge for enumeration where needed)
  without starting new I/O.
- On 2026-12-29 the owner approved manager-only binding: a file-content child is bound to the manager exactly
  while in its queue. The internal `IFileContentManagerBinding` role supplies `SetFileContentManager` and
  `ClearFileBinding`, neither allocating, throwing nor changing task state. The concrete
  `FileContentManager.OnTaskRemoved` override unbinds a child immediately after removal. Successful completion
  removes the child; failure or cancellation can leave entries bound until a later `ClearWaitingTasks` or
  manager `Reset`. Child Reset does not manage binding, and READY manager Reset is a no-op.
- On 2026-12-29 the owner confirmed that Build 4026 does not allow the concrete `FileContentTask.SetFileContentManager`
  implementation to be `METHOD INTERNAL` even with an INTERNAL interface method. The separate hidden
  `INTERFACE INTERNAL` role therefore retains unqualified interface methods and hidden public `METHOD FINAL`
  implementations on `FileContentTask`. Hiding them is not language-level access control; consumers must not call them.
- `FileContentManager.Enqueue` validates the child (`ArgumentNotSpecifiedException`, `InvalidStateException` if not
  `READY` or already bound to this or another manager, `ArgumentTypeNotSupportedException` if the internal binding role
  is absent) before inserting into the queue and binds the child only after insertion succeeds. Descendants must not
  bypass this admission through `EnqueueTask`.
- **Breaking change**: `ClearFileBinding` is no longer on `IFileContentTask`. Use normal removal rather than manual
  unbinding. After removal, `BoundToFile` is FALSE, `FilePath` and `AmsNetId` are empty and `FileHandle` is zero.
  The child retains its existing state and results; prepare it before re-enqueueing.
- Before destroying either the manager or its children, finish I/O and clear the queue while both are alive.
  `FileContentManager.FB_exit` is only a best-effort close fallback. `List.FB_exit` frees list-owned storage
  without invoking task removal hooks. Copy-code exit does not clear the queue or its bindings.
- Configuration property setters on `FileContentManager` and all `FileSystem` tasks require `State.Ready` (raising
  `InvalidStateException` otherwise); `FileContentManager.Reset` clears the queue while preserving all configured
  inputs (`FilePath`, `ModeFlags`, `PathType`, `AmsNetId`, `Timeout`), matching all standalone tasks.
- `IFileSystemTask.AmsNetId` is read-only at the interface level: standalone file/directory tasks expose a writable
  `AmsNetId` property on their concrete FBs, while `FileContentTask` reads `AmsNetId` from its bound `FileContentManager`.
- `WriteBytes` checks `cbWrite = cbWriteLen`; a short write without `bError` produces `ERROR`/`FAILURE` diagnostics
  without automatic completion of the write.
- **Preparation for online change**: active file tasks, `FileContentManager`, `SimpleTextFileLogger` and `QueuedLogger`
  must be fully drained and stopped to `STOPPED` before the online change is performed. Clear all manager queues,
  including those in `READY`, then prepare and enqueue children again after online change; relocation of nonempty
  queues is not guaranteed
  ([Guides/FileSystemOnlineChange.md](../../Guides/FileSystemOnlineChange.md)).

## 2026-11-29. SimpleTextFileLogger package buffer choice

The owner approved first measuring the available static memory budget on the target. For a typical
configuration the limit of a full package is 50 102 bytes per instance. If the budget allows,
the recommended full static package preserves the number of write operations. A smaller package requires
a throughput estimate and a new decision on the size. The manager's child task queue
has its own dynamic storage.
