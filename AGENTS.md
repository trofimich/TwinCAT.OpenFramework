# OpenFramework: Working Rules

These instructions apply to the entire repository, including tests and samples. The owner's latest explicit
instruction takes precedence. Target: TwinCAT 3.1 Build 4026. Platform behavior recorded in the specialized rules
is owner-confirmed; do not override it based on documentation or assumptions.

## Multi-agent roles and required context

All paths below are relative to the repository root. To prevent context bloat and drift across tools (Antigravity,
Codex, OpenCode), multi-step changes and audits are split across isolated subagents with zero shared chat memory:

- **Primary / Coordinator session**: Follow `.agents/skills/deliver-change/SKILL.md`. Keep the main conversation lean by
  delegating each phase (`planner` -> owner approval -> `implementer` -> `tester` -> `reviewer`) to a fresh subagent.
- **Specialized subagent session**: Follow your assigned protocol in `AgentRules/Roles/{planner,implementer,tester,reviewer}.md`
  and stay strictly within that role's boundaries.

Before planning, editing, or reviewing dependent work, read the mandatory rule files for your active role/work in full:

| Work / Active role | Required rules |
| --- | --- |
| Design, APIs, contracts, documentation (`planner`, `implementer`, `reviewer`) | `AgentRules/DESIGN.md` |
| ST code, names, formatting (`implementer`, `tester`, `reviewer`) | `AgentRules/ST-STYLE.md` |
| PLC code, memory, exceptions, lifecycle, XML/project files (`implementer`, `tester`, `reviewer`; `planner` when design depends on lifecycle/memory) | `AgentRules/TWINCAT.md` |
| Tests, samples, audits, verification (`tester`, `reviewer`) | `AgentRules/TESTING-AND-AUDIT.md` |

Read applicable nested instructions and report missing mandatory files. Missing files, local context, or clarifications
block only dependent work; continue independent work.

## Repository layout and persistent knowledge

| Path | Purpose and rules |
| --- | --- |
| `AGENTS.md`, `AgentRules/`, `AgentRules/Roles/` | Version-controlled workflow, technical invariants, and vendor-neutral role protocols (keep detailed API contracts beside declarations and `AGENTS.md` short) |
| `.agents/`, `.codex/`, `.opencode/` | Cross-platform orchestration skill (`.agents/skills/deliver-change/`) and thin subagent permission wrappers pointing to `AgentRules/Roles/` |
| `BACKLOG.md` | Single persistent backlog of tasks, unrelated findings, and long-deferred bench/hardware checks |
| `Docs/ARCHITECTURE.md`, `Docs/Decisions/` | Architecture map (read before architectural work) and durable approved decisions, contracts, alternatives, and confirmed platform facts with date/scope/rationale (read before changing contracts; no unapproved proposals or transient build/test status) |
| `Docs/Glossary.md`, `Docs/DocGen.md`, `Docs/TestsAndExamples.md` | Shared vocabulary, DocGen reference, and test/example split |
| `Audit/` | Local, Git-ignored ephemeral handoff buffer (overwrite-or-delete; templates in `Audit/README.md`, the only file left when idle) |
| `Tools/` | Developer utilities outside PLC rules (change only on explicit instruction; preserve `Tools/OpenFramework.TestCli` CLI contract and exit codes) |
| `Sources/`, `Concepts/`, `Guides/`, `README.md`, `TECHNICAL_DESCRIPTION.md`, `Tags.txt`, `Icons/`, `Screenshots/`, `CompiledLibraries/` | PLC sources, concepts/guides, public/publication metadata, images, and Git-ignored build output |

Update designated files rather than creating competing TODO/backlog/status/plan files. Initialize `Audit/` files only
when needed and never invent missing decisions or results; when continuing work, cross-check `Audit/` and `BACKLOG.md`
claims against the base revision and current files:
- `Audit/PLAN.md`: any plan request authorizes writing `Audit/PLAN.md` as `Чернетка` (ask before overwriting an
  unfinished plan; never keep plans only in chat or tool-private artifacts). Update phase progress on disk per
  `Audit/README.md` (`[x]`/`[>]`/`[ ]`, base revision, status, chat decisions not in `git diff`), and delete it once
  all phases pass review and pending Build 4026 checks move to `Audit/VALIDATION.md`.
- `Audit/VALIDATION.md` & `Audit/Reports/<topic>.md`: queue unexecuted Build 4026 owner checks for recent changes in
  `VALIDATION.md`, removing entries on owner `PASS` and deleting the file when empty; delete temporary `Reports/` files
  once findings are fixed or triaged to `BACKLOG.md`.

## Language, terms, and authorizations

- Communicate with the owner in Ukrainian unless requested otherwise. Keep replies minimal: no intros, filler,
  boilerplate checklists, or unrequested reports (on delivery, state only the verified outcome, queued Build 4026
  checks, and any real risk, unverified assumption, or critical review pointer; output detailed reports only for audits
  or explicit requests). When clarification or conflict resolution is needed, ask at most 2 concrete one-sentence
  questions.
- Write code, comments, identifiers, commit messages, and DocGen in English; keep local `Audit/` files in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs Build 4026 verifications.
- Agreed plan/contract: owner-approved in chat or recorded with approval evidence. An audit request authorizes
  analysis/reporting only, and a contract alone does not authorize code/contract edits. Once a plan is approved, execute
  the full delivery pipeline (`implementer` -> `tester` -> `reviewer`, including up to 2 automatic review-repair cycles)
  without intermediate pauses — pausing only if fixing an issue requires an unauthorized new behavior or public API
  change. Approval remains valid across sessions (continue unfinished approved phases without re-asking approval or
  replaying completed/reverted edits).

## Scope and design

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

- Without explicit owner authorization, do not run TwinCAT compilation/builds, test suites, PLC runtime, hardware
  activation, or DocGen generation, and do not stage, commit/amend, push, reset, checkout, restore, or stash in Git.
  Reading, searching, Git `status`/`diff`/`log`/`show`, and running the read-only static file checker
  `.agents/skills/deliver-change/scripts/Test-TwinCatFiles.ps1` are permitted.
- Cover new behavior and fixed defects with contract-driven regression tests per `AgentRules/TESTING-AND-AUDIT.md` in
  the dedicated `tester` phase (authorized by plan approval) and queue Build 4026 runtime/XAE checks in
  `Audit/VALIDATION.md`.
- Verify every delivery in a fresh read-only `reviewer` context against `AgentRules/*`, `Test-TwinCatFiles.ps1`, bounded
  dynamic allocation and execution time (PLC determinism), and rollback/review pointers, resolving confirmed in-scope
  failures before handing back to the owner.
- Verification evidence applies only to its recorded revision. Distinguish reasoning, static review, compilation, and
  runtime evidence; never present unexecuted verification as passed or claim independent/owner review without evidence.
