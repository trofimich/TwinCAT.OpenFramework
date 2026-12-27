# Timers (`TOF_Timers`)

`TOF_Timers` provides five cooperative, task-driven timers built on `Tc2_Standard.LTON` and `LTIME`
(nanosecond resolution, up to `TOF_Core.LongTimes.MAX_VALUE` ≈ 213,503 days). Every timer follows the
`TOF_Tasks.Task` lifecycle (`Start` → cyclic `Execute` → `STOPPED` → `Reset`), so you can drive any of
them directly, pass them to a `TaskQueue`, or run them from `Workflow.InvokeTaskActivity`.

For a simple local on-delay inside a single FB with no task lifecycle, a native `Tc2_Standard.LTON` suffices.

## Which timer should I use?

All five timers implement the common base interface `ITimer` (`EXTENDS TOF_Tasks.ITask`: `Interval`,
`ElapsedTime`, `RemainingTime`, `Restart`, `SetIntervalAndRestart`) and inherit shared `LTON` storage and
restart/reset plumbing from `Timer`.

| Timer | Interface | Plain-language mental model | Completes on its own? | Zero interval (`LTIME#0S`) | Typical use |
| --- | --- | --- | --- | --- | --- |
| `DelayTimer` | `IDelayTimer` | Kitchen egg timer: set duration, start, rings once when done. | Yes (`DONE`, `Succeeded`) | Completes on first `Execute()` | One-shot delay or sequential queue step |
| `PausableTimer` | `IPausableTimer` (`EXTENDS IDelayTimer`) | Stopwatch countdown with a Pause/Resume button (in RAM). | Yes (`DONE`, `Succeeded`) | Completes on first `Execute()` | Step whose active time pauses while a door is open or operator holds |
| `WatchdogTimer` | `IWatchdogTimer` | Dead-man switch: must be patted (`Feed`) before time runs out, or it trips an alarm. | Yes, as **failure** (`ERROR`, `TimedOut`) | Refused by `Start()` | Detecting lost heartbeats, stuck peers, or missing handshakes |
| `PeriodicTimer` | `IPeriodicTimer` | Metronome (fixed-delay): rings every interval until you stop it. | No — runs until `Cancel()` | Pulses once per `Execute()` | Polling, sampling, periodic heartbeats, blinking indicators |
| `SignalStabilityTimer` | `ISignalStabilityTimer` | Patient filter: waits until a signal stays steady for the full duration. | Yes (`DONE`, `Stable`) | Completes on first `Execute()` while `Signal = TargetState` | Filtering bouncy switches, confirming sensor stability |

## Common base: `ITimer` and `Timer`

Every timer in `TOF_Timers` exposes the same core `ITimer` contract:

- `Interval : LTIME` (get/set) — configured duration.
- `ElapsedTime : LTIME` — non-advancing elapsed observation from the latest `Execute()`.
- `RemainingTime : LTIME` — non-advancing remaining duration clamped to `LTIME#0S`.
- `Restart() : BOOL` — cancels (if running), resets, and starts again with the current `Interval`.
- `SetIntervalAndRestart(interval : LTIME) : BOOL` — assigns `Interval` only after stopping and `Reset()`
  succeed, then calls `Start()`.

Concrete timer interfaces and FBs define role-specific completion, expiration, zero-interval, and arming
rules (for example `WatchdogTimer` refuses `Interval <= LTIME#0S` in `Start()`, including through
`SetIntervalAndRestart`).

## How each timer works and how to use it

### 1. `DelayTimer` (`IDelayTimer EXTENDS ITimer`)

Starts counting a positive `Interval` immediately inside `Start()` (`OnBeforeStart` resets and arms
`LTON`). When `Execute()` sees `LTON.Q = TRUE`, the task finishes synchronously in that same cycle with
`Elapsed = TRUE`, `Triggered = TRUE`, and `Succeeded = TRUE`.

- `Triggered` is a one-call completion pulse (cleared by the next `Execute()`, `Reset()`, or restart).
- `Elapsed` stays `TRUE` after completion until `Reset()` or restart.
- `RemainingTime`, `Restart()`, and `SetIntervalAndRestart(interval)` are inherited from `Timer`.

