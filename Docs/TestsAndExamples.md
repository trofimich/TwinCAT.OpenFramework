# OpenFramework usage examples and internal tests

## Plan step 6 — short public API examples

`BorrowedListExample`, `CyclicTimerTaskExample`, `CheckDirectoryExample`, `TextFileExample`,
`ExceptionSnapshotExample` and `JsonConfigurationExample` are connected to `HowTo`. The examples run independently in a
cyclic task; file operations start on an explicit request from Watch. Every setup and its results are described in the
[HowTo README](../Sources/TwinCAT.OpenFramework.HowTo/README.md). The required libraries are linked to the HowTo
project. Previous library resolutions are preserved. Compilation and execution of the examples are deferred.

The split of the file regressions was checked against `DirectoryTest` and `FileContentManagerOperationsTest`:
text creation/reading, the read-only error, write cancellation and reuse already run as separate leaf scenarios.
The fixtures use separate directories. In Samples, `DemoWorkflowController` (`AddChildActivity`, `SetRootActivity`,
`RequestStart`), `IntersectionController.AssignPlugins` and the cyclic `Runner.Execute` were verified.
Practical steps for `Workflow` and `Intersection` remain in `Guides` and `Samples`.

Updated **2026-11-19** (agreed project layout of the solution).

## Agreed project layout

1. **`TwinCAT_OpenFramework_HowTo`** — short runnable learning examples of direct public API use, without depending on
   test frameworks inside the examples themselves (except demonstrations of the `Testing` library, such as
   `HowTo/Testing/*`). Already contains:
   - `IO/IOModelsExample.TcPOU` — a self-contained example of binding and reading `EL3001_EX`.
   - `Testing/*` (`SingleCycleTestExample`, `MultiCycleTestExample`, `GroupedTestExample`, etc.).
   - Short examples of `FileSystem`, `Tasks`, `Collections`, `Exceptions` and `JSON` are listed above.
2. **`TwinCAT_OpenFramework_Samples`** — complete application demonstrations:
   - `Intersection/` (`IntersectionController`, `TrafficLight`, `TerminalModels`, `HmiIntersectionController`) — a
     controlled intersection with HMI and policies.
   - `Workflow/` (`DemoWorkflowController`, `DemoWorkflow`, `MoveFromToActivity`) — building and executing a dynamic
     scenario.
   - `StaticWorkflow/` (`PackagingStation`, `WeighBoxActivity`) — a static Workflow of a packaging station with
     visualization.
3. **`TwinCAT_OpenFramework_Tests`** — unit and regression tests based on `TwinCAT_OpenFramework_Testing`
   (`TestRunner<N>`, `TestGroup<N>`, `SingleCycleTest`, `MultiCycleTest`). The contracts of the test framework itself
   are verified by the independent `TestRunnerContractTest`.

## Samples · Packaging Station

