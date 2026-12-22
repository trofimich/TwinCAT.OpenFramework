# Backlog

The single persistent backlog for open tasks, defects, technical debt, and long-deferred bench/hardware checks.

New entries: location, scenario/evidence, impact, recommendation, priority, confidence and status. Check for duplicates before adding. Mark unknown priority or confidence as undefined; do not invent estimates for old entries.

## Tasks from the previous TODO

## Current experiment

- [ ] **Read the result of a manually started PLC test run over ADS.** Build and start the test PLC in XAE 4026. A local C# tool should report success only after both the main tree and the independent runner contract suite finish successfully. Report a test failure with the available diagnostic, and distinguish a timeout from a completed run. Check a passing run, a deliberately failing run and a timeout. The current test PLC uses AMS port 864. **Status:** implementation exists, but the measured process code, the independent suite failure and the timeout on port 864 remain unverified for the current revision (assumes one fresh run without repetition; consistency between repeats is tracked by the CI item).

## Other tasks

- [ ] **Make `Core.Strings` reliable for UTF-8.** Preserve complete code points during truncation and trimming. Verify text at logging and serialization boundaries and fix confirmed encoding losses in the affected adapters. **Status:** partially implemented (`InternalAppendFit`, `GetUtf8CodePointCount`, `StringAppendFitTest`); `TrimChars` accepts `STRING(1)` and compares bytes — switching to multi-byte code points requires an API choice, a policy for invalid UTF-8, and independent verification of bytes in ADS, JSON, EventLogger and file output.

- [ ] **Check that the caller can see why a command was refused.** In the intersection example, write a test where the action admission check refuses a request to turn on the green light. Check that the caller receives `FALSE` and the reason, and that the outputs keep their previous values. This applies to refusal at the admission check. If a fault occurs during switching, some outputs may already have changed. **Status:** deferred for a software fixture (`TrafficLight.TrySetLight` has no coverage in `TwinCAT.OpenFramework.Tests`; a fixture seeing `Samples` types without physical I/O is needed).

- [ ] **Give an AI assistant a small task using a clean copy of the public repository.** Ask it to add an indicator for flashing yellow mode to the intersection example and write a test for it. In TwinCAT, confirm that the project builds and that the test checks the output when entering and leaving the mode. If the assistant needs extra guidance, add it where the next engineer would look for it. **Status:** deferred as an external experiment (requires a clean public copy, XAE run, and clarifying whether the indicator means active mode or actual lamp state).

