# Core: agreed decisions

<a id="dmm-remove-cooperative-cleanup-2027-01-02"></a>

## 2027-01-02. Removal of `cooperativeCleanupMemory`, `MissedCleanupCount`, and `LastSystemTaskCycleCount`

With owner approval (2027-01-02), automatic fallback cleanup on cycle-count change and its diagnostic counter were
removed from `DynamicMemoryManager` and `TASK_AUTO_DISPOSE_REGISTRY` without a compatibility alias (superseding the
`cooperativeCleanupMemory` and `MissedCleanupCount` clauses of
[#dmm-aggregate-growth-2026-11-26](#dmm-aggregate-growth-2026-11-26) and
[Exceptions.md](Exceptions.md#aggregate-buffer-growth-2026-11-26)):

- **API and implementation changes (`DynamicMemoryManager.TcPOU`):** Removed the
  `cooperativeCleanupMemory(taskIndex := taskIndex)` call from `RegisterAutoDisposedObject`, deleted
  `METHOD PRIVATE cooperativeCleanupMemory` and public `PROPERTY MissedCleanupCount : UDINT`, and removed
  `; diagnostic counts remain unchanged` from `CleanupMemory` DocGen. `RegisterAutoDisposedObject` no longer reads
  `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount` or triggers object release during registration.
- **Internal registry layout (`TASK_AUTO_DISPOSE_REGISTRY.TcDUT`):** Removed `LastSystemTaskCycleCount : UDINT` and
  `MissedCleanupCount : UDINT`, keeping only `Objects : POINTER TO IObject`, `BufferCapacity : DWORD`, and
  `ObjectCount : DWORD`.
- **Contract and Online Change:** Explicit task-boundary `DynamicMemoryManager.CleanupMemory()` (enforced by
  `AutomationRunner`, standalone `TestRunner`, and standalone cyclic tasks) is the sole cyclic auto-dispose
  reclamation mechanism; `CleanupAllTasksMemory()` releases all registries on application shutdown. Removing the two
  `UDINT` fields alters the layout of `_TaskAutoDisposeRegistries` in `DynamicMemoryManager`, so the first transition
  from an older build requires full application reinitialization (compatible Online Change between builds sharing the
  new layout remains safe because `_MemoryCleanupHelper.FB_exit` skips cleanup when `bInCopyCode = TRUE`).
- **Compatibility (breaking change):** External callers reading `DynamicMemoryManager.MissedCleanupCount` must remove
  that reference and ensure explicit `CleanupMemory()` calls at every task-cycle boundary.

<a id="logmanager-task-log-state-and-filter-nothrow-2027-01-01"></a>

## 2027-01-01. `ILogFilter` no-throw contract and consolidated `TASK_LOG_STATE` in `LogManager`

With owner approval (2027-01-01):

- **`ILogFilter` no-throw contract:** Documented on `ILogFilter` and `ILogFilter.ShouldLog` that filter
  implementations must never throw or propagate exceptions (contain internal failures and return a `BOOL` result).
  `LogManager` (`LogManager`, `Filter`, `TryLog*`) documents the assumption that `Filter.ShouldLog` does not throw,
  while retaining its outer `__TRY`/`__CATCH` boundary in `TryLog*` and `ExecuteCurrentTaskLogger` for backend and
  exception-diagnostic calls.
- **`TASK_LOG_STATE` consolidation:** Replaced the four parallel per-task arrays in `LogManager` (`_DefaultLoggers`,
  `_TaskLoggers`, `_ActiveCallDepth`, `_InDefaultLogger`) with a single array
  `_TaskStates : ARRAY [1..System.TASK_COUNT] OF TASK_LOG_STATE` (`Utilities\Logging\Internal\TASK_LOG_STATE.TcDUT`,
  with `DefaultLogger : AdsLogger`, `AssignedLogger : ILogger`, `InManagerCall : BOOL`, and
  `InDefaultLogger : BOOL`, without `{attribute 'hide'}`).
- **Two-flag re-entry invariant:** `InManagerCall : BOOL` replaces `_ActiveCallDepth : UINT` (which could only take
  `0` or `1`), and `ExecuteCurrentTaskLogger` guards entry on
  `InManagerCall OR_ELSE InDefaultLogger`. When `AssignedLogger = 0`, `InManagerCall = TRUE` during `Filter.ShouldLog`
  while `InDefaultLogger = FALSE`, so re-entrant `LogManager.TryLog*` from `ShouldLog` routes to `DefaultLogger`
  without re-entering filtering or counters, and re-entry already inside `DefaultLogger` returns `FALSE` immediately.
- **Online Change layout note:** Consolidating the four arrays changes `LogManager` instance layout on the first
  Online Change from the prior build (`AssignedLogger` resets to `0` / `DefaultLogger`); bitwise relocation between
  compatible `TASK_LOG_STATE` builds is safe because `AdsLogger` extends `Object` with no internal self-addresses.

<a id="logmanager-unconditional-system-snapshot-2027-01-01"></a>

## 2027-01-01. Unconditional shared `SystemException` stack snapshot in `LogManager.TryLogException`

With owner approval (2027-01-01), `LogManager.TryLogException` now unconditionally copies the calling task's shared
`SystemException` wrapper into call-local stack storage (`systemSnapshot`) before filtering or calling the logger
backend (superseding the `_Filter <> 0` condition introduced on 2026-11-24 in
[Exceptions.md](Exceptions.md#error-snapshot-2026-11-24)):

- **Code and DocGen:** Removed the `_Filter <> 0 AND_THEN` guard before
  `ExceptionManager.CopySharedSystemException(exception := exception, snapshot := systemSnapshot)` in
  `LogManager.TryLogException`, and updated its DocGen accordingly.
- **Safety rationale:** Previously, when `_Filter = 0`, a custom `ILogger` handling a nested native exception during
  `TryLogException` could overwrite `_SystemExceptions[taskIndex]` while reading the exception being logged.
  Unconditional stack copying performs zero heap allocation, protects both `Filter.ShouldLog` and
  `selectedLogger.TryLogException`, and allows catch boundaries such as `Workflow.handleWorkflowException` to log
  shared `SystemException` instances without calling `Clone()`.
- **Boundaries:** Reentrant calls (`_TaskStates[taskIndex].InManagerCall`) continue routing directly to
  `_TaskStates[taskIndex].DefaultLogger` (`FINAL AdsLogger`, which does not invoke `GetLastException`). No public
  signatures changed. See also [Exceptions.md](Exceptions.md#toerror-nothrow-and-logmanager-snapshot-2027-01-01) for
  the companion non-throwing `ToError` contract.

<a id="naming-alignment-2026-12-30"></a>

## 2026-12-30. Repository-wide naming contract alignment (`Core`, `Collections`, `Comparison`, `JSON`, `IO.Models`)

With owner approval (2026-12-30), breaking API and type renames were applied across the foundational libraries
(preserving existing member and object GUIDs; only the new shared `SERIAL_22BYTE_CHANNEL` struct received a new GUID)
without changing runtime behavior or ownership semantics:

- **`Core` (`TOF_Core`)**: `SystemTypeClassConvertor` -> `SystemTypeClassConverter`;
  `IPredicate.Check(valueToCompare)` -> `Matches(candidate)`; `Memory.IsDynamicData` -> `IsDynamicMemoryArea`;
  `System`/`TaskSystemState.SystemDataValid` -> `SystemTimeReady` and `SystemTimeSynchronisationInterval` ->
  `SystemTimeSynchronizationInterval`; `TaskSystemState.TimeZoneAdsErrorId` -> `SystemTimeZoneAdsErrorId`;
  `SystemAnyTypes.CheckIsNull` -> `IsNull`; `SystemAnyTypes.TryParse` / `GenericTypeClasses.TryParse` ->
  `TryParseTypeName`; `Bytes.SearchByte(searchingByte)` -> `FindByte(targetByte)` and `Swap*Bytes(data)` -> `(bytes)`;
  `Strings.GetBoundedLength(capacity)` / `WideStrings.GetBoundedLength(capacityBytes)` -> `(bufferByteSize)`;
  `Strings.FitTo`/`TryFitTo(maxChars)` -> `(maxByteLength)` and `WideStrings.FitTo`/`TryFitTo(maxChars)` -> `(maxLength)`;
  `WideStrings.ConvertAnyToString255`/`ConvertAnyToStringFit255`/`ConvertString*ToAnyType` -> `*WString*`;
  `IGenericValueValidator.Validate(validatedObjectName)` -> `(valueName)`; `Random.GetInRange`/`GetWithDispersion*` ->
  `GetValue*`; `LogManager.*MessageCounter` / `*ByCategoryCounters` -> `*Count` / `*Counts`;
  `IObject.ReferenceEquals(object)` -> `(other)` and `Objects.ReferenceEquals(object1, object2)` -> `(first, second)`;
  `IComparable.CompareTo(otherValue)` -> `(other)`; `GENERIC_MEMORY_MANAGEMENT_BEHAVIOR.STORE_ORIGINAL_REFERENCE_AND_NOT_OWNS_MEMORY`
  -> `BORROW_ORIGINAL_REFERENCE`; `SerializationValueTypes.STRING_TYPE_NAME_SUFFIX` -> `STRING_TYPE_SUFFIX`;
  `ExceptionManager.ReThrowLastException` -> `RethrowLastException`; `System.ConvertTimestructToLongDateTime` ->
  `ConvertTimeStructToLongDateAndTime`; exception helper type-class parameters unified to `*TypeClass`.
- **`Collections` (`TOF_Collections`)**: `UniqueDataSet` / `IUniqueDataSet` / `IReadOnlyUniqueDataSet` /
  `UniqueDataSetEnumerator` (`UniqueDataSet\`) -> `UniqueSet` / `IUniqueSet` / `IReadOnlyUniqueSet` /
  `UniqueSetEnumerator` (`UniqueSet\`); `Dictionary` `FindKeyPosition` / `FindGenericKeyPosition` -> `FindKeyIndex` /
  `FindGenericKeyIndex` (with `PROTECTED FINAL FindKeyIndex` renamed to `FindKeySlot` to avoid colliding with the
  public `IReadOnlyDictionary.FindKeyIndex`); `UniqueSet` `FindValuePosition` / `FindGenericValuePosition` ->
  `FindValueIndex` / `FindGenericValueIndex`; `ByteList` `DataAddress` -> `BufferAddress`, `AppendData`/`LoadFromData`/
  `WriteData` -> `AppendBytes`/`LoadFromBytes`/`WriteBytes`, `Get`/`Set`/`Find`/`Remove` -> `GetByte`/`SetByte`/
  `FindByteIndex`/`RemoveByte`; `List.Get` -> `GetByIndex`; `Queue.RemoveFirst` -> `Dequeue`; `Stack.RemoveLast` -> `Pop`.
- **`Comparison` (`TOF_Comparison`)**: `StringAsciiCaseInsensitiveComparer.EqualsAsciiIgnoreCase` ->
  `AreEqualAsciiCaseInsensitive` (`*CapacityBytes`); `StandardComparers.GetForTypeClass` -> `GetComparerForTypeClass`.
- **`JSON` (`TOF_JSON`)**: `AutomaticJsonSerializer` `Serialize`/`Deserialize`/`TrySerialize`/`TryDeserialize`/
  `InternalSerialize`/`InternalDeserialize` -> `*Structure`, with `json`/`targetJson` -> `document`/`targetDocument`.
- **`IO.Models` (`TOF_IOModels`)**: Unified identical `EL6001_CHANNEL`, `EL6002_CHANNEL`, `EL6021_CHANNEL`, and
  `EL6022_CHANNEL` into `Serial\SERIAL_22BYTE_CHANNEL` and updated `EL6001`, `EL6002`, `EL6021`, `EL6022`,
  `EP6001_0002`, and `EP6002_0002` to reference it.

Compatibility (breaking change): external consumers must update references and rebuild in dependency order.

<a id="serialization-api-naming-unification-2026-12-28"></a>

## 2026-12-28. Serialization API naming unification (`ISerializationReader`, `TOF_JSON`)

With owner approval (2026-12-28), serialization method names and terminology were unified across `TOF_Core` and
`TOF_JSON` without changing runtime behavior, error codes, diagnostics, or ownership contracts:

- `TOF_Core.ISerializationReader.GetItem` -> `GetArrayElement` and `GetArraySize` -> `GetArrayLength` (preserving
  member GUIDs); DocGen terminology on `ISerializationWriter` and `JsonSerializationWriter` aligned to `array` /
  `array elements`.
- `TOF_JSON.JsonSerializationReader.Parse` -> `ParseDocument` and `TOF_JSON.JsonSerializationWriter.Serialize` ->
  `WriteDocument` (preserving member GUIDs; `ISerializable.Serialize` and `AutomaticJsonSerializer.Serialize` are
  unchanged).
- Internal `TOF_JSON.JsonDatatypes.ToDatatypeName` -> `FindDatatypeName` (preserving member GUID).

Compatibility (breaking change): external callers must update to the renamed methods and rebuild in dependency order
(`TOF_Core` -> `TOF_JSON`, `TOF_Workflow` -> downstream projects).

<a id="core-json-wave2-defects-2026-12-27"></a>

## 2026-12-27. Wave 2 Core/JSON safety contracts (`LinearRamp`, `ReplaceInSource*`, `JsonSerializationReader`)

With owner approval (2026-12-27):

- **`LinearRamp` (`{attribute 'no_assign'}`):** Bitwise assignment of `LinearRamp` is disabled at compile time
  (`C0540`) because `_CurrentValueReference` aliases `_LocalCurrentValue` or an external target and `FB_reinit`
  rebinds only on Online Change relocation (matches [FB assignment](#fb-assignment-2026-11-29)).
- **`Strings` / `WideStrings` (`ReplaceInSource*` / `TryReplaceInSource*`):**
  - Buffer overlap between `sourceString` and `oldSubstring` or `newSubstring` (checked with overflow-free `ULINT`
    arithmetic in `PRIVATE buffersOverlap` before any writes and before the empty-`oldSubstring` early return)
    fails atomically with `sourceString` unchanged (`NotSupportedException` for `ReplaceInSource*`, `FALSE` with
    `replacementCount = 0` for `TryReplaceInSource*`). Invalid `sourceString` descriptors (`pValue = 0` or
    `diSize < CHAR_SIZE`) are rejected before writing (`TargetVariableMemoryOverflowException` / `FALSE` with
    `replacementCount = 0`).
  - When `maxReplacements = 0` and a 65,536th replacement would overflow `replacementCount : UINT`
    (`UnsignedInt16.MAX_VALUE`), `InternalReplaceInSource` stops before applying that replacement, leaving 65,535
    valid NUL-terminated replacements (`NotSupportedException` for `ReplaceInSource*`, `FALSE` with
    `replacementCount = 65535` for `TryReplaceInSource*`).
  - **Confirmed Build 4026 runtime behavior (`VAR_OUTPUT` unwind):** When a TwinCAT `METHOD` raises an exception
    (`__TRY`/`__CATCH` unwind), TwinCAT does not copy `VAR_OUTPUT` (`=>`) arguments back to the caller's variables
    (confirmed on `StringsTest/ReplaceInSource` and `WideStringsTest/ReplaceInSource`). Consequently,
    `TryReplaceInSource*` reports `replacementCount` on failure, whereas `ReplaceInSource*` throws and leaves the
    caller's `replacementCount` variable unchanged.
- **`TOF_JSON.JsonSerializationReader.ReadValue` (`TYPE_STRING`):** Rejects embedded NUL (`\u0000`) escapes before
  calling `_Parser.CopyString` (leaving the destination buffer unchanged) via shared `PRIVATE` helper
  `throwIfContainsNullEscape`, and validates `copiedSize = domStringSize` and
  `Strings.GetBoundedLength(address := data, capacity := size) + CHAR_SIZE = copiedSize` after copying. Failures
  raise `StandardException` (`JsonErrorCodes.INVALID_ARGUMENT`, `'Invalid JSON configuration: parse failure'`),
  matching `TYPE_WSTRING`, while preserving the existing `'CopyString failed for ...'` diagnostic when
  `CopyString` returns `0`.

<a id="core-timeout-exception-ltime-2026-12-27"></a>

## 2026-12-27. Migrating `ITimeoutException` and `Exceptions.ThrowTimeout` to `LTIME`

With owner approval, `timeoutValue` on `ITimeoutException.Throw`, `TimeoutException.Throw`, and
`Exceptions.ThrowTimeout` was migrated from `TIME` to `LTIME` to match the `LTIME` migration across `TOF_Timers`,
`TOF_Workflow`, and `TOF_Automation`. Direct callers passing `TIME` literals rely on IEC widening or should update
to `LTIME` (Build 4026 compiler/SA warning behavior is queued for verification in `Audit/VALIDATION.md`).

## Plan step 1 summary — 2026-11-24

Reference contracts for the dependent libraries: `GENERIC_VALUE` copies the descriptor, and the operation determines
the right to release. A cursor and its `Current` have separate lifetimes. An exception lives within a task, `ERROR`
keeps a copy. Try preserves the terminal OOM latch for the task boundary. `LogManager` reads borrowed diagnostic data
during the call. Dependent libraries may rely on these contracts within their preconditions.

In `Stopwatch` the actual effect of `FB_init`/`FB_exit` was clarified. Observation of `Stopwatch` during online change,
`Unknown`/`Invalid` and terminal OOM remain separate checks. The ERROR format was agreed: external diagnostics and
the primary cause have separate budgets on truncation. A general audit of all allocations is outside this step.
This pass adds no new conclusions about the TwinCAT runtime. The current baseline is 396 successful tests per the
owner.

Updated **2026-11-19**. This is a summary of the current contracts of the `TwinCAT_OpenFramework_Core` library.
Implementation details are described beside the declarations in the code.

<a id="type-class-try-parse-and-rename-2026-12-26"></a>

## 2026-12-26. `TryParse` and rename of `GenericTypeClassConvertor` to `GenericTypeClasses`

With owner approval:

- Added `SystemAnyTypes.TryParse(typeName : STRING) : BOOL` with outputs `typeClass : __SYSTEM.TYPE_CLASS` and
  `size : UDINT`. Matches elementary IEC names case-insensitively (`STRING(n)`/`WSTRING(n)` include the terminator,
  capacity capped at `1073741809` so the byte size fits in `DINT`). Does not throw or allocate; resets outputs to
  `TYPE_NONE` / `0` on `FALSE`.
- Added `GenericTypeClasses.TryParse(typeName : STRING) : BOOL` with outputs `genericTypeClass : GENERIC_TYPE_CLASS`
  and `size : UDINT`. Matches `GENERIC_TYPE_CLASS` names case-insensitively (except `UNSPECIFIED`, `USER_DEFINED` and
  `OBJECT`), including `POINTER_TO` (`SIZEOF(PVOID)`), bare `STRING_8` (`SIZEOF(STRING)`), bare `STRING_16`
  (`SIZEOF(WSTRING)`), `STRING_8(n)` and `STRING_16(n)`; unrecognized names fall back to `SystemAnyTypes.TryParse` and
  `TryGetGenericTypeClassBySystemTypeClass` for elementary IEC aliases (resets outputs to `UNSPECIFIED` / `0` on
  `FALSE`).
- Renamed `GenericTypeClassConvertor` to `GenericTypeClasses` (preserving object GUID
  `{3926d7cc-d133-4c1c-820a-65e2a022d573}`).

Compatibility (breaking change): external callers must rename `TOF_Core.GenericTypeClassConvertor` to
`TOF_Core.GenericTypeClasses`.

<a id="read-only-error-copy-to-2026-12-25"></a>

## 2026-12-25. `READ_ONLY_ERROR.CopyTo`

With owner approval, `METHOD FINAL CopyTo(VAR_IN_OUT destination : ERROR)` was added on `READ_ONLY_ERROR` (so it is
available both on borrowed `REFERENCE TO READ_ONLY_ERROR` views such as `FailError`/`CaughtError` and on `ERROR`).
It validates `__ISVALIDREF(destination)` (raising `ArgumentNotSpecifiedException` with `sourceClassName := 'READ_ONLY_ERROR'`
if invalid) and delegates to `destination.CopyFrom(source := THIS^)` via a typed local reference, preserving atomic
all-field copy, no dynamic allocation, and self-copy support. Callers holding an optional `REFERENCE TO READ_ONLY_ERROR`
must check `__ISVALIDREF` before calling `CopyTo` (or call `destination.CopyFrom` instead).

<a id="string-budget-fit-2026-12-10"></a>

## 2026-12-10. Explicit string budget fitting (FitTo / TryFitTo)

**Owner decision 2026-12-10, implemented.** `Strings` and `WideStrings` receive in-place truncation to an explicit
budget because `ANY_STRING` describes physical capacity while callers such as `READ_ONLY_ERROR.ToString` need a
smaller logical budget that leaves room for other fragments.

| Area | Agreed contract |
| --- | --- |
| `FitTo(targetString, maxChars)`, `TryFitTo(...)` | Shortens the existing text in place. `maxChars` is the result length and includes the marker: bytes for `STRING`, UTF-16 code units for `WSTRING`. Zero empties the target; values above capacity are clamped. Text that already fits is unchanged. |
| Marker | `WideStrings`: U+2026, one code unit. `Strings`: `...` when the budget is at least three bytes, `.` for one or two bytes. A `STRING` cut that splits a valid UTF-8 sequence moves back to the sequence start, so the result can be shorter than the budget. |
| Failures | `FitTo` raises `NotSupportedException` for a mismatched target type and `TargetVariableMemoryOverflowException` for an invalid descriptor. `TryFitTo` catches exceptions and returns `FALSE` without re-raising them; partial modifications are not rolled back. Neither allocates dynamic memory. |
| Shared internals | `InternalThrowIfNotStringTarget` removes the duplicated type check from the throwing append methods, `Join` and `FitTo`. `InternalTruncate` holds the marker and source-copy logic shared by `InternalAppendFit` and `InternalFitTo`. Existing append behavior, including the UTF-8 cut contract, is unchanged. |
| `READ_ONLY_ERROR.ToString` | Replaced the direct `POINTER TO WORD` cut with `WideStrings.TryFitTo(..., topLimit)`; the shared budget and metadata rules are unchanged. |

<a id="logmanager--task-local-api-2026-11-04"></a>

## LogManager — task-local API

- `CurrentTaskLogger` (get/set) and `ExecuteCurrentTaskLogger` replaced the shared `Logger`, `SetTaskLogger` and the
  logger parameters in `TryLog*`; `NonCyclicLogger` is not supported.
- Each cyclic task has an independent standard `AdsLogger` in `_TaskStates[taskIndex].DefaultLogger` and a borrowed
  assignment in `_TaskStates[taskIndex].AssignedLogger`; `0` resets the assignment to the task's standard logger.
- Outside a cyclic task: `CurrentTaskLogger` = `0`, `ExecuteCurrentTaskLogger`/the setter do nothing, `TryLog*` returns
  `FALSE` before reading diagnostics, filters, counters or calling the backend.
- A shared backend is used through `QueuedLogger` with a single cyclic owner task. `LogManager` and `AdsLogger` contain
  no-throw fatal observations in `TryLog*` (prelatched or contained OOM → `FALSE`, the latch is not cleared).

<a id="error-mutation-api-redesign-2026-12-09"></a>

## 2026-12-09. State-level ERROR mutators (Accepted)

With owner approval (without backward compatibility), `TOF_Core.ERROR` was redesigned around whole-state and
layer-oriented operations instead of independent per-field setters:

- **Retained:** `Clear()`, `Fill(severity, topSource, rootSource, topMessage, rootMessage, localTimestamp, utcTimestamp)`,
  `SetSeverity(severity)` (independent field), and `SetTop(topSource, topMessage, localTimestamp, utcTimestamp)`
  (replaces only the outer layer while keeping `Severity`, `RootSource`, and `RootMessage`; empty root fields stay
  empty).
- **Added:**
  - `FillSingle(severity, sourceNamespaceName, sourceClassName, sourcePOUName, message, localTimestamp, utcTimestamp)`
    initializes a new single-layer failure atomically with `Top = Root` for both formatted source and message, and
    explicit timestamps (no hidden clock reads and no default timestamps).
  - `CopyFrom(source : REFERENCE TO READ_ONLY_ERROR)` copies all seven fields atomically without dynamic allocation
    and supports self-copy. Invalid `source` raises `ArgumentNotSpecifiedException` per mandatory-operand rules.
  - `Merge(source : REFERENCE TO READ_ONLY_ERROR)` ignores an empty `source`, copies all fields via `CopyFrom` when
    the target is empty, and replaces only `Top*` and timestamps via `SetTop` (preserving `Severity` and `Root*`)
    when the target is already populated; invalid `source` raises `ArgumentNotSpecifiedException`. Used directly by
    `TOF_Tasks.Task` (`RecordChildError`, `recordExceptionError`, `recordMessageError`), removing `Task.recordError`.
- **Removed:** `SetMessage`, `SetSource`, and `SetTimestamps` (removed directly without `Deprecated` stubs).

Rejected alternatives:

1. **Per-field builder setters** (`SetTopMessage`, `SetRootMessage`, etc.): keeps non-atomic partial construction and
   allows inconsistent intermediate states or omitted timestamps (`EPOCH`).
2. **State-dependent behavior inside `SetMessage`/`SetSource`**: silently altering whether `Root*` is written makes
   ordinary setters unpredictable; layer-merging behavior belongs in the explicit `Merge` operation.
3. **Keeping existing setters and fixing docs only**: leaves `SetMessage`/`SetSource` silently overwriting `Root*`.

Scope: `ERROR.TcPOU`, production callers (`AutomationComponent`, `AutomationRunner`, `AnalogInput`, `Task`,
`StatefulWorkflowObject`, `Workflow`, `TryCatchActivity`, `ParallelActivity`), `ErrorMutationTest`, affected tests in
`Loggers`, `Tasks`, and `Workflow`, and documentation.

<a id="error-public-mutation-api-2026-12-09"></a>

## 2026-12-09. Public ERROR snapshot mutation API

With owner approval, `TOF_Core.ERROR` was extended with orthogonal public mutators so external libraries (such as
`TOF_Tasks.Task`) can construct timestamped snapshots and update outer diagnostics without breaking `READ_ONLY_ERROR`
encapsulation:

- `ERROR.Fill` is public (moved out of `Service methods\`), enabling atomic initialization of all seven snapshot
  fields with `VAR_IN_OUT CONSTANT` message references.
- `ERROR.SetTimestamps(localTimestamp, utcTimestamp)` sets `LocalTimestamp` and `UtcTimestamp` without modifying
  `Severity`, sources, or messages *(superseded and removed in
  [State-level ERROR mutators](#error-mutation-api-redesign-2026-12-09))*.
- `ERROR.SetTop(topSource, topMessage, localTimestamp, utcTimestamp)` updates the outer diagnostic layer while
  preserving `Severity`, `RootSource`, and `RootMessage` (adopted over separate `SetTopSource`/`SetTopMessage`
  setters so outer source, message, and timestamps stay synchronized).
- `IErrorProvider.Error` and `ILogger.TryLogError` (along with their implementations and diagnostic-propagation
  consumers in `Core`, `Loggers`, `Automation`, `Devices.IO`, `Tasks`, and `Tests`) now return/accept
  `REFERENCE TO READ_ONLY_ERROR` instead of `REFERENCE TO ERROR`, enforcing read-only access at compile time.
- `ErrorMutationTest` was added to `ExceptionTestGroup` (`TestGroup<14>`).

<a id="logmanager-reentrancy-protection-2026-12-08"></a>

## 2026-12-08. Per-task re-entry protection in LogManager

With owner approval, `LogManager` owns per-task re-entry protection so loggers (such as `SimpleTextFileLogger`) and
tasks no longer need private bypass loggers (`DiagnosticLogger`):

- Per-task guards (`_TaskStates[taskIndex].InManagerCall` and `_TaskStates[taskIndex].InDefaultLogger` inside
  `_TaskStates : ARRAY [1..System.TASK_COUNT] OF TASK_LOG_STATE`) wrap `ExecuteCurrentTaskLogger` and the
  filter/backend path of `TryLogMessage`, `TryLogError`, and `TryLogException` using exception-safe `__TRY`/`__CATCH`
  cleanup.
- If `ILogFilter.ShouldLog`, `ILogger.TryLog*`, or `ExecuteCurrentTaskLogger` re-enters `LogManager.TryLog*` on the same
  cyclic task, all categories bypass filters, `PassedFilter` counters, and `_TaskStates[taskIndex].AssignedLogger` and
  route directly to `_TaskStates[taskIndex].DefaultLogger` (`AdsLogger`) under
  `_TaskStates[taskIndex].InDefaultLogger`.
- A nested re-entry already inside `_TaskStates[taskIndex].DefaultLogger` (for example from a `GetMessage` override)
  returns `FALSE` immediately without recursing further. A re-entrant `ExecuteCurrentTaskLogger` on the same task
  (when `InManagerCall` or `InDefaultLogger` is set) is ignored.
- `LogManagerReentrancyProbe` and `LogManagerReentrancyTest` were added in `LoggerContractTestGroup`.

## Object and memory

- `Object.ReferenceEquals` — `FINAL`, identity comparison; `Objects.ReferenceEquals` for two `0` returns `TRUE`, for one
  `0` — `FALSE`.
- `IObject`/`Object` provide overridable `Equals(other : IObject) : BOOL` and `GetHashCode() : UDINT` (by default
  identity and address without caching; equal objects must have the same hash).
- `ClassName` (via `VAR_STAT _ClassName := __POUNAME()` in an FB, or `VAR` in a `PROGRAM`) and `NamespaceName` are
  constant during the instance lifetime; the returned references are read-only.
- `ProbeObjectReference` — a diagnostic `__QUERYINTERFACE` attempt with `__TRY/__CATCH` without stack-boundary
  heuristics (`TRUE` does not prove that the source object was not reused).
- `Memory.GetAddressFromInterface` uses `__QUERYPOINTER` (returns `0` for `0`/failure; the address is borrowed).
- `DynamicMemoryManager`:
  - `Clone` explicitly registers the created dynamic exception via `RegisterAutoDisposedObject` after `__NEW` and the
    null guard, before copying the payload; registration transfers exclusive ownership to the manager until
    `CleanupMemory` of the current task.
  - A failed allocation sets the global terminal OOM latch (`RaiseAllocationFailure`); `HasAllocationFailed`
    synchronously observes the latch without clearing it and without raising (used in `Try*`). At the end of every
    task, outside recoverable handlers, `RaiseIfAllocationFailed()` must be called.
  - Auto-disposed objects are released exclusively by explicit `CleanupMemory()` at task-cycle boundaries (or
    `CleanupAllTasksMemory()` during application shutdown with cyclic tasks stopped); there is no fallback cleanup inside
    `RegisterAutoDisposedObject`.
  - The task registry grows geometrically: the initial capacity is `16` slots
    (`{attribute 'hide'} INITIAL_BUFFER_CAPACITY : DWORD := 16`, which replaced the former public constant
    `ALLOCATE_POINTER_COUNT = 10`), then the capacity doubles (`BufferCapacity * 2`) with protection against overflow of
    the `UDINT` size in bytes for `__NEW` and `MEMCPY`, and a transition to `RaiseAllocationFailure()` when expansion
    is impossible.
  - The empty base `FB_exit` is preserved for correct deletion through an `Object` pointer (`__DELETE` through
    `IObject`/`PVOID` does not call `FB_exit`).

## Interfaces, Actions, Events

- `INamed.Name` and `IErrorProvider.Error` are borrowed read-only views (for names `INamed.Name` the agreed capacity
  `WSTRING(80)` applies). `HasError`/`BoundToIO` should not be treated as the general health state of the equipment.
- `ICloneable.Clone` makes a copy (the deep/shallow rules and ownership are defined by the concrete type).
  `GenericValueFactory` must not accept auto-disposed exceptions as ordinary owned clones.
- `IComparable.CompareTo` and `IComparer.Compare` work with `GENERIC_VALUE`; `IEqualityComparer` defines the pair
  `AreEqual`/`GetValueHashCode`.
- `IEnumerable.CreateEnumerator` creates an independent dynamic cursor that the caller explicitly releases via
  `Memory.TryReleaseDynamicObject`. `Current` is empty before the first successful `MoveNext`, after `Reset` and after
  completion; structural mutation of the source during traversal is not supported.
- `IResourceManager`: `StartAcquire`/`StartRelease` start the phases, `Execute` advances them. One caller,
  stable configuration, and the resource is available from successful acquisition until release begins. After an
  exception, the resource state and the possibility to continue are determined by the concrete manager. The
  caller determines the lifecycle consequences according to its own contract.
- **Actions**: `ActionDescriptor` / `requester` / `evaluator` are non-zero and alive; synchronous evaluation without
  mutating the equipment; on `FALSE`, `rejectReason` is filled.
- **Events**: one instance — one event (no `Reset`); synchronous borrowing, `SourceObject` may be `0`; `Handled` and
  `stopPropagation` are independent; delivery does not depend on `Enabled`/`OperationalState`; an exception interrupts
  the route without rolling back effects already performed.

## GENERIC_VALUE and typical operations

- `GENERIC_VALUE` is an FB descriptor (`Address`, `Size`, `TypeClass : GENERIC_TYPE_CLASS`, `IsMemoryOwner`, `IsNull`).
  Bitwise copying copies the metadata, not the payload.
- `STRING_8` describes IEC `STRING` with 8-bit code units, and `STRING_16` describes IEC `WSTRING` with 16-bit ones.
  The tags describe the representation in memory. The encoding during text conversion is defined by the contract of
  the respective operation. The numeric values of the tags are preserved.
- `Equals` / `GetHashCode` preserve type categories, normalize NaN and signed zero, and delegate `OBJECT` to `IObject`.
- `CompareTo`: all NaNs are equal to each other and precede non-NaN values; mixed integer/REAL/LREAL are compared
  exactly via `compareIntegerToReal`; full strings are compared without the 255-character limit; `OBJECT` requires
  `IComparable`.
- `IsConvertibleTo` checks only the static support of the `TypeClass` pair without reading the payload or guaranteeing
  range/lifetime.

## System

- `System.GetCurrentTaskIndex` is public; `TASK_COUNT` is defined only in `System` based on `_TaskInfo`.
- `TaskSystemState` keeps independent ADS FBs, `SystemDataValid`, cached time/timezone and a cycle counter for each
  cyclic task (`Execute` does not return `BOOL`; outside a cyclic task — defaults/`FALSE`/no-op).
- `GetTaskCycleTime` returns `LTIME#0NS` outside `1..TASK_COUNT` without `ERROR` or a heap exception; the period
  multiplication is widened to `ULINT`.

## Configuration serialization (Utilities/Configuration)

- A single contract `IConfigurationSerializable` (`Serialize(writer)` / `Deserialize(reader, node, context)`) together
  with `IConfigurationDeserializationContext`, `IConfigurationReader`, `IConfigurationWriter`, `CONFIGURATION_NODE` and
  `CONFIGURATION_VALUE_TYPE` (25 elementary IEC 61131-3 types).
- On 2026-11-04 the owner approved leaving `AutomaticJsonSerializer` without the `no_assign` attribute. The current
  requirements for using an instance are described beside the declaration.

<a id="fb-assignment-2026-11-29"></a>

## 2026-11-29. Copying FBs that own a buffer or reference their own fields

The owner approved `no_assign` in chat for `StringBuilder`, `WideStringBuilder`, `JUnitXmlReporter`,
`StaticRangeAnalogValueConverter` and `DynamicRangeAnalogValueConverter`. Assigning an FB value
must be a compilation error. The considered `no_assign_warning` leaves the dangerous operation available,
so it was rejected for these types. Normal usage involves separate initialization of
instances and borrowing a live instance through a reference or an interface.

Both builders release their own buffer. `JUnitXmlReporter` contains a `StringBuilder`, so
a bitwise copy of the reporter also duplicates the right to release the buffer. The static converter references
four own limit fields, and the dynamic one may reference its own zero values. Assigning an FB
copies these references without rebinding. The contracts are described beside the declarations.

All 15 concrete descendants of `TestRunner` in Tests and HowTo already have their own `no_assign`.
For external descendants, the current contract of the base type prohibiting bitwise copying applies.
Compiler behavior for direct assignments, `ThrowingTestReporter` and nested FBs remains an open check.

## The `FINAL` policy

- `FINAL` is fixed on critical descriptor/buffer/cursor/predicate/comparer/policy operations; the `Object` equality
  methods, concrete metadata (`ClassName`, `NamespaceName`, `SelfSize`), lifecycle and exception payload extension
  remain overridable.

## 2026-11-23. Limits of GENERIC_VALUE copying

FromParts, FromDWordReference, CopyTo, TryCopyTo, internalCopyTo, TryChangeValueByAny, TryChangeValueByAnyType and
copyMappedValue were reviewed. This pass covers borrowed live storage and the empty result of the
factory. Ownership of clones, native exceptions and terminal OOM require separate scenarios.

- FromParts returns an empty descriptor before policy handling when the address or size is zero.
  The previous description skipped this condition. The DocGen was refined. In CopiesRepresentation each condition was
  checked with separate input data and across all four result fields.
- CopyTo and TryCopyTo originally passed data to internalCopyTo with MEMMOVE only after checking
  the addresses and size equality.
  The new CopiesRepresentation scenario covers both directions of the size mismatch in TryCopyTo,
  destination retention, DWORD → REAL by bit representation, the same address and partial overlap
  to the right (CopyTo) and to the left (TryCopyTo). The expected bytes are set explicitly.
- For TryChangeValueByAny through copyMappedValue, a smaller source size is allowed. ChangesCompatibleValues
  gained copying of STRING(1) into STRING(4) with checks of the text, the terminator and all bytes after the copied
  area. The two copying APIs have different size requirements, so the scenarios check them separately.

A static review was performed, and the new test was connected to GenericValueTestGroup and the Tests project.
The code of the working operations was not changed at that time. The next separate topic is the lifetime and transfer of
responsibility for Release when copying a descriptor that references owned storage.

Update (2026-12-29): the owner approved removing the private forwarding method internalCopyTo. CopyTo and TryCopyTo
now call MEMMOVE directly after the same address and size checks, retaining the TryCopyTo exception boundary.

## Current Core composition and the pass beyond GENERIC_VALUE

The current .plcproj has 174 Compile Include entries. Distribution: Actions 6, Data 55, EventLogger 1, Events 6,
Exceptions 61, Interfaces 10, Internal 2, Objects 4, Parameters 1, Utilities 27, Version 1.
For comparison, the static audit of 03.11 covered 165 objects. Its conclusions describe that revision.
In this pass the inventory and selected implementations of Actions, Events, ERROR, configuration types,
EventLogger, mathematics, LinearRamp, Stopwatch and the DeadbandHysteresis transitions were checked. A complete
re-review of every method and all callers of the 174 objects was not performed in this pass.

For DeadbandHysteresis, both Restart, Evaluate, ResetValue and HYSTERESIS_MODE were compared.
Equality with the activation threshold enables the state, equality with the reset threshold holds it.
For equal configured thresholds, RestartWithResetValue selects the falling direction.
The new standalone DeadbandHysteresisTest checks both directions, a restart from the active state,
zero width and repeated equality. It is registered in the shared runner and Tests.plcproj.
The semantics were not changed.
For LinearRamp and Stopwatch, the time obtained from native timers is not statically confirmed.

<a id="generic-ownership-2026-11-23"></a>

## 2026-11-23. Ownership of GENERIC_VALUE storage in List and Dictionary

- **Code.** [FromParts](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GenericValueFactory.TcPOU)
  either borrows the address, accepts it with the right to release, or creates a copy. For `OBJECT` the copy is created
  by the concrete `ICloneable`. The owner and lifetime of the result depend on the contract of the concrete `Clone`.
  Copying `GENERIC_VALUE` copies the address and `IsMemoryOwner`. `Release` attempts to free the storage
  according to this flag and resets only this descriptor. `Reset` clears only its fields.
  [GENERIC_VALUE](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GENERIC_VALUE.TcPOU)
- **Agreed and verified against the code.** `List.InsertGeneric` and `List.SetGeneric` and `Dictionary.SetGeneric`
  accept responsibility for owned data after validation, the required search and expansion. Before that,
  responsibility remains with the caller. When replacing with the same suitable address, ownership is retained.
  In the shared allocation of key and value, `Dictionary` keeps the right to release with the key. Redundant local
  descriptors are cleared via `Reset`. Removal releases the removed data, and a duplicate descriptor after compaction
  is cleared without a second release. [List](../../Sources/TwinCAT.OpenFramework.Collections/List/List.TcPOU) ·
  [Dictionary](../../Sources/TwinCAT.OpenFramework.Collections/Dictionary/Dictionary.TcPOU)
- **Code, contract boundary.** `Dictionary.TryGetValueByKey` and `TryGetValueByGenericKey` return a borrowed
  copy that may have `IsMemoryOwner = TRUE`. Such a result must not be released or passed as owned.
  With `releaseKey := TRUE` the key is released after the search. If the dictionary borrows its allocation for the key
  or value, releasing it violates the precondition to keep the borrowed storage alive. In that case a successful
  search may return an address of already freed memory. This is a consequence of violating the current storage-lifetime
  precondition. With the owner's approval, the DocGen for `GENERIC_VALUE`, `Release` and both search methods was
  refined beside the implementations and in `IReadOnlyDictionary`. A rule was added for the right to release,
  `Reset` of the local copy and the `releaseKey` boundary. This is a documentation change of the current contract.
- **TwinCAT.** `ListOwnershipReplacement` and `HashOwnershipAliases` are part of the 368-test run. They
  observe allocation retention on replacement and a single `FB_exit` on cleanup. Physical memory return,
  a repeat after `Reset()` of the runner and terminal OOM cases require separate observations.

<a id="enumeration-2026-11-23"></a>

## 2026-11-23. Collection and string fragment enumeration

**Scope.** `IEnumerable`, `IEnumerator`, all six factories and concrete cursors of Collections, both
string splitters, their factories and `Join`/`TryJoin` consumers, release via `Memory` and registration
of the existing tests. Hardware behavior, external `IEnumerator` implementations and actual heap return were not
exercised.

| Area | Verified contract and code |
| --- | --- |
| `IEnumerable.CreateEnumerator` | Each of the six factories performs the typical `__NEW`, checks the address and hands an independent cursor to the caller. For release, the test calls assign the `IEnumerator` to an `IObject` variable and call `Memory.TryReleaseDynamicObject`. After a cleanup failure, the old address must not be reused. |
| `IEnumerator.Current` | Valid only after a successful `MoveNext` with a live, unmodified source. `List`, `Queue`, `Stack`, `UniqueDataSet` copy the descriptor and borrow the element data. `ByteList` returns the address of the byte inside the cursor. `Dictionary` returns the address of the pair inside the cursor, and the nested descriptors borrow the entry data. Copying the descriptor does not extend the lifetime of these addresses. |
| `MoveNext`, `Reset`, configuration | The six cursors check the source before `MoveNext` and `Current`; before `Reset` the index stops at the end of the unchanged collection. `Reset` returns the cursor to before the start and does not touch the collection. `FB_init` only stores the reference. |
| `StringSplittingEnumerator`, `WideStringSplittingEnumerator` | The factories return an initialized FB without allocating the fragment. The source string is borrowed. The fragment belongs to the cursor, and its `MoveNext`, `Reset` or `FB_exit` releases it. `Join` and `TryJoin` borrow and advance the cursor, read `Current` within an iteration and do not take over cleanup. |

**Confirmed test gap.** [AllCursorContracts](../../Sources/TwinCAT.OpenFramework.Tests/Tests/Collections/Contract/CollectionsContractTestFixture.TcPOU)
checks the count, independence, empty state and completion for all six containers, but the common
`checkCursor` check requires only a non-zero result from `Current`. Substituting the first entry for the data on
every `Current` would pass this part. For `ByteList` there is a separate check of the actual bytes, for `Stack` —
a separate `StackIndexedAccessAndEnumerationTest`. For `List` and `Queue`, independent expected sequences are
appropriate; for `Dictionary` and `UniqueDataSet`, a check of the contents independent of order.
`MissingCursorSources` covers a null source, and `FixtureCleanupAfterException` — retention of the cursor owner
after an exception and a release attempt that preserves the source. The string `Join` and `Split` suites check the
data and call `Reset` in cleanup.

**Fixed 2026-11-24.** In [Strings](../../Sources/TwinCAT.OpenFramework.Core/Data/Strings/Strings.TcPOU) and
[WideStrings](../../Sources/TwinCAT.OpenFramework.Core/Data/Strings/WideStrings.TcPOU) the public `Join`
rejects `sourceEnumerator = 0` before writing. Now `InternalJoin` also checks the interface before clearing the target.
`TryJoin` returns `FALSE` and leaves the target as it was. Scenarios for both string types were added to the existing
tests. `AllCursorContracts` now checks the value sequence of `List` and `Queue`, two `UniqueDataSet` elements
without dependence on order, and two key–value pairs of `Dictionary`. For `Dictionary` it also checks the type
and size of the descriptor before reading it. The existing cursor ownership in the fixture was used.

**Open checks.** Physical memory release, online change, third-party cursors and terminal OOM require their own checks.

<a id="core-system-time-2026-11-23"></a>

## 2026-11-23. System time readiness and Stopwatch

- **Owner decision 2026-11-24, implemented.** `TaskSystemState.Execute` accepts only Standard and Daylight after a
  completed successful ADS request. Unknown, Invalid or an ADS error keep the start of the roots blocked and form a new
  request edge. For diagnostics, `System.SystemTimeZoneId` and `System.SystemTimeZoneAdsErrorId` from the current task
  are available. After a valid local time and the first UTC calculation, readiness is fixed until reinitialization.
  Checking the machine's geographic time zone is not part of the contract.
- **Stopwatch.** Before the transfer, the active instance keeps the last reading and a request to resume. After
  copying, `FB_reinit` resumes the measurement in the previous direction and memory mode. A stopped instance remains
  stopped. The transfer interval is excluded. A normal exit keeps the reading without a start request. For the first
  update from the old code, the old `FB_exit` does not yet record the new flag.
- **Open boundaries.** External ADS responses and instance transfer require separate checks.

<a id="core-equality-2026-11-23"></a>

## 2026-11-23. Equality, hashing and ordering

- **Code.** `GENERIC_VALUE.Equals` compares integers of different width and signedness by value. For `REAL` and `LREAL`,
  `Equals` and `GetHashCode` use a shared canonical representation, where all NaNs and both signs of zero
  form the respective equality classes. For `OBJECT` the descriptor delegates equality and hash to the respective FB.
  The introductory `GENERIC_VALUE` DocGen is now consistent with the detailed method descriptions, since the statement
  about preserving all categories was too broad. [GENERIC_VALUE](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GENERIC_VALUE.TcPOU)
- **Code.** `Dictionary` and `UniqueDataSet` first compare the cached hash, then apply `Equals`
  with the same `IEqualityComparer`. An equal hash alone does not establish equality. `CompareTo` and
  `IComparer` serve ordering. For example, integer and real `1` may have the same position in sorting,
  but remain different keys in the built-in search. Typed `RealComparer`, `LRealComparer`,
  `StringComparer` and `ObjectComparer` have their own representation preconditions; they are not
  `IEqualityComparer` strategies. [IEqualityComparer](../../Sources/TwinCAT.OpenFramework.Core/Interfaces/Comparison/IEqualityComparer.TcIO) ·
  [IComparer](../../Sources/TwinCAT.OpenFramework.Core/Interfaces/Comparison/IComparer.TcIO)
- **TwinCAT and coverage.** `HashEqualityRepresentations` in the 368-test run checks `Dictionary` and
  `UniqueDataSet` with equal signed/unsigned integers, `REAL +0`/`LREAL -0`, NaNs of different widths and an empty
  descriptor. This is an integration check of equality and hash matching. `GenericNaNOrderingTest` and
  `GenericMixedNumericPrecisionTest` check the general `CompareTo`. Direct coverage of the `Comparison` catalog
  remains in its library's queue.
  [CollectionsContractTestFixture](../../Sources/TwinCAT.OpenFramework.Tests/Tests/Collections/Contract/CollectionsContractTestFixture.TcPOU) ·
  [Open Comparison questions](../../BACKLOG.md#4-comparison-workflow-filesystem-and-multitask-logging)

<a id="comparison-string-comparers-2026-12-24"></a>

## 2026-12-24. Shared capacity-bounded `TOF_Comparison.StringComparers` catalogue

- **Code.** Added `PROGRAM StringComparers` alongside `StandardComparers` with 7 stateless, zero-allocation,
  capacity-bounded string comparers that each implement **both** `TOF_Core.IComparer` and
  `TOF_Core.IEqualityComparer`: `Ordinal`, `AsciiCaseInsensitive`, `WStringOrdinal`,
  `WStringAsciiCaseInsensitive`, `Natural`, `TrimmedOrdinal`, and `TrimmedAsciiCaseInsensitive`. Existing
  `StandardComparers.StringComparer` and `StandardComparers.WStringComparer` remain unchanged for compatibility.
  [StringComparers](../../Sources/TwinCAT.OpenFramework.Comparison/Comparers/StringComparers.TcPOU)
- **Contract.** Core (`TOF_Core.Strings` and `TOF_Core.WideStrings`) owns the reusable primitives
  `GetBoundedLength`, `IsAsciiDigit`, `IsAsciiWhiteSpace` (`Strings`), `FoldAsciiByte` (`Strings`), and
  `FoldAsciiWord` (`WideStrings`), bounding reads by descriptor `Size` and the first NUL code unit (supporting
  >255 chars; ignoring odd trailing byte for `STRING_16`). `Internal/StringComparisonHelpers` keeps only
  slice/natural/trim-bounds/hash routines and delegates character/length primitives to `Core`.
  `StringComparers` delegates `IsNull` descriptors (`UNSPECIFIED`, `Address = 0`, or `Size = 0`) and mismatched
  `TypeClass` operands to `GENERIC_VALUE` across `Compare`, `AreEqual`, and `GetValueHashCode` (so `null` stays
  distinct from `''` and hashes to `0`), matching `GenericValueFactory.FromParts`. Non-null empty strings hash
  to the empty FNV-1a offset basis (`2166136261`), and whitespace-only `STRING_8` text in `Trimmed*` trims to
  `''` (still distinct from `IsNull`). Both `GENERIC_VALUE.GetHashCode` and `StringComparers`
  hash content code units **excluding** the terminating NUL using masked 64-bit FNV-1a folded to `UDINT`, with
  endian-independent low/high byte feed for `STRING_16`, so non-null `STRING_8` and `STRING_16` hashes match.
  `Natural` is case-sensitive, compares ASCII digit runs without `ULINT` overflow (significant-digit count,
  then significant digits), and breaks ties by total digit-run length (`"Item1" < "Item01" < "Item2" < "Item10"`),
  keeping `Compare = 0` equivalent to byte equality and matching raw-byte hashing.
  `Trimmed*` strips the exact ASCII whitespace set used by `TOF_Core.Strings.IsAsciiWhiteSpace` /
  `IsNullOrWhiteSpace` (`16#20`, `16#09`, `16#0A`, `16#0B`, `16#0C`, `16#0D`). Cross-encoding
  (`STRING_8` ↔ `STRING_16`) and full Unicode case folding remain outside scope.

<a id="core-configuration-2026-11-23"></a>

## 2026-11-23. Core contracts at the JSON configuration and Workflow boundary

**Scope.** Eight `Core/Utilities/Configuration` objects, the `JsonConfigurationReader` and
`JsonConfigurationWriter` implementations for the respective calls, the `JsonDatatypes` mapping, `WorkflowLoader.Load`,
`ReadElement`, `ResolveWorkflowLoader` and element registration by owner. The general JSON revision and
verification of each serialized Workflow activity remain in their respective passes.

- **Code.** `CONFIGURATION_NODE` is a borrowed handle of the current document. `ConfigurationNodes.EMPTY_NODE`
  has `Handle = 0`. `IConfigurationReader.FindField` gives an empty handle for a missing field, while `GetField`,
  `GetItem` and `ReadValue` raise diagnostics for an inadmissible form, a missing value or a mismatched
  buffer. Reader diagnostics are part of the JSON adapter. `ConfigurationValueTypes.IsValidSize` sets the widths
  of all 25 types for the reader and writer through the shared `JsonDatatypes`.
  [Core Configuration](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Configuration)
- **Code, contract boundary.** [JsonConfigurationReader.IsPresent](../../Sources/TwinCAT.OpenFramework.JSON/Configuration/JsonConfigurationReader.TcPOU)
  checks only `Handle <> 0`. After a new `Parse`, the old non-zero handle may still pass `IsPresent`,
  although by contract its lifetime has already ended. `FindField` promises no exception for correct
  use; direct native calls are made without `__CATCH`, and there is no check of the handle lifetime or
  ownership in the format. The recommendation for the next JSON DocGen pass is to describe
  `IsPresent` explicitly as a check for an empty handle within the same active document. The contract already
  forbids the use of expired handles, so no new behavior is needed here.
- **Code.** `IConfigurationWriter` receives live buffers for the duration of the call; the serializer manages the
  fields, and the caller — the external object, correct nesting and the document lifetime.
  `JsonConfigurationWriter.Serialize` clears the target and starts a new document before calling the source.
  `IConfigurationDeserializationContext` is generally optional. Workflow types with children and dependencies check
  `IWorkflowLoader` via `__QUERYINTERFACE`. `ReadElement` creates an element with registration in the workflow before
  `Deserialize`. On failure, `Load` clears the borrowed state and attempts to release the partial workflow; on
  success it passes the ready workflow to the caller.
  [WorkflowLoader](../../Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowLoader.TcPOU)
- **TwinCAT.** `JsonConfigurationReaderTest`, `JsonConfigurationWriterTest` and `JsonConfigurationRoundTripTest`
  are part of the 368-test run. They check missing fields, node forms, buffer errors and round-trip
  transfer of types. Coverage of the actual release of a partial native graph and arbitrary third-party contexts
  was not separately established by this run.

<a id="core-logging-2026-11-23"></a>

## 2026-11-23. Diagnostics route and terminal OOM after a callback

- **Code.** `LogManager` selects the backend of the current task, synchronizes the counters in short critical
  sections and calls the shared filter and backend outside the lock. `AdsLogger` limits the ADS argument to
  253 bytes together with the number prefix. `QueuedLogger` copies the text into the queue and calls the backend in
  its task. Successful enqueueing means admission, while the final delivery attempt is accounted separately.
  [LogManager](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/LogManager.TcPOU) ·
  [AdsLogger](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/AdsLogger.TcPOU) ·
  [QueuedLogger](../../Sources/TwinCAT.OpenFramework.Loggers/QueuedLogger/QueuedLogger.TcPOU)
- **Confirmed discrepancy with LOG26-02.** In the three `LogManager.TryLog*` methods the latch is checked on entry and
  after the backend. If `ILogFilter.ShouldLog` catches terminal OOM and returns `TRUE`, the facade increments
  `PassedFilter` and calls the selected backend, and only then returns `FALSE`. In `TryLogException` the `ClassName`
  getter can similarly leave the latch set before entering the filter. The old LOG26-02 report described the checks
  after the callback as completed. The current code does not contain them.
- **Fixed 2026-11-24.** In `TryLogException` the latch is checked immediately after obtaining the metadata,
  and in all three methods — after the filter call, before the `PassedFilter` counters and the backend. Already
  performed `Total` increments are preserved. The `FALSE` result and raising the exception at the task boundary
  match the current contract.
- **TwinCAT.** The 368 run covers the existing local routes, rejection and queue delivery. The `Finished` line
  confirms a single ADS delivery for this message. It does not establish correct multi-task interleaving,
  UTF-8 on all outputs or callback behavior under terminal OOM.

The lifetime of `IReadOnlyException`, the `ERROR` snapshot and the replacement of the native wrapper after a callback
are considered separately. [exceptions-status.md](Exceptions.md#error-snapshot-2026-11-24)

<a id="dmm-aggregate-growth-2026-11-26"></a>

## 2026-11-26. Buffer growth optimization in DynamicMemoryManager and AggregateException

- **DynamicMemoryManager.** In `cooperativeCleanupMemory` the `Tc2_System.F_GetTaskInfo()` call and the stack copy of
  `PlcTaskSystemInfo` were eliminated; `CycleCount` is read directly from
  `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount`. Linear growth of the registry buffer by `+10` was
  replaced by an initial capacity of `16` slots (`{attribute 'hide'} INITIAL_BUFFER_CAPACITY : DWORD := 16`) and
  subsequent doubling of the capacity (`BufferCapacity * 2`) limited relative to the maximum `UDINT` byte size for
  `__NEW` and `MEMCPY`. The behavior of `CleanupMemory(releaseBuffer := FALSE/TRUE)`, ignoring repeated registration
  of the same object, `MissedCleanupCount` and `RaiseIfAllocationFailed` is preserved unchanged.
- **AggregateException.** A private field `_InnerExceptionCapacity : UINT` and the constant
  `INITIAL_INNER_EXCEPTION_CAPACITY : UINT := 4` were added. Instead of reallocation by `+1` on every
  `AddInnerException`, the `_InnerExceptions` array grows in the sequence `4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255`
  (limited by `MAX_INNER_EXCEPTION_COUNT = 255`). `Clear()` resets `_InnerExceptionCapacity := 0` when releasing the
  array, and `CopyFields` reserves capacity for the source elements in advance.
- **Test coverage.** `DynamicMemoryRegistryGrowthTest` (`RegistryGrowthAndReuse`) was added to
  `ObjectLifetimeTestGroup` (now 5 scenarios): it checks the start from a released buffer, registration of
  35 dynamic `ObjectExitProbe` objects across the `16` and `32` thresholds, ignoring duplicates before and
  after reallocations, a single `FB_exit` at the cycle boundary, a repeated cycle with 20 objects on the already
  expanded buffer, and the unchanged `MissedCleanupCount`. `AggregateExceptionGrowthTest` (`AggregateBufferGrowth`)
  was added to `ExceptionTestGroup` (now 13 scenarios): it checks direct addition and flattening of 35 causes across the
  `4 -> 8 -> 16 -> 32 -> 64` thresholds, order retention, cloning with prior reservation, `Clear()` and refilling
  after `Clear()`.
- *(Superseded for `AggregateException` on 2027-01-02: see
  [Exceptions.md](Exceptions.md#aggregate-fixed-capacity-array-2027-01-02) for the migration to a fixed-capacity
  embedded array sized by `Parameters.AGGREGATE_EXCEPTION_MAX_INNER_EXCEPTION_COUNT` and recoverable
  `StaticCollectionFullException` on overflow. Superseded for `DynamicMemoryManager` fallback cleanup and diagnostics
  on 2027-01-02: see [#dmm-remove-cooperative-cleanup-2027-01-02](#dmm-remove-cooperative-cleanup-2027-01-02) for
  the removal of `cooperativeCleanupMemory`, `MissedCleanupCount`, and `LastSystemTaskCycleCount`.)*

<a id="configuration-type-name-constants-2026-12-15"></a>

## 2026-12-15. Shared configuration type-name constants and JSON error codes

The owner approved shared documented constants in `TOF_Core.ConfigurationValueTypes` for the configuration
type-name syntax: `STRING_TYPE_PREFIX`, `WSTRING_TYPE_PREFIX`, `TYPE_NAME_SUFFIX`,
`STRING_TYPE_PREFIX_LENGTH` and `WSTRING_TYPE_PREFIX_LENGTH`. `IsValidSize` uses `SIZEOF` for fixed-width
types and `Strings.CHAR_SIZE` / `WideStrings.CHAR_SIZE` for strings. Workflow and JSON use the shared
prefix/suffix constants; `WorkflowConfiguration.MAX_STRING_CAPACITY` replaces the parser limit literal and
the parser uses local ASCII digit constants. JSON reader and writer share `TOF_JSON.JsonErrorCodes`
(`INVALID_ARGUMENT`, `UNSPECIFIED_FAILURE`); the reader converts `INVALID_ARGUMENT` to `UDINT` for
`ThrowStandard`. Values and behavior are unchanged.

<a id="strings-find-first-last-2026-12-18"></a>

## 2026-12-18. Positional substring search (FindFirst / FindLast)

**Owner decision 2026-12-18, implemented.** Without backward compatibility for the former `Find` method,
`Strings` and `WideStrings` replace `Find` with `FindFirst` and `FindLast` under the `Find\` POU folder:

- **`FindFirst(stringToSearchIn, stringToFind, startPosition := 1, position =>) : BOOL`:** performs an exact,
  case-sensitive code-unit search (`BYTE` for `STRING`, `WORD` for `WSTRING`) without dynamic allocation or
  exceptions. Resets `position := 0` on entry and returns the absolute 1-based position relative to the start of
  `stringToSearchIn` (or `0` on `FALSE`). `startPosition = 0` returns `FALSE`; an empty `stringToFind` matches at
  `startPosition` when `1 <= startPosition <= sourceLength + 1` (checked without `UDINT` overflow via
  `startOffset := startPosition - 1` and `startOffset <= sourceLength`); nonempty `stringToFind` delegates to
  `InternalFind` on the remaining slice and adds `startOffset`.
- **`FindLast(stringToSearchIn, stringToFind, position =>) : BOOL`:** performs an exact, case-sensitive reverse
  search across the entire string without a `startPosition` parameter, dynamic allocation, or exceptions. Resets
  `position := 0` on entry; an empty `stringToFind` matches at `sourceLength + 1` (`1` for an empty source);
  nonempty `stringToFind` scans backward via `candidateOffset := lastOffset - i` (`i := 0 TO lastOffset`) with
  `Tc2_System.MEMCMP` so unsigned indices never underflow.
- **Internal callers:** `InternalFind` keeps its existing contract (nonempty search only, serving `FindFirst`,
  `InternalReplaceInSource`, and `*SplittingEnumerator.MoveNext`); `Contains` delegates to `FindFirst`.

Rejected and deferred alternatives:

1. **`FindFromStart` / `FindFromEnd`:** rejected because the names describe traversal mechanics rather than the
   matched occurrence.
2. **Separate `FindFrom`:** rejected in favor of `startPosition : UDINT := 1` on `FindFirst`.
3. **Positional parameter on `FindLast` with `0 = entire string`:** rejected due to the infinite-loop trap when
   stepping `position - 1` after a match at position `1` (`1 - 1 = 0`).
4. **Windowed `FindFirstInRange` / `FindLastInRange`:** deferred until a concrete zero-copy windowed parser
   consumer requires it.

Scope: `Strings.TcPOU`, `WideStrings.TcPOU`, `StringAppendTest.TcPOU`, `AutomationComponentTestFixture.TcPOU`,
`StringFindTest.TcPOU`, `WideStringFindTest.TcPOU`, `StringsTestGroup.TcPOU`, `WideStringsTestGroup.TcPOU`,
`TwinCAT_OpenFramework_Tests.plcproj`, and `Guides/ChoosingAPIs.md`.

<a id="eventlogger-messages-alarms-2026-12-19"></a>

## 2026-12-19. EventLoggerMessage refresh, EventLoggerAlarm, and AlarmGroup<N>

**Owner decision 2026-12-19, implemented.** `TOF_Core.EventLoggerMessage` had no call sites or subclasses in the
repository, so it was replaced directly without keeping the obsolete `ABSTRACT` / mandatory `jsonData` API, and
split together with the new HMI-independent ISA-18.2 operator alarm primitive into symmetric `EventLogger\Message\`
and `EventLogger\Alarm\` hierarchies with non-overlapping configuration lifecycles:

| Type | Agreed contract |
| --- | --- |
| `IEventLoggerMessage`, `EventLoggerMessage` | Role interface (`EXTENDS IObject`) and `ABSTRACT`, `no_assign` base FB (no `FB_init`, no `_ClassName`) wrapping `Tc3_EventLogger.FB_TcMessage` for one owner task. Exposes `Configured`, lazy creation, `PrepareArguments`/`ClearArguments`, optional non-blank `SetJsonAttribute`, `Send`, `Release`, and `Try*` variants. Before configuration (`Configured = FALSE`), `Send`/`PrepareArguments`/`SetJsonAttribute` throw `InvalidStateException` (`Try*` return `FALSE`); `ClearArguments`/`Release` remain safe no-ops when not created. Concrete descendants declare `_ClassName` in `VAR_STAT` and implement `ClassName` and `SelfSize`. |
| `FixedEventLoggerMessage`, `ConfigurableEventLoggerMessage` | `FixedEventLoggerMessage` accepts only `eventEntry` in `FB_init` (no `sourceName`, no reconfiguration methods; `Configured = TRUE` from construction). `ConfigurableEventLoggerMessage` omits `FB_init` (usable in `ARRAY [...]` and deferred/dynamic init) and provides holistic `Configure`/`TryConfigure` with optional `sourceName`, `sourceId`, and `sourceGuid : REFERENCE TO Global.GUID := 0` (preserving initial `_SourceInfo` symbol path on first call, resetting `_SourceInfo` to defaults on reconfiguration; updated 2026-12-20 to remove `SetSourceGuid`/`TrySetSourceGuid`). |
| `IAlarm`, `EventLoggerAlarm` | Role interface (`EXTENDS IObject`) and `ABSTRACT`, `no_assign` base FB (no `FB_init`, no `_ClassName`) wrapping `Tc3_EventLogger.FB_TcAlarm` with idempotent ISA-18.2 transitions (`Raise`, `Clear`, `Confirm`, `SetCondition`, and `Try*`). Fail-fast `InvalidStateException` (or `FALSE` in `Try*`) when `Configured = FALSE`, including `SetCondition(active := FALSE)`. `FB_exit(bInCopyCode := TRUE)` marks `_ReattachAfterOnlineChange` and releases the handle; `FB_reinit` reattaches via `FB_TcEventLogger.GetAlarmEx` with a `CreateEx` fallback. Manual `Release` rejects active/unconfirmed alarms (`InvalidStateException` / `FALSE` in `TryRelease`). |
| `FixedEventLoggerAlarm`, `ConfigurableEventLoggerAlarm` | `FixedEventLoggerAlarm` accepts only `eventEntry` and `withConfirmation` in `FB_init` (no `sourceName`, no reconfiguration methods). `ConfigurableEventLoggerAlarm` omits `FB_init` and provides holistic `Configure`/`TryConfigure` with optional `sourceName`, `sourceId`, and `sourceGuid : REFERENCE TO Global.GUID := 0` (reattaching if needed and rejecting active/unconfirmed alarms without mutating fields; updated 2026-12-20 to remove `SetSourceGuid`/`TrySetSourceGuid`). Both register transparently in `AlarmGroup<ALARM_CAPACITY>` via `IAlarm`. |
| `IAlarmGroup`, `AlarmGroup<ALARM_CAPACITY>` | Fixed-capacity, `no_assign` aggregator of borrowed `IAlarm` instances with no dynamic allocation and safe `ALARM_CAPACITY = 0` support. Defaults enforce strict two-step ISA-18.2 reset interlocking (`MinimumBlockingSeverity = Error`, `RequireConfirmationBeforeReset = TRUE`); single-step mode is enabled via `RequireConfirmationBeforeReset := FALSE`. `TryConfirmAll`/`TryClearAll` continue past non-OOM `FALSE` slot results and stop immediately on terminal OOM. `ClearRegistrations` only drops references. |
| `EventEntry` and `FINAL` policy | `EventEntry` (`IEventLoggerMessage`, `EventLoggerMessage`, `EventLoggerAlarm`) returns `REFERENCE TO Global.TcEventEntry` via `REF= _EventEntry` as a borrowed read-only live view (ST does not enforce read-only; callers must not mutate it). `SourceName`, `SourceGuid`, and `SourceId` remain by value because `FB_TcSourceInfo` exposes them as properties, not fields. Invariant-bearing properties and public/protected methods on `EventLoggerMessage`, `EventLoggerAlarm`, `Configurable*`, and `AlarmGroup<N>` are `FINAL`; `ClassName`, `NamespaceName`, `SelfSize`, `FB_init`, `FB_exit`, `FB_reinit`, and interface declarations remain non-`FINAL`. |
| `_SourceInfo` visibility | Per Beckhoff Infosys documentation, `{attribute 'hide'}` on `FB_TcSourceInfo` can prevent generation of the default symbol path; the owner chose to omit `{attribute 'hide'}` on `_SourceInfo` in both `EventLoggerMessage` and `EventLoggerAlarm`. |

Deferred and rejected alternatives:

1. **Keeping `EventLoggerMessage` abstract with mandatory `STRING(1000)` JSON:** rejected because it forced
   boilerplate subclasses for every event and blocked structured `I_TcArguments` usage without JSON.
2. **Duplicating `eventEntry`/`withConfirmation`/`sourceName` in both `FB_init` and `Configure*` on one FB:**
   rejected in favor of separate `Fixed*` (constructor-only, no `sourceName`) and `Configurable*` (no `FB_init`,
   array-friendly, single holistic `Configure`/`TryConfigure`) concrete classes over
   `ABSTRACT` bases.
3. **Coupling alarm acknowledgment to a specific HMI (`.TcVIS`, TE2000, or OPC UA):** rejected in favor of
   programmatic PLC-level state and group confirmation over `Tc3_EventLogger`.
4. **Listener base (`FB_ListenerBase2`) for `.TcVIS` alarm tables:** deferred as a separate future task.

5. **Separate `SetSourceGuid`/`TrySetSourceGuid` or four independent setters (2026-12-20):** superseded by a
   single `Configure`/`TryConfigure` accepting `sourceGuid : REFERENCE TO Global.GUID := 0` (copied by value when
   valid, not retained). Splitting into four setters would break atomicity, force call-order preconditions after
   `Configure`, prevent per-field reset on `FB_TcSourceInfo`, and quadruple the public/protected API surface.

Scope: `Sources/TwinCAT.OpenFramework.Core/EventLogger/Message/*`,
`Sources/TwinCAT.OpenFramework.Core/EventLogger/Alarms/*`, `TwinCAT_OpenFramework_Core.plcproj`,
`Sources/TwinCAT.OpenFramework.Tests/Tests/Core/*` (`TypedEventLoggerMessageProbe`, `EventLoggerMessageTest`,
`EventLoggerAlarmTest`, `MockAlarmProbe`, `AlarmGroupTest`, `EventLoggerAlarmTestGroup`),
`JsonConfigurationTestRunner.TcPOU`, `TwinCAT_OpenFramework_Tests.plcproj`,
`Guides/JsonAndEventLoggerOwnership.md`, `Guides/ChoosingAPIs.md`, `Docs/ARCHITECTURE.md`,
`TECHNICAL_DESCRIPTION.md`, `AgentRules/DESIGN.md`, and this record.

<a id="alarm-group-fixed-configurable-split-2026-12-20"></a>

## 2026-12-20. AlarmGroup split into AlarmGroup, FixedAlarmGroup<N>, and ConfigurableAlarmGroup<N>

**Owner decision 2026-12-20, implemented (base renamed from `AbstractAlarmGroup` to `AlarmGroup` on 2026-12-27).** Because `AlarmGroup` had not yet been released, the owner replaced
`AlarmGroup<ALARM_CAPACITY>` directly with a symmetric `Fixed*` / `Configurable*` hierarchy over a shared
`AlarmGroup` base and split mutation out of `IAlarmGroup`:

- **`IAlarmGroup` / `IConfigurableAlarmGroup`:** `IAlarmGroup` (`EXTENDS IObject`) is restricted to status
  observation, ISA-18.2 reset interlocking (`MinimumBlockingSeverity`, `RequireConfirmationBeforeReset`,
  `HasResetBlockingAlarms`, `CanResetEquipment`), slot lookup, and bulk `ConfirmAll`/`ClearAll` (`Try*`) so
  exposing a component's alarm group prevents external callers from mutating registrations.
  `IConfigurableAlarmGroup` (`EXTENDS IAlarmGroup`) adds `Capacity`, `AddAlarm`, `TryAddAlarm`, and
  `ClearRegistrations`.
- **`AlarmGroup` (`ABSTRACT`, non-generic, no `FB_init`):** owns the shared ISA-18.2 interlocking,
  counts, severity aggregation, and bulk `ConfirmAll`/`ClearAll` implementation via `Count` (`ABSTRACT`) and
  `PROTECTED ABSTRACT` `HasAlarmStorage`/`GetAlarmSlot`. Public/protected invariant members are `FINAL`;
  concrete descendants declare `_ClassName` in `VAR_STAT` and implement `ClassName` and `SelfSize` (plus
  `NamespaceName` when declared outside `TOF_Core`).
- **`FixedAlarmGroup<ALARM_COUNT>` (`ABSTRACT`):** declares `VAR_GENERIC CONSTANT ALARM_COUNT : INT_LENGTH := 0`
  and `PROTECTED PROPERTY ABSTRACT Alarms : REFERENCE TO ARRAY [0..ALARM_COUNT - 1] OF IAlarm` for concrete
  alarm-catalog FBs that own their alarms (`ALARM_COUNT = 0` supported). When `ALARM_COUNT > 0` and `Alarms`
  is missing, throws, or contains a null slot, `HasResetBlockingAlarms` fails closed (`TRUE`, so
  `CanResetEquipment` is `FALSE`), `GetAlarm`/`ConfirmAll`/`ClearAll` raise `DataMemberNotSpecifiedException`,
  and `Try*` methods return `FALSE` without crashing. Descendants keep alarm instances and `{attribute 'no_copy'}`
  array storage live (or rebind in `FB_reinit`).
- **`ConfigurableAlarmGroup<ALARM_CAPACITY>` (concrete, `IMPLEMENTS IConfigurableAlarmGroup`):** preserves the
  fixed-capacity runtime registration model (`AddAlarm`, `TryAddAlarm`, `ClearRegistrations`) for local
  components, arrays of `ConfigurableEventLoggerAlarm`, and cross-component aggregates without requiring a new
  FB subclass per group.

Rejected alternatives:

1. **Replacing `AlarmGroup` exclusively with `ABSTRACT FixedAlarmGroup<N>`:** rejected because leaf/composite
   devices already inherit from `AutomationComponent`/`Task` and would each need a separate `.TcPOU` group class,
   and cross-component or array-based alarm aggregation would become awkward.
2. **Keeping registration mutators on `IAlarmGroup`:** rejected because read-only group consumers (e.g., reset
   interlocks or HMI facades) could accidentally call `ClearRegistrations` or mutate fixed groups.

Scope: `Sources/TwinCAT.OpenFramework.Core/EventLogger/Alarms/AlarmGroup/*`,
`TwinCAT_OpenFramework_Core.plcproj`, `Sources/TwinCAT.OpenFramework.Tests/Tests/Core/*` (`AlarmGroupTest`,
`EventLoggerAlarmTest`, `FixedAlarmGroupTest`, `MockEmptyFixedAlarmGroup`, `MockFixedAlarmGroup`,
`EventLoggerAlarmTestGroup`), `TwinCAT_OpenFramework_Tests.plcproj`, `Docs/ARCHITECTURE.md`,
`Guides/ChoosingAPIs.md`, `Guides/JsonAndEventLoggerOwnership.md`, `TECHNICAL_DESCRIPTION.md`, and this record.

<a id="alarm-reset-permission-and-enabled-2026-12-24"></a>

## 2026-12-24. `IAlarmGroup.CheckResetPermission`, unconfigured-slot fail-closed, and `IAlarm.Enabled`

**Owner decision 2026-12-24, implemented.**

- **`IAlarmGroup.CheckResetPermission(blockReason : WSTRING(255)) : BOOL`:** added alongside
  `HasResetBlockingAlarms` and `CanResetEquipment` (kept for Watch/HMI monitoring and simple boolean checks),
  matching the `IResetInterlock.CheckResetPermission` signature for direct forwarding. Backed by a shared
  private `evaluateResetPermission` helper in `AlarmGroup` so the boolean properties skip string
  formatting. Returns `FALSE` with an English diagnostic for missing storage, null slots, unconfigured
  `IEventLoggerAlarm` slots, inspection exceptions (terminal OOM now propagates via
  `RaiseIfAllocationFailed`), or one or more blocking alarms (total count, raised/unconfirmed counts, highest
  severity, and first blocking slot with `EventEntry.nEventId` when available).
- **Unconfigured `IEventLoggerAlarm` fail-closed:** `AddAlarm` continues allowing registration before
  `Configure`, while `HasResetBlockingAlarms` and `CheckResetPermission` fail closed when a slot implements
  `IEventLoggerAlarm` and reports `Configured = FALSE`.
- **`IAlarm.Enabled : BOOL` (default `TRUE`):** suppresses only new `Raise`/`TryRaise`/`SetCondition(TRUE)`/
  `TrySetCondition(TRUE)` transitions (without creating a native handle). An alarm already raised or waiting
  for confirmation stays active/unconfirmed and continues blocking reset until cleared and confirmed.
  Orthogonal to `Configured`: unconfigured alarms still fail fast even when `Enabled = FALSE`.
  Alternatives rejected: auto-clearing active alarms on disable (can hide active faults) and throwing
  `Disable()` methods (awkward for cyclic `alarm.Enabled := cfg.Option;` bindings).


## 2026-12-24. Rename `Utilities/Configuration` to `Utilities/Serialization` and remove `ConfigurationNodes`

The owner approved renaming the format-neutral serialization contracts in `TOF_Core` (and matching `TOF_JSON`
reader/writer implementations) from `Configuration` to `Serialization` so naming matches their actual
structured serialization role rather than setup/configuration:

- Folder `Utilities/Configuration/` -> `Utilities/Serialization/` (`TOF_Core`) and `Configuration/` ->
  `Serialization/` (`TOF_JSON`; `JsonErrorCodes.TcGVL` keeps its name).
- `IConfigurationSerializable` -> `ISerializable`, `IConfigurationDeserializationContext` ->
  `IDeserializationContext`, `IConfigurationReader` -> `ISerializationReader`, `IConfigurationWriter` ->
  `ISerializationWriter`.
- `CONFIGURATION_VALUE_TYPE` -> `SERIALIZATION_VALUE_TYPE`, `ConfigurationValueTypes` ->
  `SerializationValueTypes`.
- `CONFIGURATION_NODE` -> `SERIALIZATION_NODE` (kept as a 1-field `STRUCT Handle : __XWORD; END_STRUCT` for
  compile-time type safety in ST with zero runtime overhead; a `TYPE` alias in TwinCAT ST is not strongly typed).
- `ConfigurationNodes` deleted: its single constant `EMPTY_NODE` had one call site (`FindField` in
  `JsonSerializationReader`), now written directly as `FindField.Handle := 0;`.
- `JsonConfigurationReader` / `JsonConfigurationWriter` -> `JsonSerializationReader` /
  `JsonSerializationWriter` (matching JSON tests and `HowTo/JSON/JsonSerializationExample` renamed to match;
  `MockConfigurationWritable` -> `MockSerializable`).
- Existing JSON v1 wire format and runtime error text (`"Cannot write configuration document"`) are unchanged.

## 2026-12-26. Replace `SERIALIZATION_VALUE_TYPE` with `__SYSTEM.TYPE_CLASS`

With owner approval, `SERIALIZATION_VALUE_TYPE` was removed in favor of the built-in `__SYSTEM.TYPE_CLASS` across
`ISerializationReader.ReadValue`, `ISerializationWriter.WriteValue`, `SerializationValueTypes.IsValidSize`,
`JsonDatatypes.ToDatatypeName`, `JsonSerializationReader`, `JsonSerializationWriter`, `TOF_Workflow`, `HowTo`, and
tests:

- `GENERIC_TYPE_CLASS` was not used because it merges distinct bit-string and unsigned types (`BYTE`/`USINT`,
  `WORD`/`UINT`, `DWORD`/`UDINT`, `LWORD`/`ULINT`) needed by `FB_JsonReadWriteDatatype`.
- The 4 shortened names mapped to TwinCAT names: `TYPE_TOD` -> `TYPE_TIMEOFDAY`, `TYPE_LTOD` -> `TYPE_LTIMEOFDAY`,
  `TYPE_DT` -> `TYPE_DATEANDTIME`, `TYPE_LDT` -> `TYPE_LDATEANDTIME`.
- `WorkflowSerialization.GetConfigurationValueType` was removed because all call sites already validate via
  `ParseIecTypeName` or `FormatIecTypeName`.
- `SerializationValueTypes` remains in place (now validating `__SYSTEM.TYPE_CLASS`) because it also owns the shared
  `STRING_TYPE_PREFIX` / `WSTRING_TYPE_PREFIX` / `STRING_TYPE_NAME_SUFFIX` constants.
- Compatibility (breaking change): external callers and custom `ISerializationReader`/`ISerializationWriter`
  implementations must pass/accept `__SYSTEM.TYPE_CLASS` instead of `TOF_Core.SERIALIZATION_VALUE_TYPE`.
  Unsupported `__SYSTEM.TYPE_CLASS` values continue to be rejected at runtime by `IsValidSize` / `ToDatatypeName`
  (throwing `ArgumentValueNotSupportedException` with `argumentName := 'size'` as before).

<a id="ipredicate-read-only-generic-value-2026-12-26"></a>

## 2026-12-26. Migrate `IPredicate.Check` to `REFERENCE TO READ_ONLY_GENERIC_VALUE` (Variant A)

With owner approval, `TOF_Core.IPredicate.Check` was migrated from `VAR_INPUT valueToCompare : __SYSTEM.AnyType` to
`VAR_INPUT valueToCompare : REFERENCE TO READ_ONLY_GENERIC_VALUE` (`TOF_Core.READ_ONLY_GENERIC_VALUE` outside
`TOF_Core`), keeping Variant A (`REFERENCE TO`, not `VAR_IN_OUT CONSTANT`):

- **Invalid-reference policy:** Mandatory `REFERENCE TO` arguments are validated with
  `IF NOT __ISVALIDREF(valueToCompare) THEN` throwing `ArgumentNotSpecifiedException`
  (`argumentName := 'valueToCompare'`), matching `SystemAnyTypes.CreateAnyTypeByGenericValue` and
  `CatchActivity.CaptureError`.
- **`BytewiseEqualityPredicate.Check`:** Removes the `diSize < 0` check (`Size` is `ULINT`), copies
  `valueToCompare.Size` into a local `querySize : ULINT` before passing it to `ThrowArgumentOutOfRange` (avoiding
  passing a `REFERENCE TO` field directly to `ANY`) when `querySize > TO_ULINT(TOF_Core.UnsignedInt32.MAX_VALUE)`,
  preserves empty-operand semantics (`Address = 0` or `Size = 0`), compares `TypeClass` directly with
  `GENERIC_TYPE_CLASS.STRING_8` / `STRING_16` without `SystemTypeClassConvertor` or `AsAnyType`, and widens
  `Strings.GetActualSize` / `WideStrings.GetActualSize` results to `ULINT` before comparing and calling
  `Tc2_System.MEMCMP`. `SetReferenceValueByAny` and `SetReferenceValueByAnyType` are unchanged.
- **`SameStoragePredicate.Check`:** Validates `__ISVALIDREF(valueToCompare)` and compares `Address`, `Size`, and
  `TypeClass` directly without `TO_DINT` or `SystemTypeClassConvertor`. Type-conversion exceptions no longer occur,
  and `OBJECT` and `USER_DEFINED` are no longer conflated into `TYPE_USERDEF`. `SetReferenceValueByAny` and
  `SetReferenceValueByAnyType` are unchanged.
- **Call sites:** `List.FindSingle`, `List.RemoveMatched`, and `VariableEqualsValueCondition.OnEvaluate` pass
  their live `GENERIC_VALUE` directly without calling `AsAnyType()`. `IReadOnlyList.FindSingle` and
  `List.FindSingle` DocGen now reflect preserved explicit `GENERIC_TYPE_CLASS` (including `OBJECT`).
- **Compatibility (breaking change):** External `IPredicate` implementations and direct `Check(...)` callers must
  update their parameter/argument type to `REFERENCE TO TOF_Core.READ_ONLY_GENERIC_VALUE` and reject invalid
  references with `ArgumentNotSpecifiedException`.

<a id="abstract-fb-naming-unification-2026-12-27"></a>

## 2026-12-27. Unifying `FUNCTION_BLOCK ABSTRACT` naming (`I<Name>` / `<Name>` without `Abstract`/`Base` prefixes)

With owner approval, OpenFramework standardized `FUNCTION_BLOCK ABSTRACT` naming in `AgentRules/ST-STYLE.md` onto
the dominant `I<Name>` / `<Name>` convention (`Object`/`IObject`, `Task`/`ITask`, `Activity`/`IActivity`,
`Event`/`IEvent`, `Exception`/`IException`), forbidding `Abstract` and `Base` prefixes on abstract base FBs. All
five existing `Abstract*` base FBs were renamed in-place (preserving all existing object, member, and folder GUIDs
and without behavioral, lifecycle, or metadata changes):

- `TOF_Timers`: `AbstractTimer` -> `Timer` (`Timer/Timer.TcPOU`).
- `TOF_Core`: `AbstractEventLoggerAlarm` -> `EventLoggerAlarm`, `AbstractAlarmGroup` -> `AlarmGroup`,
  `AbstractEventLoggerMessage` -> `EventLoggerMessage`.
- `TOF_Devices_IO`: `AbstractRangeAnalogValueConverter` -> `RangeAnalogValueConverter`.

Compatibility (breaking change): affects only external code that directly `EXTENDS` one of the four previously
released base FBs (`EventLoggerAlarm`, `AlarmGroup`, `EventLoggerMessage`, `RangeAnalogValueConverter`); consumers
of interfaces and concrete descendants are unaffected.

<a id="oom-allocation-centralization-and-task-boundaries-2026-12-30"></a>

## 2026-12-30. Centralized allocation helpers and task-boundary OOM checks

The owner approved centralizing dynamic allocation verification in `DynamicMemoryManager` and moving global OOM
latch checks exclusively to PLC task boundaries:

- **New public `DynamicMemoryManager` helpers**:
  - `EnsureAllocated(address : PVOID)`: raises terminal OOM via `RaiseAllocationFailure()` when `address = 0`, and
    returns immediately without reading `_AllocationFailed` when `address <> 0`. Does not check origin or transfer
    ownership.
  - `AllocateBytes(byteCount : UDINT) : POINTER TO BYTE`: rejects `byteCount = 0` with
    `ArgumentOutOfRangeException` before allocation (without setting the OOM latch), allocates `__NEW(BYTE,
    byteCount)`, verifies via `EnsureAllocated`, and returns the non-null buffer in exclusive caller ownership.
- **Shared synchronized read**: `RaiseIfAllocationFailed()` delegates its synchronized read to `HasAllocationFailed`.
- **Replaced prior guarantees**:
  - Internal `HasAllocationFailed` / `RaiseIfAllocationFailed` polling across `Core` (including `GENERIC_VALUE`,
    `Strings`, `WideStrings`, `Memory`, `ExceptionManager`, `DynamicMemoryManager.RegisterAutoDisposedObject`,
    `AdsLogger`, `LogManager`, `EventLoggerAlarm`, `AlarmGroup`, `ConfigurableAlarmGroup`, `EventLoggerMessage`),
    `Collections`, `JSON`, and `Loggers` was removed.
  - `Try*` methods (including `Memory.TryReleaseDynamicMemory`, `TryLog*`, `EventLoggerAlarm.Try*`,
    `EventLoggerMessage.Try*`, `AlarmGroup.Try*`, `Dictionary.Try*`, `UniqueDataSet.Try*`,
    `AutomaticJsonSerializer.Try*`, `SimpleTextFileLogger.RequestReset`) no longer force `FALSE`, clear outputs,
    or trigger rollback solely because `HasAllocationFailed` is set; they contain directly caught OOM and otherwise
    rely on nested operation results (in particular, a completed release may return `TRUE`).
  - `SimpleTextFileLogger` no longer polls `HasAllocationFailed` in `Execute`/`advanceInitial`
    (`stopAfterAllocationFailure` removed).
  - Existing `FB_IecCriticalSection` synchronization and conservative lock-failure behavior in `HasAllocationFailed`
    and `RaiseAllocationFailure` are preserved (tracked separately in `BACKLOG.md`).
