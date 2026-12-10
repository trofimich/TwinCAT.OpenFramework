# OpenFramework: Working Rules

These instructions apply to the entire repository, including tests and samples. The owner's latest explicit
instruction takes precedence. Target: TwinCAT 3.1 Build 4026. Platform behavior recorded in the specialized rules
is owner-confirmed; do not override it based on documentation or assumptions.

## Required context

All paths below are relative to the repository root. Before planning, editing, or reviewing dependent work, read
the relevant files in full; they are mandatory instructions, not optional background:

| Work | Required rules |
| --- | --- |
| Design, APIs, contracts, documentation | `AgentRules/DESIGN.md` |
| ST code, names, formatting | `AgentRules/ST-STYLE.md` |
| PLC code, memory, exceptions, lifecycle, XML/project files | `AgentRules/TWINCAT.md` |
| Tests, samples, audits, verification planning | `AgentRules/TESTING-AND-AUDIT.md` |

For comprehensive code audits, read all four. Read applicable nested instructions as well. Report missing mandatory
rules and pause only dependent work. Tools that do not load `AGENTS.md` automatically must be explicitly directed
to read it; directory names alone do not load instructions.

## Repository layout and persistent knowledge

| Path | Purpose |
| --- | --- |
| `AGENTS.md`, `AgentRules/` | Global workflow and specialized rules, version-controlled |
| `BACKLOG.md` | Single persistent backlog of tasks and unrelated findings |
| `Docs/ARCHITECTURE.md` | Architecture map; read before architectural work |
| `Docs/Decisions/` | Recorded decisions and their context; read relevant topics before changing contracts |
| `Docs/DocGen.md`, `Docs/TestsAndExamples.md` | Documentation reference and test/example split |
| `Audit/README.md` | Index of local working materials |
| `Audit/STATUS.md`, `Audit/PLAN.md` | Handoff state and active agreed plan |
| `Audit/VALIDATION.md` | Pending checks and actual verification evidence |
| `Audit/Reports/`, `Audit/History/` | Detailed local audit journals and historical reports |
| `Sources/`, `Concepts/`, `Guides/` | Existing sources, concepts, and usage guides |
| `README.md`, `TECHNICAL_DESCRIPTION.md`, `Tags.txt` | Public entry, capability overview, and publication tags |
| `tools/` | Developer utilities outside the PLC rules; change only on explicit instruction |
| `OpenFramework.TestCli` | C# CLI that reads PLC test results over ADS; keep its CLI contract and exit codes |
| `CompiledLibraries/` | Compiled library artifacts (build output; Git-ignored) |
| `Icons/`, `Screenshots/` | Images referenced by README and guides |

`Audit/` is local and Git-ignored; a fresh checkout may lack it. Initialize working files only when needed;
never invent missing decisions or results. Consult its index, status, validation, relevant journals and `BACKLOG.md`
when continuing work; cross-check historical claims against current files and revision. Missing local context
blocks only work that depends on it.

Keep approved durable decisions in `Docs/Decisions/`, with date, scope, rationale and known alternatives when recorded.
Distinguish proposals, accepted decisions, implementation and verification status. Do not promote a proposal merely
because it appears in a journal. Keep detailed API contracts beside declarations. Record general technical rules in
the relevant `AgentRules/` file; keep this entry point short. Update designated files instead of creating competing
TODO/backlog/status documents. Update status after meaningful milestones with objective, completed work, pending
work, decisions, verification evidence and the next action. An agreed plan belongs in `Audit/PLAN.md`; historical
plans may remain in journals with links, not competing active copies.

## Language and terms

- Communicate with the owner in Ukrainian unless requested otherwise. Reply as concisely as possible: no intros,
  filler, or unrequested reports. When clarification is needed, ask at most 2 key questions, one sentence each.
- Write code, comments, identifiers, commit messages and DocGen in English. Keep local journals in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs verifications.
- Agreed plan/contract: owner-approved in chat or recorded with approval evidence. A contract alone does not
  authorize implementation; existing implementation authorization remains valid across steps and chats.
