---
name: deliver-change
description: >-
  Orchestrates multi-agent feature, bugfix, refactoring, and audit work in OpenFramework across isolated subagents
  (planner, implementer, tester, reviewer) to prevent context drift. Use whenever planning, implementing, testing,
  continuing, or auditing changes in this repository.
---

# Multi-Agent Delivery & Audit Protocol (`deliver-change`)

Act as a **thin Coordinator** in the primary conversation. Keep your own context clean by delegating investigation,
implementation, test authoring, and verification to isolated subagents rather than reading dozens of `.Tc*` files or
mixing implementation and self-review in one context window.

## How to Delegate Across Platforms (Antigravity / Codex / OpenCode)

1. **Prefer the named project subagents** when registered in your runtime:
   `planner`, `implementer`, `tester`, `reviewer` (defined in `.agents/agents/`, `.codex/agents/`, and
   `.opencode/agents/`).
2. **Fallback to any built-in clean-context subagent** if named agents are unavailable: spawn a fresh child agent (use a
   read-only subagent for `planner` and `reviewer`) and instruct it first to read and strictly follow
   `AgentRules/Roles/<role>.md`.
3. **Zero shared chat memory**: Subagents cannot see your conversation history. Every subagent prompt must explicitly
   pass:
   - Its role file path (`AgentRules/Roles/<role>.md`).
   - `Audit/PLAN.md` (once created) and any specific user constraints or review findings not yet on disk.
   - Exact target scope / files to inspect or modify.

---

## Workflow A: Feature, Bugfix, or Refactoring (2 Owner Checkpoints)

### Checkpoint 1 — Analysis & Plan (`planner`)

Skip to **Checkpoint 2** if `Audit/PLAN.md` already exists with `Статус: Погоджено власником до реалізації` and the
owner asked to continue or execute it.

1. Check `Audit/PLAN.md`: if an unfinished draft exists for a different task, ask the owner before overwriting it.
2. Spawn **`planner`** (`AgentRules/Roles/planner.md`) with the owner's request and relevant entry pointers.
3. Write the returned Ukrainian plan draft to `Audit/PLAN.md` (`Статус: Чернетка`).
4. **Stop and hand back to the owner** (in Ukrainian, concise): point to `Audit/PLAN.md`, highlight key contract/design
   choices, and ask at most 2 one-sentence questions if blocking ambiguities exist — otherwise ask for plan approval.

### Checkpoint 2 — Autonomous Delivery Pipeline (`implementer` -> `tester` -> `reviewer`)

Once the owner approves the plan, run all remaining phases **without pausing between phases**:

1. **Lock Plan Approval**: Update `Audit/PLAN.md` to `Статус: Погоджено власником до реалізації (<YYYY-MM-DD>)`, record
   any chat clarifications under `## Уточнення з чату`, and mark the implementation step `[>]`.
2. **Phase 1 — Implementation (`implementer`)**:
   - Spawn **`implementer`** (`AgentRules/Roles/implementer.md`) to implement production code, `.plcproj` registrations,
     DocGen, and docs per `Audit/PLAN.md`.
   - Mark implementation `[x]` and testing `[>]` in `Audit/PLAN.md`. Record any valid out-of-scope defects reported by
     `implementer` in `BACKLOG.md` (after checking for duplicates).
3. **Phase 2 — Contract-Driven Tests (`tester`)**:
   - Unless `Audit/PLAN.md` explicitly states that no ST test/sample/validation update applies (e.g., pure docs/config),
     spawn **`tester`** (`AgentRules/Roles/tester.md`) to write unit tests/samples from the contract and queue pending
     Build 4026 checks in `Audit/VALIDATION.md`.
   - If `tester` reports a suspected production contract defect, route it to `implementer` before final review.
   - Mark testing `[x]` and review `[>]` in `Audit/PLAN.md`.
4. **Phase 3 — Independent Verification (`reviewer`)**:
   - Spawn **`reviewer`** (`AgentRules/Roles/reviewer.md`) in a fresh read-only context to verify all touched files
     against `Audit/PLAN.md`, `AgentRules/*`, and
     `powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/deliver-change/scripts/Test-TwinCatFiles.ps1`.
5. **Self-Correction Loop (max 2 iterations, no owner interruption)**:
   - If `reviewer` returns `VERDICT: CHANGES_REQUIRED`, dispatch production fixes to `implementer` and test fixes to
     `tester`, then spawn a fresh `reviewer` to re-verify.
   - Pause and ask the owner **only** if resolving a finding requires an unauthorized public API or contract change, or
     if an issue remains unresolved after 2 repair cycles.
6. **Finalize & Clean Up**:
   - Record any remaining out-of-scope findings in `BACKLOG.md` (deduplicated).
   - Ensure all unexecuted Build 4026 XAE/runtime checks are queued in `Audit/VALIDATION.md`, then **delete
     `Audit/PLAN.md`** per `Audit/README.md`.
   - Report the concise outcome to the owner in Ukrainian: summary of delivered changes, `Test-TwinCatFiles.ps1` static
     check status, queued `Audit/VALIDATION.md` items, and genuine risk review pointers.

---

## Workflow B: Standalone Audit or Code Review

When the owner requests an audit or review (which authorizes analysis and reporting only — zero code edits):

1. For single-module audits, spawn **`reviewer`** (`AgentRules/Roles/reviewer.md`) on the target scope. For broad
   multi-subsystem audits, fan out parallel read-only `reviewer` subagents per subsystem and synthesize their findings.
2. Output the structured report in Ukrainian ordered by criticality (saving to `Audit/Reports/<topic>.md` only when
   needed for large multi-step triage per `Audit/README.md`).