```st
delay.Interval := LTIME#5S;
delay.Start();

// Each PLC cycle:
delay.Execute();
IF delay.Triggered THEN
    // Runs once on the cycle when 5 s elapsed.
    advanceStep();
END_IF
```

### 2. `PausableTimer` (`IPausableTimer EXTENDS IDelayTimer`)

Extends `DelayTimer` with non-persistent `Pause()` and `Resume()`. Internally it keeps:

- `_Interval : LTIME` — the total active duration required.
- `_ElapsedBeforePause : LTIME` — active time already completed before the current segment.
- `_Paused : BOOL` — whether the countdown is currently frozen.

When you call `Pause()` while `RUNNING / PROCESSING`, it evaluates `LTON`, adds the elapsed segment to
`_ElapsedBeforePause` (with overflow-safe clamping to `_Interval`), stops `LTON`, and sets `Paused := TRUE`.
While paused, `Execute()` does nothing and returns `BUSY`. When you call `Resume()`, it clears `Paused` and
re-arms `LTON` for `_Interval - _ElapsedBeforePause`.

Pause state lives in RAM only (not `VAR PERSISTENT`). Multiple pause/resume cycles accumulate accurately.
Stopping the task (for example via `Cancel()` + `Execute()`) clears `Paused` in `OnStopping` so a stopped timer
never reports `Paused = TRUE`. `RemainingTime` is inherited from `Timer` and reflects the paused/accumulated
`ElapsedTime`.

```st
stepTimer.Interval := LTIME#30S;
stepTimer.Start();

// While the step is running:
IF safetyGateOpen THEN
    stepTimer.Pause();        // Freezes RemainingTime
ELSIF NOT safetyGateOpen AND stepTimer.Paused THEN
    stepTimer.Resume();       // Continues from RemainingTime
END_IF

stepTimer.Execute();
remaining := stepTimer.RemainingTime;

IF stepTimer.Triggered THEN
    // 30 s of ACTIVE (unpaused) time has completed.
    finishStep();
END_IF
```

### 3. `WatchdogTimer` (`IWatchdogTimer EXTENDS ITimer`)

Extends `Timer` as a dead-man switch: expiration is a **failure**, not normal completion, and
`Interval <= LTIME#0S` is invalid.

- `Start()` (including via inherited `Restart()` and `SetIntervalAndRestart(interval)`) rejects
  `Interval <= LTIME#0S` (throws `ArgumentValueNotSupportedException` in `OnBeforeStart`, which
  `Task.Start()` turns into `FALSE` with `refuseReason`) and latches `Interval` as the active timeout.
- Changing `Interval` while `RUNNING` does not disturb the active countdown (even setting `LTIME#0S`); the new
  value takes effect on the next accepted `Feed()` or `Start()`.
- Healthy code calls `Feed()` while `RUNNING / PROCESSING` and `Interval > LTIME#0S` to latch the current
  `Interval` and reset `LTON` back to zero. If `Interval <= LTIME#0S`, `Feed()` returns `FALSE` without
  modifying the active timer.
- `ElapsedTime` and `RemainingTime` report progress against the active latched interval while armed (and
  against `Interval` when disarmed).
- If the active interval elapses without a `Feed()`, `OnRunning` returns `TASK_PROCESSING_STATE.ERROR` with
  `"Watchdog timer '<Name>' expired"` (no exception throw/catch inside `Execute`).
- On timeout: `State.Stopped = TRUE`, `StopReason.Failure = TRUE`, `HasError = TRUE`, `TimedOut = TRUE`,
  and `Succeeded = FALSE`.

```st
watchdog.Interval := LTIME#2S;
IF watchdog.Start(refuseReason => reason) THEN
    // Alive while frames keep arriving
END_IF

// When a valid frame arrives:
IF frameReceived THEN
    watchdog.Feed();
END_IF

// Each PLC cycle:
watchdog.Execute();
IF watchdog.TimedOut THEN
    alarmMessage := watchdog.StopReason.Message;
    handleCommunicationLoss();
END_IF
```

