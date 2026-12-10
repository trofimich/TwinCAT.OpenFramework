# Testing and audit

## Tests and Samples

- Place unit tests in `Sources/TwinCAT.OpenFramework.Tests/Tests/<Area>/` named `<Subject>Test`. Build general
  regression suites on `TwinCAT.OpenFramework.Testing` (`SingleCycleTest` or `MultiCycleTest`) and register every new
  test or group in the fixed `ITestElement` arrays exposed by `Children` on `TestRunner<N>` and `TestGroup<N>`. Test
  the testing framework itself with `TestRunnerContractTest` (advanced directly by `TestAutomationController`) so
  fixture runners are evaluated independently.
- Before adding or reviewing a scenario, identify its documented contract, required initial state, concrete target
  regression, and nearby coverage or boundary gaps.
- Make scenarios runnable on a fresh fixture and repeatable after runner reset by restoring mutable fixture state and
  shared services between runs (steps within one multi-step scenario may depend on earlier steps). Document if
  application reinitialization or a dedicated task is required.
- Derive expected values from the contract and explicit inputs; observe timing, serialization, and external effects
  independently when reusing implementation logic could reproduce the same defect.
- Fail if required observations are skipped, and add positive controls for fault injection when an unexecuted operation
  could otherwise pass. Bound cyclic waits, verify completion before reading final results, check failure paths and
  invariants, and report the scenario and failed condition in diagnostics.
- Finish cleanup before reporting test completion (or use an independent cleanup driver), report cleanup failures
  without masking the original failure, and verify physical native release independently when contracted.
- Cover new behavior and fixed defects with tests within the task (as a separate micro-step during incremental work;
  include them in the plan, as plan approval authorizes them). If the framework cannot cover a case, note the
  limitation in the plan and propose a manual check for `Audit/VALIDATION.md`. Record notable coverage decisions and
  authorized isolated mutation-check results in the thematic journal.
- Never call `FB_init` or `FB_exit` explicitly in ST tests (`FB_init` re-runs implicit compiler zero-initialization,
  and explicit `FB_exit` calls are unsupported); exercise `FB_reinit()` and explicit `Rebind`/`OnReinit*` paths in
  unit tests, and record `bInCopyCode = TRUE` copy-relocation checks in `Audit/VALIDATION.md`.
- Place usage examples in `TwinCAT.OpenFramework.Samples` and `TwinCAT.OpenFramework.HowTo` per the split in
  `Docs/TestsAndExamples.md`.

## What "Perform an Audit..." Means

- Define scope boundaries and inspect every in-scope declaration, internal helper, test, and sample. Trace
  dependencies, inheritance, callbacks, and call sites as deeply as needed — never limit review to public APIs or spot
  checks.
- Check contract existence, completeness, consistency, and code compliance per "Documentation and Contracts" (noting
  missing or ambiguous contracts separately), and evaluate design, APIs, and algorithms per "Architecture & Design"
  with concrete consequences.
- Inspect normal, edge, and error paths for invalid state transitions, broken invariants, resource/memory leaks,
  mishandled failures, object-interaction bugs, and cross-task concurrency/timing issues; assess test/sample quality
  and critical coverage gaps.
- Report scope, uninspected/unverified areas, overall assessment, and findings by criticality (location, issue,
  scenario/proof, impact, backward-compatible recommendation), separating confirmed defects from risks, open questions,
  and optional improvements. End with prioritized next actions, required owner decisions, and recommended
  verifications — never call a partial audit complete or equate static review with test/runtime execution.
