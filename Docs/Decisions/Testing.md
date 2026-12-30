# Testing and result publication over ADS

<a id="testing-naming-alignment-2026-12-30"></a>

## 2026-12-30. Naming contract alignment (`TOF_Testing`)

With owner approval (2026-12-30), breaking naming alignments were applied across `TOF_Testing` (preserving existing
object and member GUIDs and runtime behavior):

- Renamed folder `TestElements\Tests\MultyCycleTest\` -> `TestElements\Tests\MultiCycleTest\`.
- Aligned 7 typed assertion contexts and `Assertions.That*` entry points with IEC type names:
  `LongReal`/`ThatLongReal` -> `LReal`/`ThatLReal`, `LongTime`/`ThatLongTime` -> `LTime`/`ThatLTime`,
  `LongDate`/`ThatLongDate` -> `LDate`/`ThatLDate`, `DateTime`/`ThatDateTime` -> `DateAndTime`/`ThatDateAndTime`,
  `LongDateTime`/`ThatLongDateTime` -> `LDateAndTime`/`ThatLDateAndTime`,
  `LongTimeOfDay`/`ThatLongTimeOfDay` -> `LTimeOfDay`/`ThatLTimeOfDay`, and
  `WideString`/`ThatWideString` -> `WString`/`ThatWString`.
- `ITestReporter` parameters `totalTests`/`passedTests`/`failedTests`/`skippedTests` ->
  `totalTestCount`/`passedCount`/`failedCount`/`skippedCount`; `TestRunner` properties
  `TotalTests`/`PassedTests`/`FailedTests`/`SkippedTests` -> `TotalTestCount`/`PassedCount`/`FailedCount`/`SkippedCount`.
- `TestCase.Elapsed` -> `ElapsedDuration`; internal `AssertionContext.Prepare` -> `PrepareContext`.
- **Retained**: `TestCase.Assert` is intentionally kept unchanged as the fluent assertion DSL entry point.

Compatibility (breaking change): external test suites and custom `ITestReporter` implementations must update references
and rebuild.

<a id="ads-confirmed-run-id-2026-11-30"></a>

## 2026-11-30. Identification of the requested run

The owner approved an explicit choice of the run in chat. The PLC confirms which `RunId` it accepted for the start.
The operator or CI passes exactly this identifier to the CLI. The client accepts the completed result
of the expected run. Identification must distinguish runs also after PLC reinitialization.

The previous client started reading from `TestsFinished`. That flag could be true for an old
run, and a separately read code could already belong to the next one. Selection by the confirmed
identifier reflects the caller's intent even if the caller starts the CLI after the tests have begun.
Reading the last completed run or waiting for the first run after connecting
does not replace identification of the required run.

The owner approved the composition of a full run for the CLI and CI. The main tree and the independent suite
that verifies the test framework run again within one `RunId`. The full result
is published after both complete. A repeat of only the main tree is suitable for debugging
and is not a new full run.

The owner approved publication with a single JUnit buffer. The exit code, diagnostics and the read
portions must belong to the expected `RunId`. The previously published result becomes unavailable
before its data first changes. If replacement starts before the ADS read completes, the CLI explicitly fails
and leaves the source report unpublished. If the full result of the required `RunId` has already been read
and verified, it can be published after the next run starts.

The owner approved a single path for starting a full run for the CLI, including the first one after the PLC starts.
The initiator, operator or CI sets a unique `RunId` in an explicit start command. The PLC confirms
acceptance of this identifier. The reading client uses the confirmed ID. A full run
for the CLI starts on an explicit command after the PLC is ready.

The owner approved the reaction to a repeated command during an active run. Repeating the current
`RunId` returns the confirmation of the already accepted start. A command with a different ID receives an explicit
`Busy` without being queued or interrupting the current run.

The owner approved reading over ADS RPC. One RPC reads the summary of the completed run,
another reads one JUnit chunk. Both receive the expected `RunId`. The PLC checks
the identifier and the availability of the published data together with copying the corresponding summary
or chunk. Protection covers one call and does not hold the buffer for the whole reading session.

Three RPCs are implemented on `MAIN.TestAutomationUnit`: `RequestFullTestRun`, `ReadFullTestRun` and
`ReadRunJUnitChunk`. The UUID is passed as two `ULINT` values, high half first, then low half.
The command returns the confirmed halves with `Accepted`. The summary and the chunk return data only
with the `Ready` status. Access to the ID and the published buffer is protected within a single RPC.
When the main tree finished with the crash `ExitCode = -1`, the result is available for diagnostics,
and a new full run requires reinitialization after the cause is removed. The current JUnit reporter
reuses the buffer; the independent suite is created anew.
[CLI usage](../TestsAndExamples.md#full-test-run-ads)

<a id="tests-startup-run-2026-12-01"></a>

## 2026-12-01. Temporary auto-start of Tests in TwinCAT XAE

The owner asked to restore the automatic start of tests after a manual project start in TwinCAT.
The application starts a one-time run of both suites in the first working cycle after initialization.
The auto-start results are available in the log and in Watch. A separate run for the CLI, as before, starts
on a command with a `RunId`. During the auto-start, ADS returns `NotReady`, so that the CLI waits for a free runner
and starts both suites under the confirmed ID. The temporary mode is disabled through `AUTO_START_TESTS`.
[Instructions](../TestsAndExamples.md#tests-auto-start-in-twincat-xae)

## 2026-12-03. Total number of tests in a subtree

The owner approved in chat renaming `ITestElement.TestCount` to `TotalTestCount`. The name
`TotalTestCount` describes the number of all tests in the subtree, while `ChildCount` defines the number
of direct children. The counting algorithm is preserved. External clients and custom implementations of
`ITestElement` must switch to the new name.

The interface, implementations, calls and tests were renamed.

<a id="prepare-for-run-2026-12-03"></a>

## 2026-12-03. Preparing a test element for a run

The owner instructed to carry out the plan to rename `ITestElement.Reset(reporter)` to `PrepareForRun(reporter)`.
The new name covers clearing the state and setting the reporter for a specific run. At start the runner
passes the active reporter. During recovery after an interruption it immediately prepares the tree with
`reporter := 0`. The detailed contract is described beside `ITestElement.PrepareForRun`.

A direct rename of the public API was performed. External implementations, overrides and direct calls require
migration and a rebuild. The parameter, state transitions and call order are preserved.

<a id="test-outcome-not-started-2026-12-11"></a>

## 2026-12-11. `TEST_OUTCOME.NOT_RUN` renamed to `NOT_STARTED`

The owner approved the rename after a naming review. `NOT_STARTED` describes the initial state before the first
`Execute` and matches the other outcome names; the numeric value `0` and the enum attributes are unchanged.
`TestCase.PrepareForRun` now assigns `TEST_OUTCOME.NOT_STARTED`. The reporter contract is unchanged: only
`PASSED`, `FAILED` and `SKIPPED` are accepted as terminal outcomes.

This is a breaking rename of a public enum value; external source that names `NOT_RUN` must migrate and rebuild.
Static references in the repository were updated.

<a id="assertions-construction-binding-2026-12-11"></a>

## 2026-12-11. `Assertions` receives its owning test case in `FB_init`

The owner removed the internal `Assertions.Bind` method and moved the binding to `FB_init`. The provider stores
the borrowed test case once at construction, which removes the two-phase initialization and the dependency on
the first `TestCase.Execute` cycle. Assertion entry still verifies that the case exists and is running, so
`DataMemberNotSpecifiedException` and `InvalidStateException` remain unchanged.

`testCase := 0` is accepted only for a deliberately unbound provider used by negative contract tests; lifecycle
initialization never validates the case and never raises. Direct external instantiation of `Assertions` now
requires an explicit `testCase` argument.

<a id="ads-log-reporter-prefix-parameter-2026-12-14"></a>

## 2026-12-14. `AdsLogReporter` prefix parameter

The owner approved moving the hardcoded `[TOF_Testing] ` prefix from `AdsLogReporter` into a
`TOF_Testing.Parameters` library parameter list (`ParameterList="True"`). The parameter
`REPORT_PREFIX : WSTRING(32) := "[TOF_Testing] ";` preserves the current ADS format, documentation and tests by
default. A consuming PLC project may override the prefix in the Library Manager; the value is a compile-time
constant that changes the emitted text for every `AdsLogReporter` instance in that project and consumes space
in the bounded diagnostics. Only the prefix is parameterized; the summary labels and `<unnamed>` remain
literals.

<a id="by-ref-string-assertions-and-simplified-generic-context-2026-12-18"></a>

## 2026-12-18. By-reference string assertion contexts and simplified `AssertionContext`

The owner approved a breaking public API change in `TwinCAT.OpenFramework.Testing`:

- `StringAssertionContext` and `WideStringAssertionContext` (and `Assertions.ThatString` /
  `Assertions.ThatWideString`) now accept `actual` and all string assertion parameters (`expected`, `substring`,
  `prefix`, `suffix`, and private helpers) as `VAR_IN_OUT CONSTANT` (`STRING` / `WSTRING`). The contexts store a
  borrowed pointer (`POINTER TO STRING` / `POINTER TO WSTRING`) for the duration of the immediate fluent chain
  instead of copying into `STRING(255)` / `WSTRING(255)`, enabling comparisons and predicates over strings of
  arbitrary length while checking for a null borrowed address before dereferencing. Diagnostic messages remain
  bounded to `ERROR_MESSAGE` (255 wide characters).
- The owner confirmed that Build 4026 keeps string literals in compiler-generated storage that outlives the
  method chain. As an accepted tradeoff, `actual` (and string expected arguments) can no longer be direct
  expression, value-property, or call results; callers store those in a local variable first.
- `AssertionContext` is restricted to operations valid across arbitrary operand types: `ToBe`, `NotToBe`,
  `IsNull`, and `IsNotNull`. String methods (`IsEmpty`, `IsNotEmpty`, `ToContain`, `NotToContain`, `ToStartWith`,
  `ToEndWith`), boolean predicates (`IsTrue`, `IsFalse`), and ordering comparisons (`IsGreaterThan`,
  `IsGreaterThanOrEquals`, `IsLessThan`, `IsLessThanOrEquals`) were removed; callers use `ThatString`,
  `ThatWideString`, `ThatBool`, and the typed ordering contexts instead.

<a id="byte-buffer-assertions-and-safe-generic-diagnostics-2026-12-18"></a>

## 2026-12-18. Byte buffer assertion context and safe `AssertionContext` diagnostics

The owner approved adding a single borrowed byte-buffer context in `TwinCAT.OpenFramework.Testing` and fixing
unsafe diagnostic formatting in `AssertionContext`:

- **No byte-array category in `GENERIC_VALUE`:** `ANY` (`__SYSTEM.AnyType`) exposes `TYPE_ARRAY` without the
  element type, an empty buffer (`Size = 0`) conflicts with `GENERIC_VALUE.IsNull`, and adding a 26th
  `GENERIC_TYPE_CLASS` entry would cascade across `Core`, `Comparison`, and `Workflow` without simplifying tests.
- **No extra contexts for other arrays, `XINT`/`UXINT`/`XWORD`, or `INTERFACE`:** omitted to avoid inflating
  the public API and static memory embedded in every `TestCase` instance. On x64 Build 4026, the owner confirmed
  that `ANY` reports `TYPE_LINT`, `TYPE_ULINT`, and `TYPE_LWORD` for `XINT`, `UXINT`, and `XWORD` respectively,
  so `TOF_Core.GenericTypeClasses` already supports them without changes.
- **`BytesAssertionContext` (`ThatByteArray`, `ThatBytes`):** borrows `(_ActualAddress : POINTER TO BYTE,
  _ActualSize : ULINT)` without copying or allocating. `ThatByteArray`, `ToBe`, and `NotToBe` accept
  `VAR_IN_OUT CONSTANT ARRAY [*] OF BYTE` with arbitrary index bounds (including empty generic arrays).
  `ThatBytes`, `ToEqualBytes`, and `NotToEqualBytes` accept `(PVOID, ULINT)`; zero size is a valid empty buffer,
  while a zero address with a non-zero size fails safely without dereferencing (including for `NotToEqualBytes`).
  `ToBeFilledWith` checks every byte (vacuously passing for zero bytes). Failure diagnostics use
  `TestServices.FormatHexByte` (`16#XX`) and report length mismatches or the first zero-based differing offset.