### 4. `PeriodicTimer` (`IPeriodicTimer EXTENDS ITimer`)

Extends `Timer` to run repeatedly in **fixed-delay** mode and stays `RUNNING` until you call
`Cancel()` (and advance `Execute()`).

- Each time `LTON.Q` turns `TRUE` during `Execute()`, `TickCount` increments, `Triggered` becomes `TRUE`,
  and a positive `Interval` restarts from zero on that same `Execute()` call.
- Because the next period starts from the `Execute()` that emitted the tick (fixed-delay), a delayed scan or
  debugger breakpoint **never** causes a burst of catch-up ticks.
- `Triggered` is cleared automatically at the start of the next `Execute()`, during `OnStopping()`, and by
  `Reset()`, `OnBeforeStart()`, or `Restart()`. Reading `Triggered` does not consume it.
- `ElapsedTime`, `RemainingTime`, `Restart()`, and `SetIntervalAndRestart(interval)` are inherited from
  `Timer`.
- With `Interval = LTIME#0S`, it resets `LTON` and emits one tick on every `Execute()`, so switching `Interval`
  from `LTIME#0S` to a positive value while running starts the new `LTON` period cleanly from zero.

```st
heartbeat.Interval := LTIME#1S;
heartbeat.Start();

// Each PLC cycle:
heartbeat.Execute();
IF heartbeat.Triggered THEN
    sendHeartbeat(sequence := heartbeat.TickCount);
END_IF

// To stop:
IF stopRequested THEN
    heartbeat.Cancel();
    heartbeat.Execute();
END_IF
```

### 5. `SignalStabilityTimer` (`ISignalStabilityTimer EXTENDS ITimer`)

Extends `Timer` to filter noisy boolean signals. Unlike `DelayTimer`, `Start()` does **not** start
counting immediately — it only resets `LTON`. On each `Execute()`:

- While `Signal = TargetState` (default `TargetState := TRUE`), `LTON` runs toward `Interval`.
- Whenever `Signal <> TargetState`, `LTON` resets to `LTIME#0S` and the timer stays `BUSY`.
- Once `Signal` stays equal to `TargetState` continuously for `Interval`, the task completes with
  `Stable = TRUE`, `Triggered = TRUE`, and `Succeeded = TRUE`.
- `Interval`, `ElapsedTime`, `RemainingTime`, `Restart()`, `SetIntervalAndRestart(interval)`, and `OnReset()`
  are inherited directly from `Timer`.
- `Reset()` resets `LTON` while preserving `Interval`, `TargetState`, and `Signal` (your latest input).

```st
partConfirmed.Interval := LTIME#50MS;
partConfirmed.TargetState := TRUE; // Use FALSE for active-low sensors
partConfirmed.Start();

// Each PLC cycle:
partConfirmed.Signal := rawPhotoEye;
partConfirmed.Execute();

IF partConfirmed.Triggered THEN
    // Sensor stayed TRUE continuously for 50 ms.
    acceptPart();
END_IF
```

## Hierarchy overview

```text
TOF_Tasks.ITask
 └─ ITimer (Interval, ElapsedTime, RemainingTime, Restart, SetIntervalAndRestart)
     ├─ IDelayTimer (Elapsed, Triggered)
     │   └─ IPausableTimer (Paused, Pause, Resume)
     ├─ IWatchdogTimer (TimedOut, Feed)
     ├─ IPeriodicTimer (Triggered, TickCount)
     └─ ISignalStabilityTimer (Signal, TargetState, Stable, Triggered)

TOF_Tasks.Task
 └─ Timer (IMPLEMENTS ITimer; owns _Timer : LTON + shared Restart/Reset/RemainingTime)
     ├─ DelayTimer (IMPLEMENTS IDelayTimer)
     │   └─ PausableTimer (IMPLEMENTS IPausableTimer)
     ├─ WatchdogTimer (IMPLEMENTS IWatchdogTimer)
     ├─ PeriodicTimer (IMPLEMENTS IPeriodicTimer)
     └─ SignalStabilityTimer (IMPLEMENTS ISignalStabilityTimer)
```
