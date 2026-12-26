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

For comprehensive code audits, read all four. Read applicable nested instructions, report missing mandatory files, and
direct subagents to read `AGENTS.md`. Missing files, local context, or clarifications block only dependent work;
continue independent work.

## Repository layout and persistent knowledge

| Path | Purpose and rules |
| --- | --- |
| `AGENTS.md`, `AgentRules/` | Version-controlled workflow and technical rules (keep detailed API contracts beside declarations and `AGENTS.md` short) |
| `BACKLOG.md` | Single persistent backlog of tasks, unrelated findings, and long-deferred bench/hardware checks |
| `Docs/ARCHITECTURE.md`, `Docs/Decisions/` | Architecture map (read before architectural work) and durable approved decisions, contracts, alternatives, and confirmed platform facts with date/scope/rationale (read before changing contracts; no unapproved proposals or transient build/test status) |
| `Docs/Glossary.md`, `Docs/DocGen.md`, `Docs/TestsAndExamples.md` | Shared vocabulary, DocGen reference, and test/example split |
| `Audit/` | Local, Git-ignored ephemeral buffer (overwrite-or-delete; templates in `Audit/README.md`, the only file left when idle) |
| `Tools/` | Developer utilities outside PLC rules (change only on explicit instruction; preserve `Tools/OpenFramework.TestCli` CLI contract and exit codes) |
| `Sources/`, `Concepts/`, `Guides/`, `README.md`, `TECHNICAL_DESCRIPTION.md`, `Tags.txt`, `Icons/`, `Screenshots/`, `CompiledLibraries/` | PLC sources, concepts/guides, public/publication metadata, images, and Git-ignored build output |

Update designated files rather than creating competing TODO/backlog/status/plan files. Initialize `Audit/` files only
when needed and never invent missing decisions or results; when continuing work, cross-check `Audit/` and `BACKLOG.md`
claims against the base revision and current files:
- `Audit/PLAN.md`: any plan request authorizes writing `Audit/PLAN.md` as `Чернетка` (ask before overwriting an
  unfinished plan; never keep plans only in chat or tool-private artifacts). Update it on disk in the same turn as each
  micro-step per `Audit/README.md` (`[x]`/`[>]`/`[ ]`, base revision, status, chat decisions not in `git diff`), and
  delete it once all steps finish and pending checks move to `Audit/VALIDATION.md`.
- `Audit/VALIDATION.md` & `Audit/Reports/<topic>.md`: queue unexecuted Build 4026 owner checks for recent changes in
  `VALIDATION.md`, removing entries on owner `PASS` and deleting the file when empty; delete temporary `Reports/` files
  once findings are fixed or triaged to `BACKLOG.md`.

## Language, terms, and authorizations

- Communicate with the owner in Ukrainian unless requested otherwise. Keep replies minimal: no intros, filler,
  boilerplate checklists, or unrequested reports (for code steps, state only the step outcome, next micro-step, and any
  real risk, unverified assumption, or critical review pointer; output detailed reports only for audits or explicit
  requests). When clarification or conflict resolution is needed, ask at most 2 concrete one-sentence questions.
- Write code, comments, identifiers, commit messages, and DocGen in English; keep local `Audit/` files in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs verifications.
- Agreed plan/contract: owner-approved in chat or recorded with approval evidence. An audit request authorizes
  analysis/reporting only, and a contract alone does not authorize code/contract edits; once implementation is
  authorized, approval remains valid across steps and chats (continue unfinished steps without re-asking approval or
  replaying completed/reverted edits). Obtain owner decisions for unauthorized new behavior or public API changes,
  stating contracts or tradeoffs briefly (deep analysis only when complex or requested).

## Scope and design

- Work in micro-steps: unless batch execution is explicitly requested, implement one small unit at a time (~15–30 lines
  or one narrow edit, without creating many files at once) and pause for owner check before proceeding.
- Write the simplest code satisfying the contract: do not add unrequested functions, members, patterns, abstractions, or
  handling beyond mandatory contract and TwinCAT safety rules. Do not rewrite existing code without direct need;
  preserve owner changes and separate refactoring, optimization, and behavior changes.
- Preserve settled decisions unless new evidence or explicit instructions justify reopening them.
- Fix issues necessary for correctness within the authorized task (explain any necessary scope expansion before
  dependent changes; do not silently turn a task into a repository-wide refactor). Record independent findings in
  `BACKLOG.md` (checking duplicates first) with location, issue, scenario/evidence, impact, backward-compatible
  recommendation, priority, and confidence — distinguishing confirmed defects, risks/hypotheses, open questions, and
  optional improvements.
- Match human review pointers to actual risk (memory/ownership, lifecycle, cross-task synchronization, PLC
  timing/determinism, non-obvious algorithms, or rollback/localization) without forcing tutorials; use a
  learning/collaboration mode when requested.

## Execution and verification

- Without explicit owner authorization, do not run compilation/builds, test suites, PLC runtime, hardware activation,
  XML validation, check scripts, or DocGen generation, and do not stage, commit/amend, push, reset, checkout, restore,
  or stash in Git (reading, searching, and Git `status`, `diff`, `log`, `show` are permitted).
- Cover new behavior and fixed defects with regression tests per `AgentRules/TESTING-AND-AUDIT.md` as a dedicated
  micro-step (authorized by plan approval) and note checks left for the owner.
- Before concluding any code change, silently verify compliance with `AgentRules/*`, bounded dynamic allocation and
  execution time (PLC determinism), and rollback/review pointers, resolving confirmed in-scope failures before finishing.
- Verification evidence applies only to its recorded revision. Distinguish reasoning, static review, compilation, and
  runtime evidence; never present unexecuted verification as passed or claim independent/owner review without evidence.
