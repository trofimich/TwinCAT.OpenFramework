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

### Naming Conventions

- Names must express role and behavior: distinguish configuration, current state, and observation, and name specific
  actions or failure causes when generic words obscure meaning (e.g. `ThrowOnGetMessage`, not `FailMessage`). Use
  `directory` for a file system directory.
- Do not rename clear identifiers for stylistic uniformity, third-party APIs, or existing public APIs solely for style
  without owner approval (remaining deviations are tracked in `BACKLOG.md`).
- `UPPER_SNAKE_CASE`: type aliases, structs, unions, enum types/values, and data-record/descriptor FBs that neither
  directly nor indirectly inherit from `Object` (e.g. `ERROR`, `READ_ONLY_ERROR`, `GENERIC_VALUE`).
- `UPPER_SNAKE_CASE` for constants declared in `VAR CONSTANT`, `VAR_OUTPUT CONSTANT`, `VAR_GLOBAL CONSTANT`, and
  `VAR_GENERIC CONSTANT`, including local, private, and test constants; omit leading underscores. `VAR_INPUT CONSTANT`
  and `VAR_IN_OUT CONSTANT` declare parameters and follow the parameter convention. Tool-generated `stLibVersion_*`
  identifiers in `Global_Version` GVLs are exempt.
- Keep constants in the narrowest owning scope; for serialized schema fields follow `DESIGN.md#architecture--design`
  (shared fields in the common configuration type, element-specific fields in the declaring FB or nearest common base).
- `PascalCase`: all other FBs/classes without type prefixes (`List`, `AutomationRunner`); interfaces with a leading `I`
  named for a client-facing role noun or `-able` capability without implementation details (`IAutomationComponent`);
  public, protected, and internal methods and properties.
- `_PascalCase` for private FB/class fields (`_AllocationFailed`); `camelCase` for private methods and properties
  (`cleanupTaskMemory`, `currentState`), local variables, and parameters.
- No Hungarian or type prefixes (`p`, `b`, `s`, `str`, `n`, `i`, `a`, etc.) on variables, parameters, or pointers; use
  semantic names (`data`, `targetWords`, `currentLength`, `newMemory`). Single-letter names (`i`, `j`, `k`) are allowed
  only for simple integer loop counters. Preserve TwinCAT lifecycle parameter names (`bInitRetains`, `bInCopyCode` in
  `FB_init` and `FB_exit`).
- Name executable members (methods, actions, functions, including private/test helpers `test*`, `check*`, `assert*`)
  with a verb or verb phrase, never a bare noun (`GetConfigurationValueType`, not `ConfigurationValueType`). Describe
  the contracted action and side effects rather than internal mechanisms unless contracted. Use one verb family per
  meaning:
  - `Get`: returns an existing value or deterministic mapping; invalid input may raise.
  - `Find`: searches; absence is an expected outcome reported via the return value.
  - `Try<Verb>`: obeys the Try contract (never raises).
  - `Create` allocates/constructs; `Parse`/`Format` convert between text and values; `Read`/`Write` consume or produce
    stream/document/cursor data; `Validate`/`Check` verify; `Request<Action>` asks for a refusable lifecycle transition.
  - Side-effect-free `BOOL` predicates start with `Is`, `Has`, `Can`, `Are`, `Should`, or use third-person verbs
    (`Contains`, `Equals`).
  - Framework hooks and event handlers use `On<Event>`, including `OnBefore<Phase>` and `OnAfter<Phase>` (never bare
    `Before*`/`After*`); members that initiate an action never start with `On`.
  - Conversions: `To<Target>` when the owner or single argument defines the source (`ToString`, `ToError`);
    `As<Target>` to read the stored value as another type (`AsBool`); `Convert<Source>To<Target>` when the source must
    be named (never bare `<Source>To<Target>`).
  - `From<Source>` is restricted to factory/value-helper programs whose type name supplies the noun
    (`GenericValueFactory.FromIntValue`), and fluent `That*` / `ToBe` chains to the Testing assertion API.
  - Follow helper prefixes (`Internal`, `safeCall`) directly with a verb (`InternalAppend`).
- Name properties, `VAR_OUTPUT` values, and state variables with a noun, adjective, or state predicate (`State`,
  `Busy`, `HasError`), not an action; boolean options and policy instances are allowed (`UsePersistentMemory`,
  `AllowAll`).
- Use affirmative names for boolean variables, parameters, properties, and predicates (`IsReady`, `IsEnabled`, not
  `IsNotReady`, `NoError`) to avoid double negatives with `NOT`.
- Name events (types, identifiers, enum values) as past-tense facts (`StateChanged`), event raisers with verbs
  (`BroadcastEvent`), and state-machine transition conditions by the holding condition (`DoorClosed`,
  `IsTimeoutElapsed`) rather than the action performed.
- `INamed.Name` display names use `WSTRING` (80 chars) across the API, including constructor name inputs, backing
  storage, and per-test reporter name parameters (longer inputs truncate per IEC rules). Composed paths and diagnostic
  messages keep their separately documented capacities.
- Use the project terms in names, comments and DocGen of ADS and workflow code: `workflow variable` for a named local
  variable of a workflow (not `operand`), `expected type` for the element type, byte size and array length that an ADS request
  must match (not `shape`), `symbol info` for the index group and offset read from a symbol (not `lookup`), and `request`
  for one ADS command (not `transfer`). `Get` returns the value and raises when the variable is missing or unsupported.
