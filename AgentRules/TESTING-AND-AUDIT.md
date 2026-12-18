# Testing and audit

## Tests and Samples

- Place unit tests in `Sources/TwinCAT.OpenFramework.Tests/Tests/<Area>/` named `<Subject>Test`, built on
  `TwinCAT.OpenFramework.Testing` (`SingleCycleTest` or `MultiCycleTest`) and registered in the fixed `ITestElement`
  arrays exposed by `Children` on `TestRunner<N>` and `TestGroup<N>`. Test the testing framework itself via
  `TestRunnerContractTest` (advanced directly by `TestAutomationController`). Place usage examples in `Samples` and
  `HowTo` per [TestsAndExamples.md](../Docs/TestsAndExamples.md).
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
- Cover new behavior and fixed defects with tests as a separate micro-step (include them in the plan, as plan approval
  authorizes them) and note checks left for the owner. If the framework cannot cover a case, state the limitation in the
  plan. Document non-trivial fixture or coverage decisions in a comment beside the test, and queue all unexecuted owner
  checks (build/tests or manual checks) in `Audit/VALIDATION.md`, removing each entry once confirmed.
- Never call `FB_init` or `FB_exit` explicitly in ST tests (`FB_init` re-runs compiler zero-initialization, and explicit
  `FB_exit` is unsupported); test `FB_reinit()` and `Rebind`/`OnReinit*` paths in unit tests, and queue
  `bInCopyCode = TRUE` copy-relocation checks in `Audit/VALIDATION.md`.

## What "Perform an Audit..." Means

- Define scope boundaries and inspect every in-scope declaration, internal helper, test, and sample, tracing
  dependencies, inheritance, callbacks, and call sites in full (never limit review to public APIs or spot checks).
- Check contract existence, completeness, consistency, and compliance per [DESIGN.md](DESIGN.md) (flagging missing or
  ambiguous contracts separately); evaluate design, APIs, algorithms, normal/edge/error paths, state transitions,
  invariants, ownership/leaks, and cross-task timing/concurrency per [TWINCAT.md](TWINCAT.md) with concrete
  consequences; and assess test/sample quality and coverage gaps.
- Report scope, uninspected/unverified areas, overall assessment, and findings by criticality (location, issue,
  scenario/proof, impact, backward-compatible recommendation), separating confirmed defects from risks, open questions,
  and optional improvements. End with prioritized next actions, required owner decisions, and recommended verifications;
  never call a partial audit complete.
