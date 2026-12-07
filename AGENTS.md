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

- Communicate with the owner in Ukrainian unless requested otherwise.
- Write code, comments, identifiers, commit messages and DocGen in English. Keep local journals in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs verifications.
- Agreed plan/contract: owner-approved in chat or recorded with approval evidence. A contract alone does not
  authorize implementation; existing implementation authorization remains valid across steps and chats.
- Try method: any method starting with `Try`, regardless of case or visibility; no exception may escape.
- Terminal OOM: failed dynamic allocation after which normal execution cycles must not continue.
- Fatal allocation latch: application-wide flag set by `DynamicMemoryManager.RaiseAllocationFailure` before raising;
  `RaiseIfAllocationFailed` throws while set. Only application reinitialization clears it, never manual reset.

## Scope, design and human understanding

- Keep each change focused on one logical objective and reviewable in small completed steps. Preserve owner changes.
  Separate independent refactoring, optimization and behavior changes; do not bulk-edit unrelated code or formatting.
- Before complex implementation, explain the problem/root cause, intended behavior, contracts/invariants, approach,
  alternatives, risks and verification criteria. Obtain decisions for new behavior or public API changes not already
  authorized; continue independent agreed work. Do not repeatedly seek approval for an already agreed plan.
- Fix issues necessary for correctness within the authorized task. Record independent defects, risks and useful
  improvements in `BACKLOG.md`, checking duplicates first. Include location, scenario/evidence, impact, recommendation,
  priority and confidence; distinguish confirmed defects, hypotheses and optional improvements. Explain a necessary
  scope expansion before dependent changes; do not silently turn a task into a repository-wide refactor.
- Add and implement a companion interface whenever callers need to check at runtime whether an FB supports a
  specific role. TwinCAT checks interface compatibility through `__QUERYINTERFACE` and has no equivalent runtime
  check for FB classes. Follow the [interface design rules](AgentRules/DESIGN.md#architecture--design).
- Prefer the simplest maintainable solution satisfying the contract. Explain non-obvious algorithms and tradeoffs;
  justify extra complexity or optimization with a concrete need and expected benefit.
- Match human review depth to risk: memory/ownership, lifecycle, cross-task synchronization and PLC timing require
  explicit mechanism and invariants; algorithms require complexity and edge cases; routine edits need outcome checks.
  Identify the few critical code locations the owner should inspect and useful technical insights without forcing
  a tutorial. Use a learning/collaboration mode when requested.
- Preserve settled decisions unless new evidence or explicit instructions justify reopening them. When intent or
  contracts conflict, ask a concrete question before dependent edits and continue independent work.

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
  tests to accommodate an implementation. Add relevant regression coverage with code changes per the testing rules;
  report coverage gaps and checks the owner still needs to run.

## Self-review and completion report

After each code change, review the following with `PASS`, `FAIL`, `UNKNOWN` or `N/A` and brief evidence:

1. Original problem solved; solution and scope are as simple as the contract allows.
2. Contracts, invariants, compatibility and intended behavior preserved or explicitly approved to change.
3. Boundary/failure paths, cleanup, ownership, lifetime and cross-task access handled.
4. Time/memory costs, dynamic allocation and potentially unbounded operations identified; PLC determinism assessed.
5. Tests check intended behavior independently; executed checks and their revision/results distinguished from plans.
6. Assumptions, remaining findings and critical human-review locations disclosed; rollback/localization understood.

Distinguish reasoning, static review, compilation and runtime evidence. Never claim the owner understood/reviewed
something or that another agent independently reviewed it without evidence. Self-review is not independent review;
recommend a separate review for high-risk work and report when it has not occurred. Resolve in-scope confirmed
failures before declaring completion; leave unexecuted verification `UNKNOWN`, not `PASS`.

In Ukrainian, report purpose/result, changed files and why, relevant compatibility and algorithm implications,
verification/evidence, remaining risks/decisions and human-review pointers. Scale detail to risk; for documentation-only
work summarize relevant checks and mark code/runtime concerns inapplicable. Show code only when it explains a specific
issue or choice. State how to isolate or revert the change without performing an unauthorized Git rollback.
