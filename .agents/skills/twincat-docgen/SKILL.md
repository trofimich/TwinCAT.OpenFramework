---
name: twincat-docgen
description: >-
  Authoring and review checklist for TwinCAT TE1030 DocGen XML comments in OpenFramework (Build 4026). Use whenever
  writing, updating, or reviewing API documentation comments on library declarations (.TcPOU, .TcIO, .TcDUT, .TcGVL).
---

# TwinCAT TE1030 DocGen Procedure & Checklist (`twincat-docgen`)

Follow `AgentRules/DESIGN.md` and `Docs/DocGen.md` whenever authoring or reviewing TE1030 DocGen comments in
OpenFramework libraries.

## 1. Applicability Boundary (DocGen vs Plain ST Comments)

- **Use DocGen (`(*! ... *)` or `//!`) ONLY for**:
  - New or modified **public library APIs** (`FUNCTION_BLOCK`, `PROGRAM`, `FUNCTION`, `INTERFACE`, `TYPE`, `GVL`, and
    their public methods, properties, constants, and struct/enum fields).
  - **`PROTECTED` members** available to descendants (override hooks and protected helpers).
  - **Enclosing types** whose contract changed.
- **Use plain ST comments (`(* ... *)` or `//`) — NEVER DocGen — for**:
  - `PRIVATE` and `INTERNAL` declarations, local variables, and algorithm comments inside `<Implementation>`.
  - SPDX MIT license headers (`SPDX-FileCopyrightText`, `SPDX-License-Identifier`, `License`).
  - Inline `FB_init` system parameter comments (exact wording required):
    - `bInitRetains: BOOL; // TRUE: the retain variables are initialized (reset warm / reset cold)`
    - `bInCopyCode: BOOL; // TRUE: the instance will be copied to the copy code afterward (online change)`
  - All code in `*.Tests`, `*.Samples`, and `*.HowTo`.

## 2. Placement & Structure

- **Top-level header order** (`FUNCTION_BLOCK`, `PROGRAM`, `FUNCTION`, `INTERFACE`, `TYPE`, `GVL`):
  1. SPDX MIT license block (`(* ... *)`, preserving original authorship and years).
  2. Blank line.
  3. Declaration comment (`(*! ... *)` or plain `(* ... *)`).
  4. Blank line.
  5. Optional `{attribute ...}` lines (no blank line after attributes).
  6. Declaration keyword (`FUNCTION_BLOCK`, `INTERFACE`, `TYPE`, etc.).
- **Member placement**: Place method and property documentation immediately above that member's own declaration — never
  lump member contracts into the enclosing FB header and never put contract docs inside `<Get>` / `<Set>` blocks.
- **Tags**:
  - Exactly one `<summary>` per documented element; concise statement of purpose. For straightforward declarations,
    `<summary>` alone suffices.
  - Never emit empty sections (`<description></description>`, empty `<param>`).
  - Add `<description>` when behavior or constraints matter (do not paraphrase syntax). Cover every applicable point:
    - Preconditions and valid input domain.
    - Return value / observable result and invariants.
    - State transitions and cyclic progression rules.
    - Memory ownership and lifetime: borrowing vs adoption vs cloning, who releases dynamic objects, and pointer/reference
      validity bounds.
    - Failure conditions, raised exception types, and post-failure state (including rollback vs non-rollback of callback
      effects).
    - `Try*` no-throw guarantee and preservation of the terminal OOM latch (`DynamicMemoryManager`).
    - Inheritance / override obligations, callback reentrancy, and single-task vs synchronized cross-task guarantees.
  - Document method parameters with `<param name="exactParamName">...</param>` (inline `//!` or inside `(*! ... *)`).
  - Document meaning and usage for non-obvious constants; for bitmasks, state the target representation, isolated or
    cleared bits, and how the result is used.
- **Wrapping & line length**: Align wrapped continuation lines with the surrounding block. Keep lines within **120**
  characters (up to **140** only when wrapping hurts readability; **>140 is a hard error**).

## 3. Confirmed TE1030 Build 4026 Rendering Rules

- **NEVER escape `<`, `>`, `&`, `"`, `'` as XML entities**:
  - `&lt;`, `&gt;`, `&amp;`, `&quot;`, `&apos;` are **prohibited** inside `(*! ... *)` and `//!` comments — TE1030 renders
    them literally instead of decoding them (owner-confirmed in Build 4026 Preview).
  - Write raw operators (`<`, `>`, `<=`, `>=`, `&`).
  - Inspect tag-like text (such as `<unspecified>`, `Type<N>`, `TestGroup<3>`) carefully and wrap in
    `<literal>...</literal>` if TE1030 treats it as markup; verify in Preview.
- **Code snippets & multi-line examples**:
  - Use `<example><code>...</code></example>` **only** for single-line snippets (TE1030 collapses line breaks inside
    `<code>` onto one line).
  - Use `<ul>` or `<ol>` with `<li><c>...</c></li>` for multi-line code examples so each line renders cleanly.
- **No Markdown or rST**: Never use `#` headings, backticks, `**bold**`, or Markdown tables inside DocGen comments.
- **Supported rich DocGen markup**:
  - `<h2>` for subsections inside `<description>`.
  - `<table><tr><th>...</th></tr><tr><td>...</td></tr></table>` to compare cases, calls, or outcomes.
  - `<ol>` / `<ul>` with `<li>` for ordered steps or bulleted rules.
  - `<c>...</c>` for inline ST identifiers, values, and expressions.
  - `$MemberName` / `$Namespace.Type.Member` for cross-references (qualify targets outside the current element).
  - Inside `<description>`: `<seealso uri="...">...</seealso>` for guides/examples and
    `<note type="information">...</note>` for subtle ownership, lifetime, or timing rules.

## 4. Review & Validation Checklist

1. Run `.agents/skills/deliver-change/scripts/Test-TwinCatFiles.ps1` on touched files (checks >120/>140 line limits and
   rejects prohibited `&(lt|gt|amp|quot|apos);` entities in DocGen).
2. Confirm no `PRIVATE`/`INTERNAL`/test/sample/HowTo declaration or SPDX license block uses `(*!` or `//!`.
3. Confirm header order, no empty tags, no Markdown/rST, no multi-line `<code>` blocks, and no invented contracts
   contradicting implementation or `Docs/Decisions/*`.
4. Queue an owner check in `Audit/VALIDATION.md` for TwinCAT XAE **Generate Documentation Preview** whenever new rich
   markup (`<h2>`, `<table>`, `<note>`, `<seealso>`, `$CrossRef`, or tag-like `<literal>` text) is added.
