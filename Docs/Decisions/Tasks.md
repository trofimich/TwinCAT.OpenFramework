# Tasks and FileSystem: current decisions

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
The build and run on Build 4026 have status **UNKNOWN**. [Checks](../../Audit/VALIDATION.md#task-queue-fixed-capacity-2026-12-03)

<a id="task-lifecycle-direction"></a>

## 2026-11-30. Direction of the next Task API review

The owner approved simplifying the general contract to cyclic work and a controlled stop. Acquiring and releasing
the handle move to FileContentManager. The primary cause is recorded on entry to STOPPING; a late Cancel returns
FALSE. The goal is that the author of an ordinary task can implement it by understanding only the work and its
completion. For current consumers of resource sub-states this is a breaking change. The option of a separate
universal ResourceTask is deferred until an independent consumer with the same failure and ownership rules appears.

The owner also approved a typed OnStopping result with three states: stop in progress, completed, or completed with an
error. The last result publishes FAILURE with its own diagnostics and retains the primary cause and its message. This
contract allows a one-shot close attempt with an unknown physical outcome to be completed. Migration details are in
the [plan](../../Audit/PLAN.md#task-lifecycle-simplification). The migration is implemented in the source code. The
build and execution on Build 4026 have status **UNKNOWN**. [Consumer guide](../../Guides/TaskLifecycleMigration.md)

## 2026-12-03. Numeric encoding of Task sub-states

The owner approved `PROCESSING = 0` and `STOPPING = 1` in chat, so that the two work phases have consecutive values
starting from zero. The previous option kept `1` and `3` for ADS compatibility. The new encoding requires updating the
numeric mappings of ADS clients together with the libraries. Implemented in the source code. The build, tests and ADS
displays on the target have status **UNKNOWN**.
[Consumer guide](../../Guides/TaskLifecycleMigration.md#update-ads-and-online-change-clients)

## 2026-11-30. Propagating a child error during stop

The owner approved in chat retaining the primary cause and message of the parent task. If `TaskQueue`
sees the final `FAILURE` of a child for the first time during `OnStopping`, it copies the child text and returns
`ERROR` after draining. An error already propagated by `OnRunning` remains the primary cause of the queue.
The next child remains `READY`.

`FileContentManager` retains the drain result until the submitted open completes and, if a handle exists, the
one-shot submitted close completes. After a terminal exception of close, the physical result is unknown.
If a child also failed, the summary text identifies both failures even when details are truncated.
A regular `close.bError` is logged with `nErrId` under the current best-effort contract.
Implemented in the source code. The build, tests and independent I/O observation — **UNKNOWN**.
[Checks](../../Audit/VALIDATION.md#task-lifecycle-audit-fixes-2026-11-30)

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
  close starts. A regular close error is logged, and an exception finishes the attempt with a separate error.
  A short write is a failure. Physical closing requires independent observation.
- `QueuedLogger` fits when several tasks send diagnostics to one backend. Enqueueing
  means only that the message was accepted. Processing happens once in the owner task; the backend is called outside
  the lock. No new guarantees are established for cross-task access to other loggers or for online change.

Runtime draining, physical closing and multi-task operation are tracked in [validation.md](../../Audit/VALIDATION.md).

Updated **2026-11-19**. This is a summary of the agreed contracts of the `Tasks`, `Timers`, `FileSystem` subsystems
and their integration with `Loggers`. [Tasks and Timers checks](../../Audit/VALIDATION.md#task-lifecycle-simplification) · [FileSystem audit](../../Audit/Reports/filesystem-audit-2026-11-04.md) · [Loggers audit](../../Audit/Reports/loggers-audit-2026-11-04.md)

## DiagnosticLogger (independent task diagnostics)

- A concrete `Task` provides an optional borrowed `DiagnosticLogger : ILogger`.
- `0` keeps the standard route `LogManager.CurrentTaskLogger`; a non-zero instance is called directly (bypassing the
  `LogManager` filter and counters) and must not return into the active logging chain.
- Configuration is done before `Start`; one owner task; the task does not own the logger and does not call it
  cyclically. Diagnostic exceptions are isolated, and the fatal OOM latch is preserved.
- `FileContentManager` binds this destination to its resource manager in `OnBeforeStart`; `SimpleTextFileLogger`
  assigns its own independent `AdsLogger` to internal file tasks, to avoid feedback through
  `LogManager`/`QueuedLogger`.

## Task and Timer — shared completion

- **Metadata (`Name` / `ClassName`)**: `_ClassName` is stored in `VAR_STAT` (`__POUNAME()`), ready for `FB_init`.
  `Task.FB_init` immediately copies the non-empty `name : WSTRING` or `Object.GetDefaultName()`; `Start`/`Reset` do
  not change the name.
- **The `STOPPING` phase** begins after the final result of `OnRunning`, a work exception or an accepted `Cancel`.
  - After a normal final result, the first `OnStopping` happens in the same `Execute`.
    After a work exception or an accepted `Cancel`, it happens in the next `Execute`.
  - `Cancel` is accepted only in `PROCESSING`. The primary cause and text are recorded before the callback and kept
    until `Reset`.
  - `OnStopping` returns `BUSY`, `DONE` or `ERROR`. `ERROR` publishes the final `FAILURE` with a separate text.
    An exception escaping the hook leaves `RUNNING / STOPPING`, allows the next `OnStopping` call
    and gives one exception-logging attempt per run.
- **Obtaining the exception message**: protected; on failure the fallback `"Task '<Name>' processing failed"` or the
  fixed phase text is used.
- **`Timer` (`TOF_Timers.Timer`)**:
  - A positive `Interval` starts TON in `Start` (`Triggered` in the same `Execute` that detected `TON.Q`).
  - A zero `Interval` is evaluated in the first `Execute` after `Start` and immediately yields
    `Elapsed`/`Triggered`.
  - `Triggered` is not consumed by reading; it is reset by the next `Execute`, `Reset` or `Restart`.

## TaskQueue

- `OnRunning` only selects and advances the active child task and evaluates its `FinalStopReason`; exceptions are
  passed to the base `Task`.
- `OnStopping` requests `Cancel` of the active child and advances it by one `Execute` per call. After draining,
  it returns the child's final failure that has not yet been propagated. The next child remains `READY`.
- `Reset` from `STOPPED` clears the list and the reference to the current task without `Reset` or removal of children
  (`READY` — no-op, `RUNNING` — rejected).
- `Enqueue` requires `READY` and uniqueness; children have borrowed lifetime. `ClearWaitingTasks` in `RUNNING` keeps
  only the actual current task.

## FileSystem and Online Change

- `FileContentManager` owns the handle and lends it to children until their I/O completes.
  A regular `close.bError` is logged under the best-effort contract. An exception during close ends the
  attempt with the final `FAILURE`, and the physical result requires independent confirmation.
- All 7 file operations and directory tasks (`LoadFile`, `DeleteFile`, `RenameFile`, `CreateDirectory`,
  `RemoveEmptyDirectory`, `CheckDirectoryExists`, `CreateDirectoryIfNotExists`, `RemoveEmptyDirectoryIfExists`) drain
  the pending native FB in `OnStopping` until `NOT bBusy` (with a one-shot abort edge for enumeration where needed)
  without starting new I/O.
- `SetFileHandleResource` allows setting/clearing the binding only in `READY`; for a detached `STOPPED` child the
  caller must perform `Reset`.
- `WriteBytes` checks `cbWrite = cbWriteLen`; a short write without `bError` produces `ERROR`/`FAILURE` diagnostics
  without automatic completion of the write.
- **Preparation for online change**: active file tasks, `FileContentManager`, `SimpleTextFileLogger` and `QueuedLogger`
  must be fully drained and stopped to `STOPPED` before the online change is performed
  ([Guides/FileSystemOnlineChange.md](../../Guides/FileSystemOnlineChange.md)).

## 2026-11-29. SimpleTextFileLogger package buffer choice

The owner approved first measuring the available static memory budget on the target. For a typical
configuration the limit of a full package is 50 102 bytes per instance. If the budget allows,
the recommended full static package preserves the number of write operations. A smaller package requires
a throughput estimate and a new decision on the size. The manager's child task queue
has its own dynamic storage. [Scenarios and calculation](../../Audit/VALIDATION.md#audit-file-format-1-6-2026-11-29).
