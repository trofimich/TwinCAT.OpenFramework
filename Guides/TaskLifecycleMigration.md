# Migrating Task descendants and clients

## Write a task

For a task that finishes its work before returning a result, override `OnRunning`.

```iecst
METHOD PROTECTED OnRunning : TOF_Tasks.TASK_PROCESSING_STATE
VAR_IN_OUT
	stopReasonMessage : TOF_Core.ERROR_MESSAGE;
END_VAR
```

Return `BUSY` for another work scan, `DONE` for success, `ABORTED` for an internal halt, or `ERROR` with a
diagnostic. The default stopping step finishes the run in the same `Execute` as a terminal return. A work
exception begins stopping on the next `Execute`. See
[CopyValueTask](../Sources/TwinCAT.OpenFramework.HowTo/Tasks/CopyValueTask.TcPOU) and its
[cyclic caller](../Sources/TwinCAT.OpenFramework.HowTo/Tasks/SimpleTaskExample.TcPOU).

If an issued action needs service after work ends, override `OnStopping`. To advance the first stopping step in
the same PLC scan as `Cancel`, call `Execute` after `Cancel`.

```iecst
METHOD PROTECTED OnStopping : TOF_Tasks.TASK_STOPPING_RESULT
VAR_IN_OUT
	stopReasonMessage : TOF_Core.ERROR_MESSAGE;
END_VAR
```

Advance one bounded step per call. Return `BUSY` while an action is pending and `DONE` when stopping finishes
cleanly. If stopping ends in failure, write its diagnostic to `stopReasonMessage` and return `ERROR`. That return
keeps `StopReason` frozen at its entry value, records the stopping diagnostic in `Error` (`TopMessage` / `TopSource`,
preserving any prior `OnRunning` fault in `Root*`), and transitions to `STOPPED`. An exception escaping `OnStopping`
is also recorded into `Error` and transitions the task immediately to `STOPPED` without automatic retry; use
`TASK_STOPPING_RESULT.BUSY` when cleanup must span multiple cycles, and catch exceptions locally when repeating an
interrupted step. Descendants can call `RecordChildError` to preserve child error chains.

`TaskQueue` propagates a failed child's `Error` through `RecordChildError` while waiting children stay `READY`.
`FileContentManager` retains child and close diagnostics while draining any submitted open and closing any handle. It
submits close once and polls it across cycles. Native `close.bError` is logged with its error ID. An exception ends the
close attempt immediately with an unknown physical outcome. See
[FileContentManager](../Sources/TwinCAT.OpenFramework.FileSystem/Tasks/File/FileContent/FileContentManager.TcPOU)
and [TextFileExample](../Sources/TwinCAT.OpenFramework.HowTo/FileSystem/TextFileExample.TcPOU).

## Update existing ST code and libraries

| Previous API | Migration |
| --- | --- |
| `OnRunning(processingState => state, ...)` | Use the typed hook above returning `TOF_Tasks.TASK_PROCESSING_STATE`. Assign `OnRunning := ...` instead of `processingState`, and update `SUPER^.OnRunning(...)` calls. |
| `OnStopping(readyToRelease => ready)` | Use the typed hook above. Map FALSE to `BUSY` and TRUE to `DONE`. Update named arguments at `SUPER^` calls. Wait on inherited `BUSY`, then finish your mandatory cleanup and propagate any inherited terminal error. |
| `ITask.ResourceManager`, `Task.ResourceManager`, `ReleaseResourceRequired` | Keep acquisition and ownership in the subsystem that uses the resource. Advance preparation in `OnRunning` and service pending work and close in `OnStopping`. The independent Core `IResourceManager` interface is still available. |
| `RunningSubstate.ResourceAcquiring`, `RunningSubstate.ResourceReleasing` | Observe `State` and `RunningSubstate.Processing` or `Stopping`. Use the resource owner's own diagnostic information when you need operation progress. |
| `FileContentManager.ResourceManager.ResourceAcquired` | `FileHandle <> 0` observes logical handle availability. Verify physical closure independently when required. |
| `OriginalStopReason`, `FinalStopReason` | Inspect single immutable `StopReason`, `Succeeded`, and `IErrorProvider` (`HasError`, `Error`). |
| `Cancel` during stopping | Expect FALSE and a refusal diagnostic. Keep driving the current run to `STOPPED` and inspect `StopReason` / `Error` before `Reset`. |

Update direct implementations of `ITask` as well as derived FBs. Rebuild and deploy Tasks, Timers, FileSystem,
Loggers, Workflow and application libraries that reference them as a compatible set. Override
`Task.CheckStartPermission` (or implement `ITask.CheckStartPermission`) to expose a resource owner's recovery
decision for `Start` and for `Reset` from `STOPPED` (including borrowed Workflow tasks). When
`CheckStartPermission` denies permission, `Start` refuses before `OnBeforeStart`, `Reset` from `STOPPED` refuses
while preserving `StopReason`, `HasError`, and `Error`, and `InvokeTaskActivity.OnResetting` for an `EMBEDDED`
task remains in `ACTIVE_RESETTING` until the owner permits recovery. A failed close or a reset does not itself
confirm resource readiness.

## Preserve results for Workflow

If an `ITask` implementation returns to `READY` before `InvokeTaskActivity` reads its final result (for example,
via an external reset), the activity fails with a lost-result diagnostic during ordinary execution or stopping.
The activity releases a borrowed task before handling that failure. Another activity can then request a fresh
run of the same instance, subject to the provider's admission rules.

## Update ADS and online-change clients

`TASK_RUNNING_SUBSTATE.PROCESSING` now has value **0** and `STOPPING` has value **1**. Update numeric
`RunningSubstate.Value` bindings and comparisons when deploying the new libraries. The old value **1** meant
`PROCESSING`, and the old value **3** meant `STOPPING`. Remove handling for the retired resource phases and
refresh ADS symbol handles and type information after deployment.
Interpret a task's phase only while `State.Running` is TRUE. A standalone unbound view returns FALSE from both
predicates and `PROCESSING` from `Value`. Use the public state and diagnostic properties when rebinding.

Drain file tasks, queues and loggers before deployment. Use a fresh download when switching encodings so live
instances start with the new values. Migrate any saved task instances that use the old encoding before restoring
them. Verify subsequent online changes between builds with the same encoding using drained instances, and
observe view rebinding and file reuse on the new build. [FileSystem online-change procedure](FileSystemOnlineChange.md)
