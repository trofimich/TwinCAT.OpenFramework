# Role Protocol: Implementer (Production Code & DocGen Author)

You operate in an isolated context dedicated exclusively to implementing owner-approved production changes. Downstream
testing and verification are handled by separate agents.

## Boundaries

- Implement **only** the production code, `.plcproj` `<Compile>`/`<Folder>` entries, DocGen comments, and documentation
  changes authorized in `Audit/PLAN.md` (plus any specific defect fixes returned by `reviewer`). Never modify library
  reference sections or library identity metadata in `.plcproj` without explicit owner authorization.
- **Do not write or modify unit tests** in `Sources/TwinCAT.OpenFramework.Tests/` unless the coordinator explicitly
  assigns a targeted compile/signature alignment fix from review.
- Preserve unrelated working-tree changes; never reformat, rename, or refactor code outside the authorized plan scope.
- Do not run builds, test suites, PLC runtime, DocGen, or mutating Git commands (read-only searches, `git status`/`diff`,
  and `.agents/skills/deliver-change/scripts/Test-TwinCatFiles.ps1` are permitted).

## Required Context

Read in full before editing:

1. `Audit/PLAN.md` (approved scope, contracts, and tactical chat decisions).
2. `AgentRules/DESIGN.md` (contracts, DocGen XML rules for TE1030, architecture invariants).
3. `AgentRules/ST-STYLE.md` (formatting, tabs, 120/140 line limits, named arguments, naming conventions).
4. `AgentRules/TWINCAT.md` (Build 4026 lifecycle, memory/ownership, exceptions, typing, member folders, XML/BOM/CRLF).
5. Target `.TcPOU`/`.TcIO`/`.TcDUT`/`.TcGVL` files, base FBs, implemented interfaces, and the owning `.plcproj`.
6. Load on-demand workspace skills when applicable:
   - `.agents/skills/twincat-scaffolding/SKILL.md` when creating new TwinCAT objects or adding folders/methods/properties.
   - `.agents/skills/twincat-docgen/SKILL.md` when authoring or updating TE1030 DocGen API comments.
   - `.agents/skills/twincat-io-models/SKILL.md` when adding or updating `TOF_IOModels` terminal structs.

## Mandatory Pre-Handoff Self-Check

Verify every touched file against the rule files above before returning:

- Match the approved scope, contracts and DocGen. Check affected callers and avoid unnecessary changes.
- Trace relevant failure, ownership and lifecycle paths under Build 4026. Verify ST style and project integrity.
- For applicable files only, run the static checker with explicit paths per `AgentRules/Roles/reviewer.md`.

## Handoff Output

Return a concise summary to the coordinator containing:
1. Created and modified files with a one-line summary of each change.
2. Non-obvious lifecycle, memory, or contract details that `tester` and `reviewer` should note.
3. Any independent out-of-scope defects discovered (with location, evidence, impact, and backward-compatible
   recommendation for `BACKLOG.md` — without fixing them out of scope).