- **Safe `AssertionContext` mismatch formatting:** `ToBe` and `NotToBe` no longer call `AsWString255()` directly
  on unsupported categories (`USER_DEFINED`, `POINTER_TO`, `OBJECT`). Formatting checks `IsNull`, uses
  `AsWString255()` only when `IsConvertibleTo(STRING_16)`, formats `POINTER_TO` of `SIZEOF(PVOID)` width as an
  unsigned decimal address, and formats other categories as `TypeClass (N bytes)` (adding the first differing
  byte offset for equal-sized `USER_DEFINED` mismatches in `ToBe`).

<a id="unified-assertion-context-predicate-names-2026-12-26"></a>

## 2026-12-26. Unified assertion context predicate names

The owner approved a breaking public API rename in `TwinCAT.OpenFramework.Testing/Assertions` to unify all fluent
assertion methods after `Assert.That*(actual)` under one grammatical model (3rd-person singular predicates:
`Is...` / `IsNot...` for states and comparisons; `<Verb>s` / `DoesNot<Verb>` for transitive verbs), replacing the
mixed `Expect(x).to*` infinitive style:

- `ToBe` -> `IsEqualTo`
- `NotToBe` -> `IsNotEqualTo`
- `ToContain` -> `Contains`
- `NotToContain` -> `DoesNotContain`
- `ToStartWith` -> `StartsWith`
- `ToEndWith` -> `EndsWith`
- `ToEqualBytes` -> `IsEqualToBytes`
- `NotToEqualBytes` -> `IsNotEqualToBytes`
- `ToBeFilledWith` -> `IsFilledWith`
- `IsGreaterThanOrEquals` -> `IsGreaterThanOrEqualTo`
- `IsLessThanOrEquals` -> `IsLessThanOrEqualTo`

