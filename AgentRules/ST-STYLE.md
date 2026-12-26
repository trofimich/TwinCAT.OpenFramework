# Structured Text Style

- Build state machines on typed enumerations (`TYPE ... ENUM`) whose state names describe the step or phase, never on
  numeric variables with constant sets.
- One statement per line. Format `IF/ELSIF/ELSE/END_IF`, loops, `CASE`, and `TRY/CATCH` multiline, even for a single
  `RETURN` or call.
- Use blank lines to separate control flow blocks from adjacent statements in the same body/branch, and independent
  groups of declarations or algorithm steps (not every variable or statement).
- In multiline `IF` and `ELSIF` conditions, break before the logical operator, indent continuations by one tab, and put
  `THEN` on its own line aligned with `IF`/`ELSIF`.
- Compare boundaries and special values against constants of the corresponding framework type (adding documented
  constants where missing); literal `0` is allowed in ordinary size, count, and index comparisons when exact type is
  immaterial.
- Indent new and modified ST code with tabs, and follow project-wide conventions for uncovered cases.
- In property getters and `FUNCTION` bodies, an unassigned early `RETURN` yields the return type's default value; do
  not add redundant `defaultValue` locals or assignments (assign `FunctionName := ...` for non-default results).
- Format simple `TYPE` aliases and subranges on a single line (`TYPE NAME : TargetType; END_TYPE`), using named
  constants rather than magic literals for capacities and bounds. Format `STRUCT`, `UNION`, and `ENUM` declarations
  multiline (`TYPE NAME :`, keyword or `(`, tab-indented members, closing keyword/`);`, `END_TYPE`), and wrap
  multi-target `INTERFACE ... EXTENDS` lists one base interface per tab-indented line.
- Keep ST statements, comments, and DocGen within 120 characters per line (up to 140 only when wrapping hurts
  readability). Multiline calls may split earlier: put each argument on its own indented line, align `)` with the call,
  and end standalone calls with `);`.
- Use declared named arguments in method, function, and FB calls, including Beckhoff and third-party libraries (`:=`
  for inputs, `=>` for outputs, e.g. `MEMCPY(destAddr := ..., srcAddr := ..., n := ...)`). Exceptions:
  - Built-in operators and single-argument conversions without named parameters (`ADR`, `SIZEOF`, `XSIZEOF`, `TO_*`,
    `__QUERYINTERFACE`, `__QUERYPOINTER`, `__ISVALIDREF`, `__NEW`, `__DELETE`, `SEL`, `LIMIT`, `MIN`, `MAX`, `MUX`,
    `SHL`, `SHR`, `ROL`, `ROR`, `LOWER_BOUND`, `UPPER_BOUND`).
  - Variadic-style string concatenation helpers when passing sequential fragments (`Concat255`, `ConcatFit255`,
    `Append255`, `AppendFit255`).

### Readability and Decomposition

- Optimize methods for readability: keep one clear purpose, use guard clauses / early `RETURN` for shallow nesting, and
  declare only needed locals. Omit single-use locals when inlining stays clear and valid in TwinCAT ST, but keep them
  to clarify intent, avoid repetition, enforce evaluation order, or isolate `VAR_OUTPUT` buffers.
