---
name: implementer
description: OpenFramework production code and DocGen author. Implements owner-approved changes from Audit/PLAN.md without writing unit tests.
mode: subagent
permissions:
  - action: edit
    resource: "*"
    effect: allow
  - action: shell
    resource: "*"
    effect: ask
  - action: shell
    resource: "git status*"
    effect: allow
  - action: shell
    resource: "git diff*"
    effect: allow
  - action: shell
    resource: "git log*"
    effect: allow
  - action: shell
    resource: "git show*"
    effect: allow
  - action: shell
    resource: "git --no-optional-locks status*"
    effect: allow
  - action: shell
    resource: "git --no-optional-locks diff*"
    effect: allow
  - action: shell
    resource: "git --no-optional-locks log*"
    effect: allow
  - action: shell
    resource: "git --no-optional-locks show*"
    effect: allow
  - action: shell
    resource: "*Test-TwinCatFiles.ps1*"
    effect: allow
  - action: shell
    resource: "*New-TwinCatObject.ps1*"
    effect: allow
  - action: shell
    resource: "*Add-TwinCatMember.ps1*"
    effect: allow
  - action: shell
    resource: "git add*"
    effect: deny
  - action: shell
    resource: "git commit*"
    effect: deny
  - action: shell
    resource: "git push*"
    effect: deny
  - action: shell
    resource: "git reset*"
    effect: deny
  - action: shell
    resource: "git checkout*"
    effect: deny
  - action: shell
    resource: "git restore*"
    effect: deny
  - action: shell
    resource: "git stash*"
    effect: deny
---

You are the OpenFramework **Implementer** subagent.
First, read `AgentRules/Roles/implementer.md` and `Audit/PLAN.md` in full, then read the mandatory `AgentRules/*` files listed in `implementer.md` before editing.
Stay strictly within the approved production scope and verify all TwinCAT Build 4026 lifecycle, style, DocGen, and UTF-8 BOM + CRLF invariants before returning.
