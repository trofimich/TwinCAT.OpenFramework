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

- Keep methods focused and flat with guards and early `RETURN`. Inline single-use relay locals when ST permits and
  clarity, evaluation order, types and exception semantics are preserved. Keep locals that clarify intent or avoid repetition.
- Forward `VAR_IN_OUT` / `VAR_OUTPUT` buffers directly when fresh, disposable or safe to overwrite in place. Bind a
  `VAR_OUTPUT` directly to the method return variable when ST permits, the types are compatible, and a local would
  only copy the value to the result with identical behavior on all exit paths. Keep a local when needed to validate
  or convert the output, preserve a different result on another exit path, or prevent aliasing or partial mutation
  of caller-owned or shared state on failure.
- Reuse owned FB values when lifetime and semantics match. Keep separate state, snapshots or meaningful names when
  they protect correctness or improve readability.
- Extract `PRIVATE` helpers ([TWINCAT.md](TWINCAT.md#member-folders)) only when mixed phases, deep branching, or
  branch-specific locals obscure the main flow — never for line count from multiline calls, and never fragmenting
  linear steps or short checks. Preserve `__TRY`/`__CATCH` and stack-unwind safety, `__POUNAME()`/`__POSITION()`
  diagnostics, and `estimated-stack-usage` budgets.

### Naming Conventions

- Use maximally clear, self-explanatory names across all identifiers (no vague words or ad-hoc abbreviations like
  `cfg`/`cnt`/`msg`; domain acronyms like `ADS`, `POU`, `PDO`, `OOM` are fine). Avoid generic placeholder nouns
  (`Item`, `Value`, `Data`, `Info`) and bare verbs without their target object (`Parse`, `Serialize`) when a concrete
  domain entity exists in the same type/interface family (`GetArrayElement` alongside `IsArray`/`GetArrayLength`,
  `ParseDocument` alongside `BeginDocument`/`EndDocument`). Keep terminology consistent across sibling types,
  interfaces, and their DocGen: distinguish `*Buffer` (working/scratch buffer) from stored state, `*Size` (byte size),
  `*Length` (character/element count), and `*Capacity` (buffer capacity). Express contracted role and behavior, not
  internal mechanics: distinguish configuration, state, and observation, name specific actions or failure causes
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
  (`cleanupTaskMemory`, `currentState`), locals, and parameters. Do not use `Abstract` or `Base` prefixes for
  `FUNCTION_BLOCK ABSTRACT`: name abstract base FBs after their domain role paired with the corresponding interface
  `I<Name>` / `<Name>` (e.g., `ITimer` / `Timer`, `ITask` / `Task`, `IEventLoggerAlarm` / `EventLoggerAlarm`,
  `IAlarmGroup` / `AlarmGroup`, `IRangeAnalogValueConverter` / `RangeAnalogValueConverter`).
- No Hungarian/type prefixes (`p`, `b`, `s`, `str`, `n`, `i`, `a`, etc.) on variables, parameters, or pointers (`data`,
  `targetWords`, `currentLength`, `newMemory`); single-letter `i`, `j`, `k` are only for simple integer loop counters,
  and TwinCAT `bInitRetains` / `bInCopyCode` are preserved in `FB_init` / `FB_exit`.
- Name methods, actions and functions with a verb phrase (`GetConfigurationValueType`, `test*`, `check*`, `assert*`).
  After a qualifier, start the operation with a verb (`InternalAppend`, `safeCall*`). Use the special forms below for
  predicates, hooks, conversions and assertion chains.
  - `Get` returns an existing/mapped value (invalid/missing input may raise); `Find` searches (absence expected);
    `Try<Verb>` follows the Try contract ([TWINCAT.md](TWINCAT.md#try-methods-and-terminal-oom)).
  - `Create` constructs/allocates; `Parse`/`Format` convert text <-> values; `Read`/`Write` perform stream/document/cursor
    I/O; `Validate`/`Check` verify; `Request<Action>` requests a refusable lifecycle transition; event raisers use verbs
    (`BroadcastEvent`).
  - Side-effect-free `BOOL` predicate methods use `Is`, `Has`, `Can`, `Are`, `Should`, or 3rd-person verbs (`Contains`,
    `Equals`); see [DESIGN.md](DESIGN.md#architecture--design) for property vs method selection.
  - Hooks/handlers use `On<Event>`, `OnBefore<Phase>`, `OnAfter<Phase>` (never bare `Before*`/`After*`, nor `On*` on
    action initiators).
  - Conversions: `To<Target>` from owner/single input (`ToString`, `ToError`); `As<Target>` to reinterpret stored data
    (`AsBool`); `Convert<Source>To<Target>` when naming source (never bare `<Source>To<Target>`); `From<Source>` only on
    noun-named factory/helper programs (`GenericValueFactory.FromIntValue`). `That*` assertion chains (including
    negated predicates like `IsNot*` and `DoesNotContain`) belong only to Testing assertions.
- Properties, `VAR_OUTPUT` values, and state variables use nouns, adjectives, or state predicates (`State`, `Busy`,
  `HasError`; boolean options/policies like `UsePersistentMemory`, `AllowAll` are allowed), never actions. On `BOOL`
  properties and states, keep `Has*`/`Can*` for ownership and permissions and `Is*` when the name reads as a noun
  phrase (`IsDynamicInstance`) or collides with an action verb; omit `Is` on unambiguous adjectives/participles
  (`Configured`, `Running`, `Finished`, `BoundToIO`). Keep boolean names affirmative (`Ready`, `Enabled`, not
  `IsNotReady`, `NoError`), events past-tense (`StateChanged`), and transition conditions as holding facts
  (`DoorClosed`, `TimeoutElapsed`).
- `INamed.Name` display names use `WSTRING` (80 chars) across the API, including constructor name inputs, backing
  storage, and per-test reporter name parameters (longer inputs truncate per IEC rules). Composed paths and diagnostic
  messages keep their separately documented capacities.
- In ADS and workflow names, comments, and DocGen, use `workflow variable` (not `operand`) for a named workflow
  variable, `expected type` (not `shape`) for the type class and byte size an ADS request must match, `symbol info` (not
  `lookup`) for a symbol's index group and offset, and `request` (not `transfer`) for one ADS command.