- Extract `PRIVATE` helpers ([TWINCAT.md](TWINCAT.md#member-folders)) when mixed phases, deep branching, or
  branch-specific locals obscure the main flow — not just for line count from multiline calls, and never fragmenting
  linear steps or short checks. Preserve `__TRY`/`__CATCH` and stack-unwind safety, `__POUNAME()`/`__POSITION()`
  diagnostics, and `estimated-stack-usage` budgets.

### Naming Conventions

- Use maximally clear, self-explanatory names across all identifiers (no vague words or ad-hoc abbreviations like
  `cfg`/`cnt`/`msg`; domain acronyms like `ADS`, `POU`, `PDO`, `OOM` are fine). Express contracted role and behavior,
  not internal mechanics: distinguish configuration, state, and observation, name specific actions or failure causes
  (`ThrowOnGetMessage`, not `FailMessage`), and use `directory` for file system directories. Do not rename clear
  identifiers, third-party APIs, or public APIs for style without owner approval (deviations live in `BACKLOG.md`).
- `UPPER_SNAKE_CASE`: type aliases, structs, unions, enum types/values, data-record/descriptor FBs outside `Object`
  inheritance (`ERROR`, `READ_ONLY_ERROR`, `GENERIC_VALUE`), and `VAR` / `VAR_OUTPUT` / `VAR_GLOBAL` / `VAR_GENERIC`
  `CONSTANT` declarations (including local/private/test constants, without leading `_`; generated `stLibVersion_*` in
  `Global_Version` are exempt, while `VAR_INPUT CONSTANT` / `VAR_IN_OUT CONSTANT` are `camelCase` parameters; see
  [DESIGN.md](DESIGN.md#architecture--design) for owning scope).
- `PascalCase` for all other FBs/classes (no type prefixes: `List`, `AutomationRunner`), interfaces (leading `I` +
  client-facing role noun or `-able` capability: `IAutomationComponent`), and public/protected/internal methods and
  properties; `_PascalCase` for private FB fields (`_AllocationFailed`); `camelCase` for private methods/properties
  (`cleanupTaskMemory`, `currentState`), locals, and parameters.
- No Hungarian/type prefixes (`p`, `b`, `s`, `str`, `n`, `i`, `a`, etc.) on variables, parameters, or pointers (`data`,
  `targetWords`, `currentLength`, `newMemory`); single-letter `i`, `j`, `k` are only for simple integer loop counters,
  and TwinCAT `bInitRetains` / `bInCopyCode` are preserved in `FB_init` / `FB_exit`.
- Executable members (methods, actions, functions, including `test*`/`check*`/`assert*` and prefixed `InternalAppend`,
  `safeCall*`) must start with a verb phrase (`GetConfigurationValueType`, never a bare noun):
  - `Get` returns an existing/mapped value (invalid/missing input may raise); `Find` searches (absence expected);
    `Try<Verb>` follows the Try contract ([TWINCAT.md](TWINCAT.md#try-methods-and-terminal-oom)).
  - `Create` constructs/allocates; `Parse`/`Format` convert text <-> values; `Read`/`Write` perform stream/document/cursor
    I/O; `Validate`/`Check` verify; `Request<Action>` requests a refusable lifecycle transition; event raisers use verbs
    (`BroadcastEvent`).
  - Side-effect-free `BOOL` predicates use `Is`, `Has`, `Can`, `Are`, `Should`, or 3rd-person verbs (`Contains`,
    `Equals`). Use a property (`{attribute 'monitoring' := 'call'}`) instead of a method for parameterless, cheap,
    side-effect-free, non-throwing predicates; keep a method when the predicate takes parameters (including
    `VAR_OUTPUT`), computes or traverses non-trivially (e.g. loops), or may fail or dereference an optional target.
  - Hooks/handlers use `On<Event>`, `OnBefore<Phase>`, `OnAfter<Phase>` (never bare `Before*`/`After*`, nor `On*` on
    action initiators).
  - Conversions: `To<Target>` from owner/single input (`ToString`, `ToError`); `As<Target>` to reinterpret stored data
    (`AsBool`); `Convert<Source>To<Target>` when naming source (never bare `<Source>To<Target>`); `From<Source>` only on
    noun-named factory/helper programs (`GenericValueFactory.FromIntValue`). `That*` assertion chains (including
    negated predicates like `IsNot*` and `DoesNotContain`) belong only to Testing assertions.
- Properties, `VAR_OUTPUT` values, and state variables use nouns, adjectives, or state predicates (`State`, `Busy`,
  `HasError`; boolean options/policies like `UsePersistentMemory`, `AllowAll` are allowed), never actions. Keep boolean
  names affirmative (`IsReady`, `IsEnabled`, not `IsNotReady`, `NoError`), events past-tense (`StateChanged`), and
  transition conditions as holding facts (`DoorClosed`, `IsTimeoutElapsed`).
- `INamed.Name` display names use `WSTRING` (80 chars) across the API, including constructor name inputs, backing
  storage, and per-test reporter name parameters (longer inputs truncate per IEC rules). Composed paths and diagnostic
  messages keep their separately documented capacities.
- In ADS and workflow names, comments, and DocGen, use `workflow variable` (not `operand`) for a named workflow
  variable, `expected type` (not `shape`) for the type class and byte size an ADS request must match, `symbol info` (not
  `lookup`) for a symbol's index group and offset, and `request` (not `transfer`) for one ADS command.
