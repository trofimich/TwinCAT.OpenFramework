# JSON and EventLogger: task ownership

`TOF_JSON.AutomaticJsonSerializer`, `TOF_JSON.JsonSerializationReader`,
`TOF_JSON.JsonSerializationWriter`, `TOF_Core.FixedEventLoggerMessage`,
`TOF_Core.ConfigurableEventLoggerMessage`, `TOF_Core.FixedEventLoggerAlarm`,
`TOF_Core.ConfigurableEventLoggerAlarm`, `TOF_Core.FixedAlarmGroup<N>`, and
`TOF_Core.ConfigurableAlarmGroup<N>` must each be used by **one PLC task only**. Every method call, property read/write, initialization,
and cleanup on one instance must happen in that same task, one call at a time.

These classes have no built-in thread locks or cross-task checks, and you must not call
an instance again from inside its own callback. `Try` methods catch normal runtime errors
and return `FALSE`, but they cannot make cross-task access or recursive callbacks on the
same instance safe.

Assign each program below to its matching PLC task. Every standalone task must call
`DynamicMemoryManager.RaiseIfAllocationFailed()` outside `__TRY`/`__CATCH` recovery
blocks at task entry and as the final action after end-of-cycle exception cleanup
(`ExceptionManager.Cleanup()`, `DynamicMemoryManager.CleanupMemory()`)
(`AutomationRunner` handles both boundaries and cleanup automatically if you use it).

Use `AutomaticJsonSerializer` for a typed PLC data snapshot. Use the serialization
reader and writer for a component's explicit `ISerializable` contract.
The reader's nodes belong to its current document and expire at the next `ParseDocument`.
Consume output only after successful conversion. A successful EventLogger send
reports native acceptance for that call. The event instance stays with its owning task.

## Separate JSON instances

Define a static structure type with native type information available to the
JSON library:

```iecst
(*! <summary>Holds an owner task's position and readiness snapshot for JSON output.</summary> *)
TYPE ST_JsonSnapshot :
STRUCT
    Position : LREAL;
    Ready : BOOL;
END_STRUCT
END_TYPE
```

Assign `PRG_ControlJson` to `Task_Control`. The owner task updates `snapshot`
and sets `serializeRequested` when output is needed:

```iecst
(*! <summary>Serializes a snapshot owned exclusively by Task_Control.</summary> *)
PROGRAM PRG_ControlJson
VAR
    serializer : TOF_JSON.AutomaticJsonSerializer;
    snapshot : ST_JsonSnapshot;
    json : TOF_Core.JSON_DOCUMENT;
    jsonSize : UDINT;
    jsonValid : BOOL;
    serializeRequested : BOOL;
END_VAR

IF serializeRequested THEN
    serializeRequested := FALSE;
    jsonValid := serializer.TrySerializeStructure(
        sourceStructure := snapshot,
        extender := 0,
        targetDocument := json,
        jsonSize => jsonSize);
END_IF
```

Assign a second program to `Task_Diagnostics`, with its own storage:

```iecst
(*! <summary>Serializes a snapshot owned exclusively by Task_Diagnostics.</summary> *)
PROGRAM PRG_DiagnosticsJson
VAR
    serializer : TOF_JSON.AutomaticJsonSerializer;
    snapshot : ST_JsonSnapshot;
    json : TOF_Core.JSON_DOCUMENT;
    jsonSize : UDINT;
    jsonValid : BOOL;
    serializeRequested : BOOL;
END_VAR

IF serializeRequested THEN
    serializeRequested := FALSE;
    jsonValid := serializer.TrySerializeStructure(
        sourceStructure := snapshot,
        extender := 0,
        targetDocument := json,
        jsonSize => jsonSize);
END_IF
```

In the code above, both `PRG_ControlJson` and `PRG_DiagnosticsJson` use the same local
variable names, but they are completely separate instances in separate tasks. Only read
the output JSON when `jsonValid` is `TRUE` (`jsonSize` includes the trailing null byte).
If `TrySerializeStructure` returns `FALSE`, the output buffer may be half-written and must not be
used.