- [ ] **Publish test results for CI.** Historical problem — separate reads of readiness, code and JUnit could mix runs. **Status:** explicit `RunId` RPCs and CLI `--run-id`/`--start` are implemented; target ADS CLI end-to-end verification and CI integration remain open. [Contract](Docs/Decisions/Testing.md#ads-confirmed-run-id-2026-11-30)

- [ ] **Demonstrate recovery on a shared machine resource.** Show two vacuum stations competing for one line. Inject a failure while one station owns it and test when the other station can proceed. **Status:** deferred (requires agreeing on release criteria after a failure, independent release indication, and a software-only scenario without physical I/O).

- [ ] **Measure PLC cycle time and memory use.** Compare an empty runner, a representative component tree and a cycle with exception cleanup on a documented target. **Status:** deferred until target/XAR measurements (`SystemTaskInfoTest` and `SelfSize` do not measure execution time or peak heap; target priorities, period and budget are needed).

- [ ] **Evaluate change-impact lookup.** Use a change to `TrySetLight` to compare ordinary source search with tracing callers, action admission, outputs and tests in Industrial Project Explorer. **Status:** deferred until a project and Industrial Project Explorer index at the same revision are available.

---

## 1. Devices.IO — remaining open questions

- **Risks and unclear contracts**: whether an error is needed instead of a default for an undefined engineering scale (equal limits), how to validate the choice of a union limit field, and Online Change behavior on a real relocation.
- **P3 — Samples lack the XAE status link for EL3001.** The configuration has EL3001 revision
  `0x00160000` with TxPDO `0x1A00`, but the `AI_3` mapping connects only `Ch1.Value` to the PLC.
  `Ch1.Status` does not receive the diagnostic bits from this PDO, so enabling `UseTxPDOState` in the sample
  would create a false validity indication. In XAE/physical target, confirm revision `0x00160000`, the status link and bits 6, 14 and 15 before enabling. [Mapping](Sources/TwinCAT.OpenFramework.tsproj#L1535)

## 2. Automation — remaining open questions

- **DocGen gaps**: verify generated DocGen preview in XAE for `Automation` hooks and descendants.
- **Dependencies**: for `BreakpointLogging` and `Tc3_Module` in `.plcproj`, build settings, actual/transitive resolution in Library Manager and a separate decision on `.plcproj` remain open.
- **Contract boundaries**: target check of HMI command-handshake behavior, and separate policy for multi-client or cross-task HMI writing (static acyclic `Children` topology and borrowed `AssignPlugins` array lifetime remain preconditions).

## 3. Core and Exceptions — open decisions and known limitations

- **TwinCAT 3.1.4026.27/28 native exception code**: the owner observed `3902013441` instead of `28` already at `F_RaiseException`; the wrapper cannot restore information lost before `__CATCH` ([Exceptions decisions](Docs/Decisions/Exceptions.md)). For the current XAE/XAR, check the `F_RaiseException` argument, the catch code and the wrapper separately.
- **Time-zone readiness and `Stopwatch` relocation**: native ADS time-zone responses and `Stopwatch` Online Change / instance relocation (`FB_reinit`) remain open target checks.
- **OF-007 allocation-sites scope**: a complete inventory of `__NEW` / dynamic allocation sites across the repository was excluded from the initial scope and remains a separate task if needed.
- **P2 — OOM latch lock wait and `Enter()` failure diagnostics**. In `DynamicMemoryManager.HasAllocationFailed` and `RaiseIfAllocationFailed` ordinary contention for `FB_IecCriticalSection` delays the task, and `Enter() = FALSE` yields a `TRUE` observation or a native OOM call even with the latch not set (e.g., when the section owner is at a breakpoint). In `RaiseAllocationFailure` the same result leaves the latch unset if it was `FALSE`, although the exception is raised. Qualify the atomic write and synchronized non-variable read on the target, agree on the failure reaction, and compare WCET. [`FB_IecCriticalSection` behavior](https://infosys.beckhoff.com/content/1033/tc3_plc_intro/2326017163.html)
- **P2 — bitwise copying of builders, the JUnit reporter and range converters.** `no_assign` is added to the five agreed types and 15 concrete `TestRunner` descendants ([Decision](Docs/Decisions/Core.md#fb-assignment-2026-11-29)). Positive and negative XAE compilation regressions remain open, including a `JUnitXmlReporter` descendant, a wrapper and `C0540` in `Samples`.

- [ ] **Reduce duplication between `AbstractEventLoggerAlarm` and `AbstractEventLoggerMessage`.** Location: `Sources/TwinCAT.OpenFramework.Core/EventLogger/`. Scenario: `isBlankString255`, `throwNativeFailure` and the `Configure*`/`TryConfigure*` source-info handling are duplicated (~100 lines), so a fix in one can diverge from the other. Impact: maintainability only; no confirmed defect. Recommendation: at most extract the two pure helpers (blank check, HRESULT diagnostic) into a shared utility; avoid a shared base FB because of Online Change relocation risk (`FB_exit`/`FB_reinit`). Priority: low. Confidence: high (duplication), undefined (benefit). Status: optional improvement.

## 4. Comparison, Workflow, FileSystem and multitask logging

- **P1 — `Workflow.Execute` OOM latch checks (`IsolatedOom` and WCET).** Latch checks on entry and after callbacks are implemented together with isolated probes with counters; `IsolatedOom` execution and the target cost of synchronized checks remain open.
- **P1 — `WorkflowElementFactory` `__NEW` failure check (`IsolatedOom`).** Null-pointer guards before dereferencing are implemented for all 18 embedded types (`Raised` → `RaiseAllocationFailure`); an isolated check of a real `__NEW` failure and the OOM latch state in `IsolatedOomTestProgram` remains open. [Allocation](Sources/TwinCAT.OpenFramework.Workflow/Configuration/Internal/WorkflowElementFactory.TcPOU#L79)
- **Comparison**: a direct-test matrix for all typed operands, actual Online Change relocation, and a decision on the reaction to an incompatible representation (if such a check is added) remain open.
- **Workflow ([Workflow decisions](Docs/Decisions/Workflow.md))**: compensation of side effects in user hooks/activities after an exception belongs to the application; direct target WCET measurement of `EnclosingActivity.TryGetVariable` lookup, v1 recipe compatibility checks, and target Online Change relocation of graph references remain open.
- **FileSystem & Loggers**: independent verification of physical file handle close and cleanup after a repeat remain open; shared multitask logging backends outside `QueuedLogger` have no thread-safety guarantee and require an explicit design decision if needed.

## Architecture pass 2026-11-30

- **P1 — `AutomationRunner` OOM checks after traversing the roots (`IsolatedOom` and WCET).** Latch checks on entry, after services, after `Initialize` and between root `Execute` calls are implemented with 4 isolated scenarios; `IsolatedOom` execution and cycle-time cost of latch synchronization remain open. [Root traversal](Sources/TwinCAT.OpenFramework.Automation/AutomationRunner/AutomationRunner.TcPOU#L173)
- **P1 — `InvokeTaskActivity` registry capacity and Online Change.** A fixed registry of up to 32 active borrowed tasks per PLC task is implemented; target verification of the 32-slot capacity and Online Change / live bindings transfer remains open. [Agreed rule](Docs/Decisions/Workflow.md#invoke-task-conflict-2026-11-30)
- **P2 — `RegisterAutoDisposedObject` non-cyclic rejection (`IsolatedOom` / target).** Release-and-raise `RTSEXCPT_ACCESS_VIOLATION` outside the OOM handler is implemented; target observation of the native code, latch state and `FB_exit` in a non-cyclic context remains open. [Agreed rule](Docs/Decisions/Exceptions.md#registration-context-native-error-2026-11-30)
- **P2 — possible log truncation when a generated path repeats.** `SimpleTextFileLogger.createCurrentFilePath` uses local `DT` and instance counter with `FOPEN_MODEWRITE`, so a new session or time repeat can truncate an existing file. **Status:** deferred; a uniqueness policy (rejection, unique suffix, concurrent instances) is needed. [Path generation](Sources/TwinCAT.OpenFramework.Loggers/FileLogger/SimpleTextFileLogger.TcPOU#L161)
- **P2 — `IntersectionController` may publish a phase accepted by only part of the traffic lights.** `SetState` updates `_LightsState` before sequential `TrySetLight` calls, so on a selective failure or exception only part of the lights change. **Status:** deferred; agree on requested vs. applied phase semantics, pre-checking all action admissions, partial-result signaling, and add a `Samples` group-failure test. [Group command](Sources/TwinCAT.OpenFramework.Samples/Intersection/IntersectionController/IntersectionController.TcPOU#L491) · [HMI publication](Sources/TwinCAT.OpenFramework.Samples/Intersection/HmiFacade/HmiIntersectionController.TcPOU#L89)
- **P2 — load and execution budget of nested recipes.** `WorkflowLoader.ReadElement` synchronously calls `Deserialize` recursively across children; acceptable depth, node count, stack and cycle-time budgets on the target plus rollback policy remain to be agreed and measured. [Node loading](Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowLoader.TcPOU#L263) · [Reading children](Sources/TwinCAT.OpenFramework.Workflow/Activities/Composite/Exclusive/Sequence/SequenceActivity.TcPOU#L145)
- **P3 — the stored Workflow v1 format depends on the FB name and namespace.** Before any incompatible rename, agree on stable type identifiers or a legacy mapping table and v1 support period, and test loading stored v1 documents. [Type entry](Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowConfiguration.TcPOU#L542) · [Type check](Sources/TwinCAT.OpenFramework.Workflow/Configuration/Internal/WorkflowElementFactory.TcPOU#L217)

## Additional findings of the sequential audit 2026-11-30

- **P2 — the ambiguous code `3902013441` may return an old framework payload.** If in one cycle a framework payload is stored first and then a native catch has the same code, `GetLastException` returns the previous object. **Status:** deferred; reproduce on target with two catches in one scan and nested rethrow, and define how to separate current vs. stale payload while preserving repeated reading. [Branch](Sources/TwinCAT.OpenFramework.Core/Exceptions/ExceptionManager.TcPOU#L214)
- **P2 — Testing discards a teardown exception after the first failure.** `TestCase` returns only the first failure, so incomplete cleanup that affects the next test or a repeat is not visible. **Status:** deferred; agree on the secondary diagnostics channel and behavior after a cleanup error (continue, stop suite, or require recovery). [Handler exit](Sources/TwinCAT.OpenFramework.Testing/TestElements/Tests/TestCase.TcPOU#L277)
- **P2 — `ReplaceInSource` reads the replacement from the same area if it is passed in two arguments.** Both implementations use a live pointer to a fragment that may overlap the modified target (e.g., `abb` target and `b` replacement). **Status:** deferred; agree on an alias contract (reject before writing vs. snapshot with memory budget) and verify normal calls and Try guarantees in XAE. [STRING](Sources/TwinCAT.OpenFramework.Core/Data/Strings/Strings.TcPOU#L1677) · [WSTRING](Sources/TwinCAT.OpenFramework.Core/Data/Strings/WideStrings.TcPOU#L1423)
- **P3 — redundant `AnalogInput._PreviousValue` state.** Updated every scan with no readers in the source code and not marked `hide`. **Status:** deferred; confirm absence of external consumers and agree on layout/ADS-symbol change before removal. [Entry](Sources/TwinCAT.OpenFramework.Devices.IO/Analog/Inputs/AnalogInput.TcPOU#L390)
- **P2 — a copy of `LinearRamp` may write into the internal value of the original.** `_CurrentValueReference` keeps the address of the local or external output, and `FB_reinit` rebinds the internal output only on the relocation path. **Status:** deferred; run an assignment/embedding probe in XAE and decide on adding `no_assign`. [Reference](Sources/TwinCAT.OpenFramework.Core/Utilities/Ramp/LinearRamp.TcPOU#L42) · [Entry](Sources/TwinCAT.OpenFramework.Core/Utilities/Ramp/LinearRamp.TcPOU#L145)
- **P2 — JSON `TYPE_STRING` may hide a suffix after `\u0000`.** `CopyString` checks for a non-zero result without a NUL-escape check like `readUtf8WideString`, so `"speed\u0000backup"` could yield only `speed`. **Status:** deferred until `Tc3_JsonXml` behavior is checked; agree on reaction to unrepresentable strings in both formats. [Read branch](Sources/TwinCAT.OpenFramework.JSON/Configuration/JsonConfigurationReader.TcPOU#L256) · [Call from Workflow](Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowConfiguration.TcPOU#L459)
- **P3 — `ReplaceInSource` and `TryReplaceInSource` cannot return a count above 65 535.** `replacementCount : UINT` overflows if more than 65 535 equal-length replacements occur with `maxReplacements = 0`. **Status:** deferred; decide between failing before writing, stopping at `65535`, or adding a wider overload while preserving signatures and Try guarantees. [STRING](Sources/TwinCAT.OpenFramework.Core/Data/Strings/Strings.TcPOU#L1684) · [WSTRING](Sources/TwinCAT.OpenFramework.Core/Data/Strings/WideStrings.TcPOU#L1430)
- **P3 — `SimpleTextFileLogger` edge case with trailing separator and 255/256-byte paths.** Separator assembly fix is tested via normal rotation; target verification of a trailing separator on exact 255/256-byte paths (where native directory check precedes path construction) remains open. [Accepted directory](Sources/TwinCAT.OpenFramework.FileSystem/PathHelper.TcPOU#L52) · [Path construction](Sources/TwinCAT.OpenFramework.Loggers/FileLogger/SimpleTextFileLogger.TcPOU#L169)
- **P3 — in the disabled `Temporary`, step cleanup fix (`Transitions[i]`) is unverified.** The project is disabled in `.tsproj`; repeated `Clear` and release remain unverified in an isolated probe before returning the prototype to maintenance. [Transition cleanup](Sources/TwinCAT.OpenFramework.Temporary/StateMachine/UnifiedProgram/StepModels/UnifiedProgramExecutedStep.TcPOU#L52) · [Solution configuration](Sources/TwinCAT.OpenFramework.tsproj#L1303)

## New findings of the BACKLOG pass — 2026-11-30

- **P2 — repeated exception from a custom `ITask` implementation during draining.** If `Cancel` or `Execute` throws again in `InvokeTaskActivity.OnFailing` and the task remains RUNNING, the base activity transitions to PASSIVE_FAILED with the reserved slot. This protects someone else's run, but the graph no longer advances this `ITask`. Reproduce on a separate custom `ITask`; define an explicit path for returning control after a stop failure. Confidence is high for the static condition; there is no actual probe. [OnFailing](Sources/TwinCAT.OpenFramework.Workflow/Activities/InvokeTask/InvokeTaskActivity.TcPOU#L182)
- **P3 — native treatment of a trailing separator before starting the file logger.** `CreateDirectoryIfNotExists.DirectoryPath` passes the path unchanged to `FB_EnumFindFileEntry` and `FB_CreateDir`. Compare on target existing empty and non-empty directories with and without trailing separators, record native `bEOE`/codes, and agree on normalization while preserving roots. [Directory task](Sources/TwinCAT.OpenFramework.FileSystem/Tasks/Directory/CreateDirectoryIfNotExists.TcPOU#L198)

## Related Samples readability findings · 2026-12-01

- **P2/P3 — `SPEED_CORRECTION_PERCENT` and `LightsStateName` in `Samples`.** ±30 % HMI / ±20 % analog controller limits and `STRING(32)` for `LightsStateName` are implemented in `Samples`; XAE/Watch/ADS verification of both signs, limits, and full phase names on the target remains open.

## Documentation link check · 2026-12-07

- **P3 — two links in `Guides/WorkflowConstruction.md` point to moved files. Confirmed statically, confidence high.**
  The guide references `../Sources/TwinCAT.OpenFramework.Workflow/Workflow/IWorkflowLifecycle.TcIO` and
  `../Sources/TwinCAT.OpenFramework.Samples/Workflow/Classes/MoveFromToActivity/MoveFromToActivity.TcPOU`, which no longer exist.
  The current locations are `Sources/TwinCAT.OpenFramework.Workflow/IWorkflowLifecycle.TcIO` and
  `Sources/TwinCAT.OpenFramework.Samples/DynamicWorkflow/Classes/MoveFromToActivity/MoveFromToActivity.TcPOU`.
  Update both paths and re-check the remaining guide links after the move.

## Reset interlock follow-ups · 2026-12-22


- **P3 — repeated reset interlock evaluation cost.** Location: `AutomationComponent.TcPOU` `checkResetInterlocksSubtree` and `BranchAutomationComponent.TcPOU` `Reset` rechecks. Scenario: a chain of `n` enabled STOPPED components with interlocks still has repeated whole-subtree checks after branch hooks, and each child rechecks its own subtree. Path construction and the duplicate per-child precheck are now removed, so deep-tree cost is lower but no target WCET measurement exists. Recommendation: measure on Build 4026 and accept or document the remaining cost. Priority: low. Confidence: high (static count); status: optional measurement.