The `Build` method connects nodes from the `PackagingStation` fields and sets the root after configuration.
During assembly, child lists and variable declarations allocate dynamic memory.
[PackagingStation.Build](../Sources/TwinCAT.OpenFramework.Samples/StaticWorkflow/Classes/PackagingStation.TcPOU#L130)

In a running Samples, open `MainVisualization` and switch to **Static workflow**.
The **Dynamic workflow** tab opens the dynamic demo.
In the **Next box** group, select the **Readable barcode** or **Unreadable barcode** radio button.
The choice sets the mode of the next box. Press **Start/Resume**. On the diagram the box travels within 2 s
from the infeed to the scales and the scanner, where it stops for the measurement time.
From the start of weighing, at a 10 ms PLC cycle, the weight stabilizes in about
1.2 s at **1250 g**, and the scanner responds after about 8 s of active time.
From the scales to the exit the box moves for 2 s. First it reaches the junction along the middle lane.
With a readable code it rises to the printer and proceeds
to **Dispatch**. With an unreadable code, a diverter sends it down to the **Reject lane**.
At the **Dispatch** exit the box carries a label mark. The **Box result** field shows **Label printed**,
and **Label / reject reason** contains **PKG-4026 / 1250 g**. At the **Reject lane** exit the box is unlabeled, the
result is **Rejected**, and the reason is **Unreadable barcode**.
The **Workflow status** line shows the execution state, for example **Workflow status: Completed**.

**Suspend** stops the box at its current position. After **Start/Resume** it continues from the same place.
**Cancel** brings the active run to **Cancelled** and leaves the box in place on the diagram. After completion or
cancellation, **Reset** returns it to the infeed. Switching tabs does not affect execution.
Weighing, scanning, printing and rejection use simulated data.
For changes that relocate assembled nodes, choose a full download of Samples. The static graph keeps
references between nodes and requires reinitialization after relocation.
[Static graph limitation](../Guides/WorkflowConstruction.md#an-interrupted-build)

The target ADS check is run from Windows PowerShell 5.1 against an isolated running Samples in the **Ready** state,
with the standard 10 ms PLC cycle and without simultaneous commands from the visualization.
Pass the path to `TwinCAT.Ads.dll` for .NET Framework 4.x
with the `-AdsAssembly` parameter. For a remote target, add `-AmsNetId`. The default Samples port is 866.
[PackagingStationTest.ps1](../Sources/TwinCAT.OpenFramework.Samples/StaticWorkflow/PackagingStationTest.ps1)

## Tests auto-start in TwinCAT XAE

After initialization of the Tests application, the main tree and the independent test-runner contract suite
run automatically once. The main runner prints `[TOF_Testing] Starting` and `[TOF_Testing] Finished` using the default `TOF_Testing.Parameters.REPORT_PREFIX`.
In Watch, `MAIN.TestAutomationUnit.TestsFinished` becomes `TRUE` after both suites finish,
and `MainTestExitCode` and `ContractTestFailures` show their results.
To disable the temporary auto-start, change `TestAutomationController.AUTO_START_TESTS` to `FALSE`.

<a id="full-test-run-ads"></a>

## Full Tests run over ADS

For a separate full run over the local ADS port 864, generate a new UUID. While the auto-start is in progress,
the CLI waits for readiness within its own timeout. Both suites under this UUID start after the PLC
confirmation. Run the command in PowerShell from the repository root.

```powershell
$testRunId = [guid]::NewGuid().ToString('D')
dotnet run --project tools/OpenFramework.TestCli -- --run-id $testRunId --start --junit artifacts/junit.xml
```

For an already confirmed run, pass its `--run-id` and omit `--start`. `--junit` can be
omitted if only the process code is needed. Code `0` means both suites succeeded, `1` means
a test failure, `2` means a crash, a timeout, a protocol error or an unavailable run.
Repeating the same active ID returns the current confirmation. Another ID during a run that has a `RunId`
receives `Busy`. If a finished run is replaced before the read completes, the CLI exits with code `2` and without a
JUnit file.

`RepeatMainTestsRequest` from Watch remains a diagnostic repeat of the main tree after a normal
completion. It makes the previous full result unavailable. For isolated OOM scenarios,
finish the full run first, and start a new ADS run after reinitialization.

## Requirements for learning examples and tests

- **Simple example (`HowTo`)**: one learning goal, direct public calls without hiding logic in abstract wrapper
  helpers, preserving the real responsibilities of the caller (lifetime, cyclic `Execute`, handling failures/closing
  resources) and no injection of synthetic faults or test assertions inside the example itself.
- **Testing `FileSystem` (Block 3.2 task)**:
  - split the monolithic `DirectoryTest` and `FileContentManagerTest` into narrow public API checks
    (`DirectoryExistsTest`, `DirectoryCreationTest`, `DirectoryRemovalTest`, `FileReadWriteTest`) and separate
    internal regressions (cancellation, failure cleanup, resource lifetime, restart, result guards);
  - ensure path isolation (already partly done through `FileTestRoot` / `FileTestDirectory` and owned directories),
    use typed enums instead of numeric stages (`stage=1/2/3`), and do not treat `STOPPED` as proof that the server
    file handle is physically closed.

The current implementation status and next actions are in the [project status summary](../Audit/STATUS.md) and
[validation.md](../Audit/VALIDATION.md).

## 2026-11-30. Task simplification

In `HowTo`, the `SimpleTaskExample` example starts a task that implements only `OnRunning`. In `TextFileExample`,
the owner requests cancellation and reads both diagnostics after the multi-step stop completes.
The file regressions separately observe cancellation before the open is submitted, late success, late error and
write cancellation. Physical closing is confirmed by a separate check on the target.
[Examples](../Sources/TwinCAT.OpenFramework.HowTo/README.md) · [Acceptance checks](../Audit/VALIDATION.md#task-lifecycle-simplification)

## 2026-11-24. Audit of all HowTo examples for a newcomer

Coverage — 10 example programs, 7 helper FBs in Testing, MAIN, PlcTask, CurrentNamespace, the generated
version GVL, object registration and library references in plcproj and the README. Declarations, methods,
properties, links between objects and the corresponding library contracts were reviewed. Binary artifacts,
actual library resolution in XAE, execution on the PLC and physical I/O were not checked.

| Example | Assessment and result |
| --- | --- |
| IO/IOModelsExample.Execute | Observation defect. If the first valid call already has InputToggle=TRUE, the previous code compared it with the initial FALSE and reported a transition. A previous-sample flag was added. The first call establishes the baseline, after that the comparison stays between adjacent cycles. Status bits are signed. |
| FileSystem/TextFileExample.startOperation | The read and write branches duplicated Reset, Timeout and Enqueue. The selected operation corresponds to IFileContentTask. The manager keeps the role of the single file owner and queue executor. Queue cleanup after a failed Start, the read result and diagnostics are preserved. The README walks through writing and reading back. |
| Testing/SingleCycleTestExample | The standard PlcTask → MAIN → Execute route was missing from the examples table. The README leads from AdditionTest.ExecuteTest to AdditionTestRunner and the result of a single test. The typed ThatDInt assertion accepts the expression directly. |
| Testing/MultiCycleTestExample | TimerDelayTest retains TON between cycles, resets it before and after the start, and relies on the base test deadline. An unused namespace field was removed, and one duration is set for both TON and the check. BUSY/DONE and the link to TimerDelayTestRunner are described. |
| Testing/GroupedTestExample | BasicTestRunner → BasicTestGroup → AdditionTest and TimingTestGroup → TimerDelayTest. Children arrays reference their own constant instances, the root has parent=0, and nested elements have their own group. The expected two results and links to all levels were added. |
| Collections/BorrowedListExample | One constant INT survives a list write-read. To demonstrate borrowing, it is enough to change 42 to 7 and see the result without adding again. Watch symbols are clarified. |
| Exceptions/ExceptionSnapshotExample | GetLastException and ToError execute before the task memory is cleaned. It is described which message remains in the next cycle. |
| JSON/JsonConfigurationExample | BeginDocument opens the root object, EndDocument closes it. The node is read before a repeated Parse. The README shows the document field, the value after reading and the success flag. |
| Tasks/CyclicTimerTaskExample | Reset prepares the timer for a repeated Start. Cancel only requests a stop; Execute continues until Stopped. The README has separate passes for interval completion and cancellation. |
| FileSystem/CheckDirectoryExample | Execute services the check until stop. The comparison of a directory with a regular file is described: both checks can succeed, but DirectoryExists differs. On error, StopMessage should be read. |

A common diagnostics error: CurrentNamespace.Name contained TOF_Tests, although the project DefaultNamespace is TOF_HowTo.
The value was fixed for 15 POUs that return a reference to this GVL. Public signatures and the standard task
display are preserved. The unfinished part is the HowTo build and a manual walkthrough of the README; individual
regression scenarios are recorded in validation.md. There are no open contract questions for these edits.

### Three additional HowTo examples

Three separate programs without hardware bindings were added. The README shows the input data and the observable
result for each. The programs are registered in HowTo; for scaling, a reference to Devices.IO was added
following the Samples pattern. The standard launch through MAIN and the remaining examples are preserved.

- BuildDiagnosticMessageExample compares two results from identical fragments. Short strings are identical,
  and on overflow only ConcatFit255 marks truncation with an ellipsis.
- ScaleAnalogInputExample demonstrates static calibration and result saturation at both limits.
  The input and limits use INT16. This is a simulated scale, separate from the EL3001 PDO model.
- SequentialTaskQueueExample demonstrates FIFO, the transition to stop after the last timer and a repeated
  start. The program owns two constant instances. The queue borrows them, manages their lifetime
  and clears the entries before the next submission. After a failed submission the program removes the entries.

The scenarios for a standard launch in XAE are recorded in validation.md. The build and execution are awaited from
the owner.

## 2026-11-25. Public properties and fields of HowTo

The declarations and getters of all seven FBs registered in HowTo, the inheritance chains in Testing and Core,
and the references to outputs in the repository were checked. For an adjacent check, the properties of all
14 PROGRAMs were reviewed. The status was obtained by reading the source code. The build, Watch and ADS on a live
target are left for verification in XAE.

| FB in HowTo | Result |
| --- | --- |
| AdditionTestRunner, BasicTestRunner, TimerDelayTestRunner | Inherit IObject through TestRunner and Object. The Root field in VAR_OUTPUT exposes their own root instance. In the repository, Root is used when initializing the Children array of the respective runner. The _Children field is available through the monitoring getter Children, but the field itself has no hide. |
| BasicTestGroup, TimingTestGroup | Nested instances are private. The Children getter has monitoring, and the _Children field has no hide. |
| AdditionTest, TimerDelayTest | Their own declarations follow the rule. There are inherited remarks on TestCase and MultiCycleTest. |

For the three runners it is enough to move Root into a private `_Root` and keep registration through Children.
A search for references to Root from other repository objects found no matches. External code that uses Root
will need to switch to Children. All five Children implementations should add hide to `_Children`.
A manual check after these changes should confirm the same results of the three examples in the order
SingleCycleTestExample, MultiCycleTestExample, GroupedTestExample — 1, 1 and 2 passed tests.

The inherited remarks concern the Testing library. TestRunner.CHILD_COUNT, TestCase._Assert, _Outcome,
_FailureMessage, _Elapsed, _CycleCount and MultiCycleTest._Timeout duplicate the corresponding monitoring
properties in Watch. At the time of the review, the first read of `TestGroup.TotalTestCount` could bypass nested
groups and write the cache.

In the adjacent PROGRAMs, 10 `_ClassName` fields lack hide despite the existing monitoring property ClassName.
In IOModelsExample, the four properties BindingsConfigured, InputValid, InputUpdated and Voltage lack
monitoring, and the corresponding fields lack hide. If the display of these properties is fixed, update the Watch
names in the README for IOModelsExample. The PDO binding symbols from the declaration of this example are separate.

### Fixes

The three runners keep `_Root` in a private `VAR`. All five `Children` implementations hide `_Children`.
In 10 programs `_ClassName` is hidden. `IOModelsExample` shows the properties in Watch, and the README uses
their public names. In the Testing base classes, `hide` was added to fields already represented by properties.

`TestGroup.TotalTestCount` before the first successful `PrepareForRun` counts without caching.
`PrepareForRun` stores the count after preparing the children. Subsequent reads return the stored value,
including zero. The `checkIndexedChildren` scenario expects two leaves before preparation, an exception for a missing
slot, and again two leaves after the slot is restored, both before and after a successful `PrepareForRun`.
[Verification status](../Audit/VALIDATION.md#total-test-count-cache-2026-12-03).
