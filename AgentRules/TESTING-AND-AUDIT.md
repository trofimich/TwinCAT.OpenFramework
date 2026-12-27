# Testing and audit

## Tests and Samples

- Place unit tests in `Sources/TwinCAT.OpenFramework.Tests/Tests/<Area>/` named `<Subject>Test`, built on
  `TwinCAT.OpenFramework.Testing` (`SingleCycleTest` or `MultiCycleTest`) and registered in the fixed `ITestElement`
  arrays exposed by `Children` on `TestRunner<N>` and `TestGroup<N>`. Test the testing framework itself via
  `TestRunnerContractTest` (advanced directly by `TestAutomationController`). Place usage examples in `Samples` and
  `HowTo` per [TestsAndExamples.md](../Docs/TestsAndExamples.md).
- Keep tests and fixtures minimal and direct: prefer `SingleCycleTest` over `MultiCycleTest` unless multi-cycle
  progression is part of the contract, and avoid custom test mini-frameworks, deep helper hierarchies, or redundant
  combinatorial cases exercising the same execution path.
- Before adding or reviewing a scenario, identify its documented contract, required initial state, target regression,
  and nearby boundary/coverage gaps. Keep scenarios runnable on a fresh fixture and repeatable after runner reset by
  restoring mutable state and shared services between runs (steps within one scenario may depend on earlier steps);
  document if application reinitialization or a dedicated task is required.
- Derive expected outcomes from the contract and explicit inputs (including boundaries, invariants, and failure paths),
  never weakening tests to accommodate an implementation. Observe timing, serialization, and external effects
  independently when reusing implementation logic could reproduce the defect.
- Fail when required observations are skipped, add positive controls for fault injection when an unexecuted operation
  could otherwise pass, bound cyclic waits, verify completion before reading final results, and include the scenario and
  failed condition in diagnostics.
- Complete cleanup before reporting test completion (or use an independent cleanup driver), report cleanup failures
  without masking the primary failure, and verify contracted physical native release independently.
- State test-framework coverage limitations in the plan, comment non-trivial fixture or coverage choices beside the
  test, and queue unexecuted build/test or manual checks in `Audit/VALIDATION.md`.
- Never call `FB_init` or `FB_exit` explicitly in ST tests (`FB_init` re-runs compiler zero-initialization, and explicit
  `FB_exit` is unsupported); cover `FB_reinit()` and `Rebind`/`OnReinit*` paths in unit tests, and queue
  `bInCopyCode = TRUE` copy-relocation checks in `Audit/VALIDATION.md`.

## What "Perform an Audit..." Means

- Define scope boundaries and inspect every in-scope declaration, internal helper, test, and sample, tracing
  dependencies, inheritance, callbacks, and call sites in full (never limit review to public APIs or spot checks).
- Verify compliance with [DESIGN.md](DESIGN.md), [ST-STYLE.md](ST-STYLE.md), and [TWINCAT.md](TWINCAT.md) across normal,
  edge, and error paths with concrete consequences — flagging missing or ambiguous contracts separately — and assess
  test/sample quality and coverage gaps.
- Report scope, uninspected/unverified areas, overall assessment, and findings ordered by criticality using the
  [AGENTS.md](../AGENTS.md#scope-and-design) finding fields and categories, ending with prioritized next actions,
  required owner decisions, and recommended verifications; never call a partial audit complete.