Having separate serializers does not automatically protect shared PLC data. If the
diagnostics task needs data from the control task, copy a safe snapshot between tasks
first using proper task synchronization — assigning a struct while another task is
still writing to it can mix old and new fields. Likewise, synchronize sharing the finished
JSON text with another task. While deserializing into a variable, make sure no other
task reads it half-updated.

## Extender callbacks and nested conversion

`WritePrefix` and `WriteSuffix` run inside the serializer's own PLC task. The callback
may only use the supplied writer while that callback is running — do not store it or
pass it to another task.

For example, while `outerSerializer` is inside `WritePrefix`:

| Callback action | Contract |
| --- | --- |
| Write the prefix through the supplied SAX writer | Supported |
| Call SerializeStructure/TrySerializeStructure or DeserializeStructure/TryDeserializeStructure on `outerSerializer` | Not allowed (the same serializer is already busy) |
| Read `outerSerializer.DecimalPlaces` or call `SetDecimalPlaces` | Not allowed while serialization is running |
| Convert an independent structure with `nestedSerializer` and a separate buffer | Supported if that serializer is idle and belongs to this task |

Keep the outer input data and output buffer unchanged and untouched by other code
during the callback, and do not write a nested conversion into those same buffers. If
your extender stores state across calls, keep it dedicated to one task or synchronize it
yourself. Make sure callbacks never loop back and call a serializer that is already
running.

## Separate EventLogger message instances

`FixedEventLoggerMessage` and `ConfigurableEventLoggerMessage` are concrete,
non-copyable (`no_assign`) function blocks implementing `IEventLoggerMessage` over
`EventLoggerMessage`. Use `FixedEventLoggerMessage` when `eventEntry` is fixed
at construction and the default TwinCAT ADS symbol path is sufficient (`Configured` is
`TRUE` immediately). Use `ConfigurableEventLoggerMessage` (no `FB_init`) for arrays,
deferred/dynamic initialization, or custom `sourceName`, `sourceId`, and `SourceGuid`.
Both create the native `FB_TcMessage` lazily on the first `PrepareArguments`,
`SetJsonAttribute`, `Send`, or `Try*` call and release it in `FB_exit` (including during
Online Change relocation, where the relocated copy recreates it lazily).

```iecst
(*! <summary>Sends events exclusively from Task_Control.</summary> *)
PROGRAM PRG_ControlEvents
VAR
    message : TOF_Core.FixedEventLoggerMessage(
        eventEntry := TC_EVENTS.MyEvents.MachineReady
    );
    sendRequested : BOOL;
    sent : BOOL;
END_VAR

IF sendRequested THEN
    sendRequested := FALSE;
    IF message.TrySetJsonAttribute(jsonAttribute := '{"ready":true}') THEN
        sent := message.TrySend();
    END_IF
END_IF
```

```iecst
(*! <summary>Sends events exclusively from Task_Diagnostics.</summary> *)
PROGRAM PRG_DiagnosticsEvents
VAR
    message : TOF_Core.FixedEventLoggerMessage(
        eventEntry := TC_EVENTS.MyEvents.DiagnosticsNote
    );
    sendRequested : BOOL;
    sent : BOOL;
END_VAR

IF sendRequested THEN
    sendRequested := FALSE;
    sent := message.TrySend();
END_IF
```

Use `PrepareArguments` / `TryPrepareArguments` to chain structured `I_TcArguments`
values before `Send` / `TrySend`, and `ClearArguments` / `TryClearArguments` to reset
them. `SetJsonAttribute` and `TrySetJsonAttribute` reject empty or whitespace-only text
before creating the native message. On `ConfigurableEventLoggerMessage`, call `Configure`
or `TryConfigure` before use (`TryConfigure` is safe to call from a parent `FB_init`);
the first call preserves the default symbol path when `sourceName` is empty, while
subsequent calls reset `_SourceInfo` (including `SourceGuid`) before applying overrides.
Pass an optional `sourceGuid` via a local variable (`REFERENCE TO Global.GUID := 0`,
copied by value when valid). Subclasses
that add instance fields must override `ClassName`, `NamespaceName`, and `SelfSize`.

## Operator alarms and alarm groups

