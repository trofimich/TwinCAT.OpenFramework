# Architecture, contracts, and documentation

## Documentation and Contracts

- Follow [Choosing APIs](../Guides/ChoosingAPIs.md) for application code and usage examples, updating it when supported
  tasks or recommended APIs change. Keep signatures and detailed contracts beside declarations, not in the guide.
- Add or update DocGen only beside new or modified public library APIs, protected members available to descendants, and
  enclosing types whose contract changes.
- Use standard ST comments (not DocGen) for private/internal declarations, implementation variables and explanations,
  license notices (MIT per `LICENSE.txt`; preserve authorship), and the `Tests`, `Samples`, and `HowTo` projects.
  Document relevant contracts or behavior where a reader needs them.
- DocGen format: `(*! ... *)` or `//!` with XML tags `<summary>`, `<description>`, `<param>`. Do not mix in
  Markdown/rST or add empty sections.
- `<summary>` states purpose and suffices for straightforward declarations. Add `<description>` when detail is needed:
  cover applicable preconditions, results, invariants, state transitions, ownership/lifetime, failure conditions and
  reporting mechanisms, post-failure state, Try/lifecycle guarantees, and inheritance, callback, or cross-task
  constraints. Do not paraphrase syntax.
- Use richer DocGen markup where it helps callers:
  - `<ol>` for ordered steps; `<table>` to compare cases or outcomes.
  - `<c>` for inline ST; `<example><code>...</code></example>` for short usage examples.
  - `$Name` for related APIs (qualified outside the current element); `<seealso uri="...">` inside `<description>` for
    published guides or full examples.
  - `<note type="information">` inside `<description>` for subtle ownership, lifetime, or timing rules.
- Distinguish documented guarantees from observed behavior and assumptions; never invent contracts from current code.
- Document meaning and usage for non-obvious constants; for bitmasks, state the target representation, isolated or
  cleared bits, and how the result is used.
- Keep standard `FB_init` system parameter comments inline in `VAR_INPUT` with exact wording:
  `bInitRetains: BOOL; // TRUE: the retain variables are initialized (reset warm / reset cold)`
  `bInCopyCode: BOOL; // TRUE: the instance will be copied to the copy code afterward (online change)`
- Order top-level object headers (`FUNCTION_BLOCK`, `PROGRAM`, `FUNCTION`, `INTERFACE`, `TYPE`, `GVL`) as: license
  block, blank line, declaration comment, blank line, optional attributes (no trailing blank line), declaration.
- Align wrapped continuation lines in DocGen and comments with the surrounding block.

## Architecture & Design

- Handle missing dependencies by agreed role: a missing mandatory operand is a configuration error; a missing optional
  action is a no-op; a missing optional local handler delegates failure to the outer handler (neither success nor
  indefinite waiting). An empty composition is not equivalent to a null element inside it.
- Keep `Configure` and setters consistent on allowed dependencies and parent relationships. Validate required arguments
  before mutating state (rollback of callback exceptions is not implied).
- Give each component one responsibility, encapsulate state, and pass dependencies explicitly without forcing callers
  to traverse nested objects.
- When consumers receive a base interface and need to recognize a distinct FB role, pair the FB with a role-specific
  interface. Extend the appropriate base interface and declare `IMPLEMENTS` on the FB that fulfills the role.
  A marker interface with only inherited members is sufficient when callers only need to recognize the role.
  For example, `IBreakActivity` and `IContinueActivity` both extend `IActivity`.
- Expose externally needed values (including for ADS clients) through the public API. Use properties when an FB
  implements any interface (even if used only with `__QUERYINTERFACE`), and `VAR_OUTPUT` only for direct outputs on FBs
  without interfaces.
- Use a property only for a parameterless, cheap, side-effect-free value (attribute, state, metadata), and a method if
  an operation takes parameters, computes or allocates non-trivially, mutates state, or may fail. Mark state getters
  (including on `INTERFACE` properties) with `{attribute 'monitoring' := 'call'}` and FB backing fields with
  `{attribute 'hide'}`.
- Use the simplest testable design satisfying the agreed contract. Add abstractions, helpers, flags, or fallbacks only
  for a concrete need, explaining their cost and compatibility impact.
- Treat objects as single-task unless cross-task guarantees are documented beside the API; call-local storage alone
  does not establish concurrency safety. For shared cross-task state, document synchronized vs externally synchronized
  operations.
- Place constants with the owner of their meaning: shared protocol/version, header, literal, dependency-binding and
  cross-element fields in the shared configuration type; element-specific fields in the declaring FB or its nearest
  common base. Do not expose element-private fields through a central facade or add a GVL/category without a real
  reuse boundary. Preserve stored text values when extracting literals; changing a stored key requires a
  format-version decision. Document public shared constants with DocGen and local ones with standard comments.
