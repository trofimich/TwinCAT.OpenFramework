# Testing and result publication over ADS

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
reuses the buffer; the independent suite is created anew. The build and the ADS check in TwinCAT — **UNKNOWN**.
[CLI usage](../TestsAndExamples.md#full-test-run-ads) · [Regression scenarios](../../Audit/VALIDATION.md#ads-run-id-implementation-2026-11-30)

<a id="tests-startup-run-2026-12-01"></a>

## 2026-12-01. Temporary auto-start of Tests in TwinCAT XAE

The owner asked to restore the automatic start of tests after a manual project start in TwinCAT.
The application starts a one-time run of both suites in the first working cycle after initialization.
The auto-start results are available in the log and in Watch. A separate run for the CLI, as before, starts
on a command with a `RunId`. During the auto-start, ADS returns `NotReady`, so that the CLI waits for a free runner
and starts both suites under the confirmed ID. The temporary mode is disabled through `AUTO_START_TESTS`.
[Instructions](../TestsAndExamples.md#tests-auto-start-in-twincat-xae) · [Check](../../Audit/VALIDATION.md#tests-startup-run-2026-12-01)

## 2026-12-03. Total number of tests in a subtree

The owner approved in chat renaming `ITestElement.TestCount` to `TotalTestCount`. The name
`TotalTestCount` describes the number of all tests in the subtree, while `ChildCount` defines the number
of direct children. The counting algorithm is preserved. External clients and custom implementations of
`ITestElement` must switch to the new name.

The interface, implementations, calls and tests were renamed. The build and run in TwinCAT — **UNKNOWN**.

<a id="prepare-for-run-2026-12-03"></a>

## 2026-12-03. Preparing a test element for a run

The owner instructed to carry out the plan to rename `ITestElement.Reset(reporter)` to `PrepareForRun(reporter)`.
The new name covers clearing the state and setting the reporter for a specific run. At start the runner
passes the active reporter. During recovery after an interruption it immediately prepares the tree with
`reporter := 0`. The detailed contract is described beside `ITestElement.PrepareForRun`.

A direct rename of the public API was performed. External implementations, overrides and direct calls require
migration and a rebuild. The parameter, state transitions and call order are preserved. The build and run in
TwinCAT — **UNKNOWN**.

<a id="test-outcome-not-started-2026-12-11"></a>

## 2026-12-11. `TEST_OUTCOME.NOT_RUN` renamed to `NOT_STARTED`

The owner approved the rename after a naming review. `NOT_STARTED` describes the initial state before the first
`Execute` and matches the other outcome names; the numeric value `0` and the enum attributes are unchanged.
`TestCase.PrepareForRun` now assigns `TEST_OUTCOME.NOT_STARTED`. The reporter contract is unchanged: only
`PASSED`, `FAILED` and `SKIPPED` are accepted as terminal outcomes.

This is a breaking rename of a public enum value; external source that names `NOT_RUN` must migrate and rebuild.
Static references in the repository were updated. The build and run in TwinCAT — **UNKNOWN**.

<a id="assertions-construction-binding-2026-12-11"></a>

## 2026-12-11. `Assertions` receives its owning test case in `FB_init`

The owner removed the internal `Assertions.Bind` method and moved the binding to `FB_init`. The provider stores
the borrowed test case once at construction, which removes the two-phase initialization and the dependency on
the first `TestCase.Execute` cycle. Assertion entry still verifies that the case exists and is running, so
`DataMemberNotSpecifiedException` and `InvalidStateException` remain unchanged.

`testCase := 0` is accepted only for a deliberately unbound provider used by negative contract tests; lifecycle
initialization never validates the case and never raises. Direct external instantiation of `Assertions` now
requires an explicit `testCase` argument. The build and run in TwinCAT — **UNKNOWN**.

<a id="ads-log-reporter-prefix-parameter-2026-12-14"></a>

## 2026-12-14. `AdsLogReporter` prefix parameter

The owner approved moving the hardcoded `[TOF_Testing] ` prefix from `AdsLogReporter` into a
`TOF_Testing.Parameters` library parameter list (`ParameterList="True"`). The parameter
`REPORT_PREFIX : WSTRING(32) := "[TOF_Testing] ";` preserves the current ADS format, documentation and tests by
default. A consuming PLC project may override the prefix in the Library Manager; the value is a compile-time
constant that changes the emitted text for every `AdsLogReporter` instance in that project and consumes space
in the bounded diagnostics. Only the prefix is parameterized; the summary labels and `<unnamed>` remain
literals. The build and run in TwinCAT — **UNKNOWN**.
