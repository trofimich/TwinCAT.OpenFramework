# Migrating Task descendants and clients

## Write a task

For a task that finishes its work before returning a result, override `OnRunning`. Return `BUSY` for another
work scan, `DONE` for success, `ABORTED` for an internal halt, or `ERROR` with a diagnostic. The default stopping
step finishes the run in the same `Execute` as a terminal return. A work exception begins stopping on the next
`Execute`. See [CopyValueTask](../Sources/TwinCAT.OpenFramework.HowTo/Tasks/CopyValueTask.TcPOU) and its
[cyclic caller](../Sources/TwinCAT.OpenFramework.HowTo/Tasks/SimpleTaskExample.TcPOU).

If an issued action needs service after work ends, override this hook as well.

```iecst
METHOD PROTECTED OnStopping : TOF_Tasks.TASK_STOPPING_RESULT
VAR_IN_OUT
	stopReasonMessage : TOF_Core.ERROR_MESSAGE;
END_VAR
```

Advance one bounded step per call. Return `BUSY` while an action is pending and `DONE` when stopping finishes
with the initiating result. If stopping ends in failure, write its diagnostic to `stopReasonMessage` and return
`ERROR`. That return publishes `STOPPED` with `FinalStopReason = FAILURE` and preserves the original reason
and text. An exception escaping `OnStopping` leaves the task in `RUNNING / STOPPING`, with one attempt to log
the exception per run. A later `Execute` invokes the hook again. Catch exceptions locally when repeating an
interrupted action would be unsafe, and return `ERROR` once mandatory cleanup has finished.

`TaskQueue` returns the final diagnostic of a child that first reports failure during stopping. Waiting children
stay `READY`. `FileContentManager` retains that result while it finishes any submitted open and closes any
handle. It submits close once and polls it across cycles. Native `close.bError` is logged with its error ID.
An exception ends the close attempt with an unknown physical outcome. If child stopping and close both fail
terminally, the final diagnostic identifies both. See
[FileContentManager](../Sources/TwinCAT.OpenFramework.FileSystem/Tasks/File/FileContent/FileContentManager.TcPOU)
and [TextFileExample](../Sources/TwinCAT.OpenFramework.HowTo/FileSystem/TextFileExample.TcPOU).

## Update existing ST code and libraries

| Previous API | Migration |
| --- | --- |
| `OnStopping(readyToRelease => ready)` | Use the typed hook above. Map FALSE to `BUSY` and TRUE to `DONE`. Update named arguments at `SUPER^` calls. Wait on inherited `BUSY`, then finish your mandatory cleanup and propagate any inherited terminal error. |
| `ITask.ResourceManager`, `Task.ResourceManager`, `ReleaseResourceRequired` | Keep acquisition and ownership in the subsystem that uses the resource. Advance preparation in `OnRunning` and service pending work and close in `OnStopping`. The independent Core `IResourceManager` interface is still available. |
| `RunningSubstate.ResourceAcquiring`, `RunningSubstate.ResourceReleasing` | Observe `State` and `RunningSubstate.Processing` or `Stopping`. Use the resource owner's own diagnostic information when you need operation progress. |
| `FileContentManager.ResourceManager.ResourceAcquired` | `FileHandle <> 0` observes logical handle availability. Verify physical closure independently when required. |
| `Cancel` during stopping | Expect FALSE and a refusal diagnostic. Keep driving the current run to `STOPPED` and copy both results before `Reset`. |

Update direct implementations of `ITask` as well as derived FBs. Rebuild and deploy Tasks, Timers, FileSystem,
Loggers, Workflow and application libraries that reference them as a compatible set. Use the existing
`ITaskRunAdmission` capability to expose a resource owner's recovery decision for a borrowed Workflow task.
A failed close or a reset does not itself confirm resource readiness.

## Preserve results for Workflow

A task can call `Reset` from `OnAfterStop`, clearing the final result before `Execute` returns. For a task
driven by `InvokeTaskActivity`, leave the result available in `STOPPED` for the activity to read. A task that
returns to `READY` first causes the activity to fail with a lost-result diagnostic, during ordinary execution
or stopping. The activity releases a borrowed task before handling that failure. Another activity can then
request a fresh run of the same instance, subject to the provider's admission rules.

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
