# OpenFramework: Working Rules

These instructions apply to the entire repository, including tests and samples. The owner's latest explicit
instruction takes precedence. Target: TwinCAT 3.1 Build 4026. Platform behavior recorded in the specialized rules
is owner-confirmed; do not override it based on documentation or assumptions.

## Multi-agent roles and required context

Paths are repository-relative. For multi-step changes and audits, the coordinator follows
`.agents/skills/deliver-change/SKILL.md` and delegates each phase to a fresh, isolated subagent.
Each subagent follows `AgentRules/Roles/<role>.md` within its assigned boundaries.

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
| `Audit/` | Local handoff files ignored by Git except the template guide `Audit/README.md` |
| `Tools/` | Developer utilities outside PLC rules (change only on explicit instruction; preserve `Tools/OpenFramework.TestCli` CLI contract and exit codes) |
| `Sources/`, `Concepts/`, `Guides/`, `README.md`, `TECHNICAL_DESCRIPTION.md`, `Tags.txt`, `Icons/`, `Screenshots/`, `CompiledLibraries/` | PLC sources, concepts/guides, public/publication metadata, images, and Git-ignored build output |

Update designated files rather than creating competing TODO/backlog/status/plan files. Initialize `Audit/` files only
when needed, never invent missing decisions or results, and cross-check `Audit/` and `BACKLOG.md` claims against the
base revision and current files when continuing work. Follow `Audit/README.md` for templates and cleanup.

These safeguards take precedence over conflicting delivery steps in `deliver-change`:

- A plan request authorizes a draft in `Audit/PLAN.md` (`Чернетка`). Ask before overwriting any unfinished plan.
  Track progress and chat decisions on disk at each phase transition.
- Owner approval in chat or recorded with evidence remains valid across sessions, including equivalent status wording.
  Resume the approved task at its first unfinished phase without renewed approval or replaying completed or reverted edits.
- After approval, pause delivery only for an unauthorized behavior, contract or public API change, or an in-scope
  finding still unresolved after two automatic repair cycles.
- Run the static checker only with explicit paths to applicable files in scope, as specified in the reviewer protocol.

## Language, terms, and authorizations

- Communicate with the owner in Ukrainian unless requested otherwise. Keep replies minimal: no intros, filler,
  boilerplate checklists, or unrequested reports (on delivery, state only the verified outcome, queued Build 4026
  checks, and any real risk, unverified assumption, or critical review pointer; output detailed reports only for audits
  or explicit requests). When clarification or conflict resolution is needed, ask at most 2 concrete one-sentence
  questions.
- Write code, comments, identifiers, commit messages, and DocGen in English; keep local `Audit/` files in Ukrainian.
- Owner: project author who authorizes plans/contracts and runs Build 4026 verifications.
- An audit authorizes analysis and reporting only. Contract approval alone does not authorize code or contract edits.

## Scope and design

- Make the smallest direct change satisfying the approved scope and technical rules. Preserve owner changes, reuse
  existing patterns, avoid unnecessary rewrites and keep refactoring, optimization and behavior changes separate.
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
- Cover new behavior and fixed defects with contract-driven regression tests authorized by plan approval.
  Every delivery requires fresh read-only review against `AgentRules/*` and resolution of confirmed in-scope issues
  before completion.
- Verification evidence applies only to its recorded revision. Distinguish reasoning, static review, compilation, and
  runtime evidence; never present unexecuted verification as passed or claim independent/owner review without evidence.
