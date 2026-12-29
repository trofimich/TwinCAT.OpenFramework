# Architecture, contracts, and documentation

## Documentation and Contracts

- Follow [Choosing APIs](../Guides/ChoosingAPIs.md) for application code and examples, updating it when supported tasks
  or recommended APIs change; keep signatures beside contracts at declarations.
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

- Keep designs minimal and testable: give each component one responsibility, encapsulate state, pass dependencies
  explicitly without forcing callers to traverse nested objects, and reuse existing framework types and mechanisms
  before adding new ones.
- Avoid speculative extensibility: introduce a new interface, base FB, `PROTECTED` override hook, generic parameter,
  wrapper layer, or configuration flag/fallback only when required by an explicit contract, multiple concrete
  implementations/callers, or runtime role discovery (`__QUERYINTERFACE`) — stating its cost and compatibility impact.
- Do not introduce or retain forwarding-only methods that merely call another method without adding meaningful
  encapsulation, polymorphism, a distinct contract, or a material readability benefit. Call the existing operation
  directly when those benefits are absent; do not mechanically remove useful short methods.
- Handle missing dependencies by agreed role: missing mandatory operand -> configuration error; missing optional action
  -> no-op; missing optional local handler -> delegate failure to the outer handler (neither success nor indefinite
  waiting); an empty composition is not equivalent to a null element inside it. Keep `Configure` and setters consistent
  on allowed dependencies and parent relationships. Validate required inputs at contract boundaries before mutating
  state (rollback of callback exceptions is not implied), and do not duplicate defensive guards or dead fallback paths
  inside `PRIVATE`/`INTERNAL` helpers for invariants already guaranteed by callers or types.
- Prefer an `INTERNAL` member on the existing public interface for library-only operations required of every
  implementation of that role ([TwinCAT typing rules](TWINCAT.md#compiler-and-typing-rules)). Keep a separate interface
  when callers use it to detect an optional runtime capability. Check direct implementations in consuming projects
  before adding a required member to an existing public interface.
- Pair an FB with a role-specific interface (extending the base interface, with `IMPLEMENTS` on the FB) whenever callers
  need to recognize that role at runtime — TwinCAT checks roles via `__QUERYINTERFACE` and has no runtime check for FB
  classes. A marker interface with only inherited members suffices (`IBreakActivity` and `IContinueActivity` extending
  `IActivity`).
- Expose externally needed values (including for ADS clients) through the public API: use properties when an FB
  implements any interface (even if used only with `__QUERYINTERFACE`), and `VAR_OUTPUT` only on FBs without interfaces.
- Keep property getters parameterless, cheap, side-effect-free and non-throwing (attributes, state, metadata or simple
  predicates). Mark properties with `{attribute 'monitoring' := 'call'}`, including on `INTERFACE` declarations.
  Use methods for parameterized reads, non-trivial computation or allocation, state-changing actions and fallible reads
  (including dereferencing an optional target).
- For FB backing fields, add `{attribute 'hide'}` only when a property exposes the full value directly for scalars,
  enums, interfaces or strings, or via `POINTER TO` / `REFERENCE TO` for composites. Never hide partially exposed
  composites (sub-fields, counts, delegation) or `Tc3_EventLogger.FB_TcSourceInfo`, where hiding breaks default symbol
  path generation ([Core.md](../Docs/Decisions/Core.md)).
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