`FixedEventLoggerAlarm` and `ConfigurableEventLoggerAlarm` implement `IEventLoggerAlarm` (extending `IAlarm`) over
`EventLoggerAlarm`, wrapping `Tc3_EventLogger.FB_TcAlarm` with idempotent
ISA-18.2 transitions (`Raise`, `Clear`, `Confirm`, `SetCondition`, and their `Try*`
variants), `I_TcArguments` and JSON attribute helpers, `Enabled` (default `TRUE`; setting
`FALSE` suppresses only new raises without hiding already active or unconfirmed occurrences),
and Online Change reattachment
(`FB_exit` sets a reattach flag when `bInCopyCode` is `TRUE`, and `FB_reinit` calls
`FB_TcEventLogger.GetAlarmEx` with a `CreateEx` fallback). Unconfigured
`ConfigurableEventLoggerAlarm` instances fail fast with `InvalidStateException` (or
`FALSE` in `Try*`), including `SetCondition(active := FALSE)` and even when `Enabled = FALSE`.
Active or unconfirmed alarms cannot be reconfigured or manually released until cleared and
confirmed so native alarms are not orphaned in the EventLogger service.

`FixedAlarmGroup<ALARM_COUNT>` (`ABSTRACT` over `AlarmGroup`, implementing `IAlarmGroup`) lets a concrete
alarm-catalog FB declare its own persistent alarm fields and expose them through `PROTECTED Alarms` without
exposing `AddAlarm` or `ClearRegistrations` (`{attribute 'no_copy'}` or `FB_reinit` is required on self-referential
interface arrays for Online Change). `ConfigurableAlarmGroup<ALARM_CAPACITY>` (concrete, implementing
`IConfigurableAlarmGroup`) aggregates up to `ALARM_CAPACITY` borrowed `IAlarm` instances at runtime via
`AddAlarm`/`TryAddAlarm` and supports `ALARM_CAPACITY = 0` (as `FixedAlarmGroup<0>` supports `ALARM_COUNT = 0`).
Defaults enforce strict two-step ISA-18.2 reset interlocking (`MinimumBlockingSeverity := TcEventSeverity.Error`,
`RequireConfirmationBeforeReset := TRUE`): physically raised blocking alarms always block reset
(`CanResetEquipment = FALSE`), and cleared unconfirmed blocking alarms (fleeting alarms) continue blocking reset
until `Confirm` unless `RequireConfirmationBeforeReset` is set to `FALSE`. Use
`IAlarmGroup.CheckResetPermission(blockReason)` inside `IResetInterlock.CheckResetPermission` to return a summary
diagnostic and fail closed on missing storage, null slots, or unconfigured `IEventLoggerAlarm` slots. `TryConfirmAll` and `TryClearAll`
continue traversing remaining slots after a non-OOM `FALSE` result or null slot so healthy alarms still progress.
`ClearRegistrations` on `IConfigurableAlarmGroup` only drops references inside the group without clearing or
releasing the alarms.

Keep one owner task per `FixedEventLoggerMessage`, `ConfigurableEventLoggerMessage`,
`FixedEventLoggerAlarm`, `ConfigurableEventLoggerAlarm`, `FixedAlarmGroup<N>`, and
`ConfigurableAlarmGroup<N>` instance, and keep every alarm owned by the same task as its group.
`_SourceInfo` is intentionally left without `{attribute 'hide'}` so TwinCAT can generate
the default symbol path when `sourceName` is empty.

If `TrySend`, `TryRaise`, `TryClear`, or `TryConfirm` returns `FALSE`, nothing retries
automatically — decide in your application what to do next. Having separate instances also
does not automatically give them different event IDs or source names; configure those in
your application as needed.

## If a shared service is needed later

If multiple tasks need to log events, you could build an application wrapper that takes
requests through a thread-safe queue and calls TwinCAT's event logger from one dedicated
task. Such a service should clearly define queue size, what happens when full, ordering,
and how callers check delivery results. Store full copies of event text inside queue
items rather than pointers to temporary buffers, writers, or task-local exceptions.

This queued service is just an idea for how your application could extend it — not
a built-in `EventLogger` API. Wrapping one shared instance in a mutex does not make
multi-task access supported, because TwinCAT system blocks underneath can also expect
all calls to stay in one task.