- Try method: any method starting with `Try`, regardless of case or visibility; no exception may escape.
- Terminal OOM: failed dynamic allocation after which normal execution cycles must not continue.
- Fatal allocation latch: application-wide flag set by `DynamicMemoryManager.RaiseAllocationFailure` before raising;
  `RaiseIfAllocationFailed` throws while set. Only application reinitialization clears it, never manual reset.

## Scope, design and human understanding

- Work in micro-steps: unless batch execution is explicitly requested, implement one small unit at a time (e.g. one
  small function/method of ~15–30 lines or one narrow edit, without creating many files at once) and pause for owner
  check before proceeding.
- Write the simplest possible code satisfying the contract. Do not add functions, members, patterns, abstractions, or
  handling not explicitly requested (beyond mandatory contract and TwinCAT safety rules). Do not rewrite existing code
  without direct need; preserve owner changes and separate refactoring, optimization, and behavior changes.
- Obtain owner decisions for new behavior or public API changes not already authorized, stating contracts or tradeoffs
  briefly (deep analysis only when complex or requested). Continue independent agreed work without re-asking approval.
- Fix issues necessary for correctness within the authorized task. Record independent defects, risks and useful
  improvements in `BACKLOG.md`, checking duplicates first. Include location, scenario/evidence, impact, recommendation,
  priority and confidence; distinguish confirmed defects, hypotheses and optional improvements. Explain a necessary
  scope expansion before dependent changes; do not silently turn a task into a repository-wide refactor.
- Add and implement a companion interface whenever callers need to check at runtime whether an FB supports a
  specific role. TwinCAT checks interface compatibility through `__QUERYINTERFACE` and has no equivalent runtime
  check for FB classes. Follow the [interface design rules](AgentRules/DESIGN.md#architecture--design).
- Match human review pointers to actual risk (memory/ownership, lifecycle, cross-task synchronization, PLC timing, or
  non-obvious algorithms) without forcing a tutorial or verbose report. Use a learning/collaboration mode when requested.
- Preserve settled decisions unless new evidence or explicit instructions justify reopening them. When intent or
  contracts conflict, ask a concrete one-sentence question before dependent edits and continue independent work.

## Execution and verification

- An audit request authorizes analysis/reporting only. Code and contract edits require separate authorization.
- Continue unfinished steps of an active agreed plan across chats; do not replay completed/reverted changes or
  duplicate journal history without a new owner instruction.
- Without explicit owner authorization, do not run compilation/builds, test suites, PLC runtime, hardware activation,
  XML validation, check scripts or DocGen generation. Reading/searching are permitted. Evidence applies only to its
  recorded revision; valid XML is not proof of ST compilation.
- Git read-only operations (`status`, `diff`, `log`, `show`) are permitted. Do not stage, commit/amend, push,
  reset, checkout, restore or stash without direct owner instruction.
- Define tests from contracts and independent expected outcomes, including boundaries/failure paths. Do not weaken
  tests to accommodate an implementation. Add relevant regression coverage per the testing rules (as a dedicated
  micro-step during incremental work) and note checks the owner still needs to run.

## Self-review

Before concluding any code change, silently verify items 1–6 internally (do not output this checklist or a boilerplate
report unless requested):

1. Original problem solved; solution and scope are as simple as the contract allows.
2. Contracts, invariants, compatibility and intended behavior preserved or explicitly approved to change.
3. Boundary/failure paths, cleanup, ownership, lifetime and cross-task access handled.
4. Time/memory costs, dynamic allocation and potentially unbounded operations identified; PLC determinism assessed.
5. Tests check intended behavior independently; executed checks and their revision/results distinguished from plans.
6. Assumptions, remaining findings and critical human-review locations identified; rollback/localization understood.

Distinguish reasoning, static review, compilation and runtime evidence; never present unexecuted verification as passed
or claim independent/owner review without evidence. Resolve in-scope confirmed failures before finishing. Keep replies
minimal (state only the step outcome, next micro-step, and any real risk, unverified assumption, or critical review
pointer); output detailed reports only for audits or when explicitly requested.
