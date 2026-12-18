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

For comprehensive code audits, read all four. Read applicable nested instructions, report missing mandatory files
(pausing only dependent work), and direct subagents to read `AGENTS.md`.

## Repository layout and persistent knowledge

| Path | Purpose |
| --- | --- |
| `AGENTS.md`, `AgentRules/` | Global workflow and specialized rules, version-controlled |
| `BACKLOG.md` | Single persistent backlog of tasks and unrelated findings |
| `Docs/ARCHITECTURE.md` | Architecture map; read before architectural work |
| `Docs/Decisions/` | Recorded decisions and their context; read relevant topics before changing contracts |
| `Docs/Glossary.md`, `Docs/DocGen.md`, `Docs/TestsAndExamples.md` | Shared vocabulary, DocGen reference, and test/example split |
| `Audit/README.md` | Ephemeral buffer guide and templates |
| `Audit/PLAN.md` | Active plan and cross-session/agent handoff state (deleted when finished) |
| `Audit/VALIDATION.md` | Queue of pending Build 4026 owner checks for recent changes (deleted when empty) |
| `Audit/Reports/` | Temporary detailed reports during a large audit (deleted once resolved/triaged) |
| `Sources/`, `Concepts/`, `Guides/` | Existing sources, concepts, and usage guides |
| `README.md`, `TECHNICAL_DESCRIPTION.md`, `Tags.txt` | Public entry, capability overview, and publication tags |
| `Tools/` | Developer utilities outside PLC rules (change only on explicit instruction; preserve `Tools/OpenFramework.TestCli` CLI contract and exit codes) |
| `CompiledLibraries/` | Compiled library artifacts (build output; Git-ignored) |
| `Icons/`, `Screenshots/` | Images referenced by README and guides |

`Audit/` is local, Git-ignored, and ephemeral (overwrite-or-delete; when idle, only `Audit/README.md` remains).
Initialize its files only when needed and never invent missing decisions or results. When continuing work, consult
`Audit/` (`README.md`, `PLAN.md`, `VALIDATION.md`, any active `Audit/Reports/`) and `BACKLOG.md`, cross-checking claims
against the base revision and current files; missing local context blocks only dependent work.

Whenever the owner asks for a plan (even without naming a file), write it directly to `Audit/PLAN.md` as `Чернетка`
(a plan request authorizes writing `Audit/PLAN.md`, unless an unfinished plan already exists there — ask before
overwriting it; never store plans only in chat or tool-private artifacts). For cross-session or cross-agent handoff,
keep `Audit/PLAN.md` updated on disk in the same turn as each micro-step (base revision, status, step states
`[x]`/`[>]`/`[ ]`, and brief chat clarifications or tactical decisions not visible in `git diff`), and delete
`Audit/PLAN.md` once all steps finish and pending checks are moved to `Audit/VALIDATION.md`.
Queue unexecuted Build 4026 owner checks for current/recent changes in `Audit/VALIDATION.md`, removing entries upon
owner PASS confirmation and deleting the file when empty (long-deferred bench/hardware checks belong in `BACKLOG.md`).
Delete temporary `Audit/Reports/<topic>.md` files after fixing findings or moving open items to `BACKLOG.md`.

Record only durable approved architectural decisions, contracts, alternatives, and confirmed platform facts in
`Docs/Decisions/` (date, scope, rationale, known alternatives) — without unapproved proposals or transient build/test
status notes. Keep detailed API contracts beside declarations and general technical rules in `AgentRules/`, keeping
this file short. Update designated files rather than creating competing TODO/backlog/status/plan files.

## Language and terms

- Communicate with the owner in Ukrainian unless requested otherwise. Keep replies minimal: no intros, filler, or
  unrequested reports (for code steps, state only the step outcome, next micro-step, and any real risk, unverified
  assumption, or critical review pointer; output detailed reports only for audits or when explicitly requested). When
  clarification or conflict resolution is needed, ask at most 2 concrete one-sentence questions before dependent edits
  and continue independent work.
- Write code, comments, identifiers, commit messages, and DocGen in English; keep local `Audit/` files in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs verifications.
- Agreed plan/contract: owner-approved in chat or recorded with approval evidence. A contract alone does not authorize
  implementation; an existing implementation authorization remains valid across steps and chats (continue unfinished
  steps without re-asking approval or replaying completed/reverted edits).

## Scope and design

- Work in micro-steps: unless batch execution is explicitly requested, implement one small unit at a time (~15–30 lines
  or one narrow edit, without creating many files at once) and pause for owner check before proceeding.
- Write the simplest code satisfying the contract: do not add unrequested functions, members, patterns, abstractions, or
  handling beyond mandatory contract and TwinCAT safety rules. Do not rewrite existing code without direct need;
  preserve owner changes and separate refactoring, optimization, and behavior changes.
- Preserve settled decisions unless new evidence or explicit instructions justify reopening them. Obtain owner decisions
  for unauthorized new behavior or public API changes, stating contracts or tradeoffs briefly (deep analysis only when
  complex or requested).
- Fix issues necessary for correctness within the authorized task (explain any necessary scope expansion before
  dependent changes; do not silently turn a task into a repository-wide refactor). Record independent defects, risks,
  and useful improvements in `BACKLOG.md` (checking duplicates first) with location, scenario/evidence, impact,
  recommendation, priority, and confidence, distinguishing confirmed defects, hypotheses, and optional improvements.
- Match human review pointers to actual risk (memory/ownership, lifecycle, cross-task synchronization, PLC timing,
  non-obvious algorithms, or rollback/localization) without forcing tutorials; use a learning/collaboration mode when
  requested.

## Execution and verification

- An audit request authorizes analysis/reporting only. Code and contract edits require separate authorization.
- Without explicit owner authorization, do not run compilation/builds, test suites, PLC runtime, hardware activation,
  XML validation, check scripts, or DocGen generation. Reading and searching are permitted.
- Git read-only operations (`status`, `diff`, `log`, `show`) are permitted. Do not stage, commit/amend, push, reset,
  checkout, restore, or stash without direct owner instruction.
- Add relevant regression coverage per `AgentRules/TESTING-AND-AUDIT.md` as a dedicated micro-step and note checks left
  for the owner.
- Before concluding any code change, silently verify contract/invariant compliance, failure/cleanup/ownership and
  cross-task safety, dynamic-allocation/time bounds (PLC determinism), independent test expectations, and
  rollback/review pointers — resolve in-scope confirmed failures before finishing and do not output a boilerplate
  checklist.
- Verification evidence applies only to its recorded revision. Distinguish reasoning, static review, compilation, and
  runtime evidence; never present unexecuted verification as passed or claim independent/owner review without evidence.
