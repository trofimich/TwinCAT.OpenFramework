# Architecture, contracts, and documentation

## Documentation and Contracts

- Follow [Choosing APIs](../Guides/ChoosingAPIs.md) for application code and examples, updating it when supported tasks
  or recommended APIs change; keep signatures and detailed contracts beside declarations.
- Use DocGen (`(*! ... *)` or `//!` with XML tags `<summary>`, `<description>`, `<param>`; no Markdown/rST or empty
  sections) only beside new or modified public library APIs, protected members available to descendants, and enclosing
  types whose contract changes. Use standard ST comments for private/internal declarations, implementation variables and
  notes, MIT license notices (per `LICENSE.txt`; preserve authorship), and `Tests`, `Samples`, and `HowTo`.
- `<summary>` states purpose and suffices for straightforward declarations. Add `<description>` when detail is needed:
  cover applicable preconditions, results, invariants, state transitions, ownership/lifetime, failure conditions and
  post-failure state, Try/lifecycle guarantees, and inheritance, callback, or cross-task constraints (do not paraphrase
  syntax). Distinguish documented guarantees from observed behavior and assumptions; never invent contracts from code.
- Use richer DocGen markup where it helps callers: `<ol>` for ordered steps; `<table>` to compare cases/outcomes; `<c>`
  for inline ST; `<example><code>...</code></example>` for single-line snippets (TE1030 collapses newlines inside
  `<code>`; use `<ul>` or `<ol>` with `<li><c>...</c></li>` for multi-line examples); `$Name` for related APIs
  (qualified outside the current element); and inside `<description>`, `<seealso uri="...">` for guides/full examples
  and `<note type="information">` for subtle ownership, lifetime, or timing rules. Do not escape `&`, `<`, `>` as XML
  entities (`&amp;`, `&lt;`, `&gt;`) — TE1030 renders them literally; write raw operators and verify tag-like text
  (e.g. `<unspecified>`, `Type<N>`) in Preview (see `Docs/DocGen.md`).
- Document meaning and usage for non-obvious constants; for bitmasks, state the target representation, isolated or
  cleared bits, and how the result is used.
- Keep standard `FB_init` system parameter comments inline in `VAR_INPUT` with exact wording:
  `bInitRetains: BOOL; // TRUE: the retain variables are initialized (reset warm / reset cold)`
  `bInCopyCode: BOOL; // TRUE: the instance will be copied to the copy code afterward (online change)`
- Order top-level object headers (`FUNCTION_BLOCK`, `PROGRAM`, `FUNCTION`, `INTERFACE`, `TYPE`, `GVL`) as: license
  block, blank line, declaration comment, blank line, optional attributes (no trailing blank line), declaration. Align
  wrapped continuation lines in DocGen and comments with the surrounding block.

## Architecture & Design

- Use the simplest testable design satisfying the agreed contract. Give each component one responsibility, encapsulate
  state, pass dependencies explicitly without forcing callers to traverse nested objects, and add abstractions, helpers,
  flags, or fallbacks only for a concrete need (stating their cost and compatibility impact).
- Handle missing dependencies by agreed role: missing mandatory operand -> configuration error; missing optional action
  -> no-op; missing optional local handler -> delegate failure to the outer handler (neither success nor indefinite
  waiting); an empty composition is not equivalent to a null element inside it. Keep `Configure` and setters consistent
  on allowed dependencies and parent relationships, validating required arguments before mutating state (rollback of
  callback exceptions is not implied).
- Pair an FB with a role-specific interface (extending the base interface, with `IMPLEMENTS` on the FB) whenever callers
  need to recognize that role at runtime — TwinCAT checks roles via `__QUERYINTERFACE` and has no runtime check for FB
  classes. A marker interface with only inherited members suffices (`IBreakActivity` and `IContinueActivity` extending
  `IActivity`).
- Expose externally needed values (including for ADS clients) through the public API: use properties when an FB
  implements any interface (even if used only with `__QUERYINTERFACE`), and `VAR_OUTPUT` only on FBs without interfaces.
- Use a property only for a parameterless, cheap, side-effect-free read (attribute, state, metadata), and a method if an
  operation takes parameters, computes or allocates non-trivially, mutates state, or may fail. Mark state getters
  (including on `INTERFACE` properties) with `{attribute 'monitoring' := 'call'}` and FB backing fields with
  `{attribute 'hide'}`.
- Treat objects as single-task unless cross-task guarantees are documented beside the API (call-local storage alone does
  not establish concurrency safety); for shared cross-task state, document synchronized vs externally synchronized
  operations.
- Place constants with the owner of their meaning: for serialized schemas, put shared protocol/version, header, literal,
  dependency-binding, and cross-element fields in the shared configuration type, and element-specific fields in the
  declaring FB or nearest common base (never expose element-private fields via a central facade or add a GVL/category
  without a real reuse boundary). Preserve stored text values when extracting literals; changing a stored key requires a
  format-version decision.
- Keep library exception and diagnostic messages in unlocalized English (no library-wide message `GVL`s or translation
  tables); place operator-facing localization in the application layer via `TcEventEntry` (`IEventLoggerMessage` /
  `FixedEventLoggerMessage` / `ConfigurableEventLoggerMessage` / `Tc3_EventLogger`) with structured arguments. Consolidate repeated domain-invariant throws via an `INTERNAL` helper or
  domain-owner constant without expanding the public API.