`Equals` cannot be used for equality assertions because all assertion contexts extend `TOF_Core.Object`, which
already declares `METHOD Equals : BOOL`. Existing consistent methods (`IsTrue`, `IsFalse`, `IsNull`, `IsNotNull`,
`IsEmpty`, `IsNotEmpty`, `IsGreaterThan`, `IsLessThan`) are unchanged. `DoesNotStartWith` and `DoesNotEndWith`
are not added.

XML `Id` attributes, folders, parameter names, behavior, and diagnostics are preserved. External callers and tests
must migrate to the new names and rebuild. Historical entries above (2026-12-18) retain the names in effect at
that date.

<a id="test-runner-task-boundary-oom-2026-12-30"></a>

## 2026-12-30. `TestRunner.Execute` task-boundary OOM ownership

With owner approval, `TOF_Testing` aligned with the task-boundary OOM model:

- **`TestRunner.Execute(cleanupTaskMemory := TRUE)`** owns the full task boundary: calls
  `DynamicMemoryManager.RaiseIfAllocationFailed()` outside recoverable handlers at entry before work, executes the
  cycle, runs `DynamicMemoryManager.CleanupMemory()`, and calls `RaiseIfAllocationFailed()` again as the final
  action.
- **`TestRunner.Execute(cleanupTaskMemory := FALSE)`** delegates both entry and final `RaiseIfAllocationFailed()`
  checks as well as `CleanupMemory()` to the host (e.g. `AutomationRunner` or a standalone task loop).
  **Replaced prior guarantee:** previously `cleanupTaskMemory := FALSE` still called `RaiseIfAllocationFailed()`
  inside `TestRunner.Execute`.
- Internal `RaiseIfAllocationFailed()` polling in `TestCase.Execute`, `TestServices.FormatCaughtException`, and
  `TestRunner.Reset` was removed.
