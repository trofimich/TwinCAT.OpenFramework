# TwinCAT 3.1 Build 4026

## Exceptions and Lifecycle

### Exception Usage

- Use return values or state for expected outcomes (allowable absence, pending work, Try failure); use exceptions to
  interrupt and propagate failures outside those outcomes, regardless of frequency. Check invalid arguments, mandatory
  preconditions, and terminal OOM — do not relax validations or bulk-replace agreed exceptions with error codes.
  See [Rational Exception Handling](../Concepts/Exceptions/ExceptionsConcept.md#when-to-use-exceptions).
- Justify new `Throw` or `TRY/CATCH` usage (propagation, handling, or no-throw guarantee). Never throw solely to catch
  an expected outcome and convert it to a status code.
- Every `CATCH` must recover, clean up, convert into a result/diagnostic, or rethrow with context. If execution
  continues after catching, define the post-exception component state — catching alone does not restore invariants.
- `__TRY ... __FINALLY ... __ENDTRY` without `__CATCH` fails to compile, and `__FINALLY` does not run if a secondary
  exception occurs inside `__CATCH`.

### Try Methods and Terminal OOM

- No exception may escape a Try method, including from nested calls or callbacks. Assess resource cleanup, ownership,
  and post-failure state against this contract.
- On terminal OOM, a Try method returns failure with the fatal allocation latch left set.
- Call `DynamicMemoryManager.RaiseIfAllocationFailed` at every task boundary outside Try methods and recoverable
  handlers (`AutomationRunner` does this for tasks it runs; other tasks must call it explicitly).

### Lifecycle Methods

- `FB_init`, `FB_exit`, `FB_reinit`, and their helpers must complete without creating or raising exceptions and must
  not use throwing paths for routine failures.
- TwinCAT calls base `FB_init` implicitly and forwards matching parameter names even when a derived FB extends the
  parameter list; omitting explicit `SUPER^.FB_init` or duplicate base-parameter copying is expected.
- In base `FB_init`, do not call overridable methods or properties that read uninitialized derived instance fields.
  Initialized `VAR_STAT` fields (`_ClassName := __POUNAME()`) are already ready, so a side-effect-free `ClassName`
  getter returning `_ClassName` is safe in `FB_init` without lazy flags.
- In `FB_init`, parameter defaults compile on declarations but cannot be omitted at call sites. Do not declare
  defaults; pass all extra arguments explicitly at every initialization site, including null references for optional
  dependencies.
- The runtime does not invoke `FB_init` or `FB_exit` automatically on `PROGRAM` start or unload; manage program
  resources via a nested FB instance or explicit calls.
- Online Change relocation runs `FB_exit(bInCopyCode := TRUE)` (old instance) -> `FB_init(..., bInCopyCode := TRUE)`
  (new instance, before copy) -> bitwise field copy -> `FB_reinit()`. Design FBs assuming relocation unless
  documented as non-relocatable:
  - In `FB_exit`, guard heap buffers, dynamic children, and retained state behind `IF NOT bInCopyCode`; if a native
    resource cannot survive bitwise copy (`FB_TcMessage`), release it and reset its tracking flag (`_Created := FALSE`)
    so execution lazily recreates it.
  - In `FB_init`, guard initial configuration, side effects, and internal self-address/sub-object bindings behind
    `IF NOT bInCopyCode` (writes to ordinary fields are overwritten by copy anyway).
  - Use `{attribute 'no_copy'}` on borrowed dependencies assigned solely from `FB_init` inputs (validators,
    comparers, `parent`, fixed strategy references) that must reflect relocated targets; assign them unconditionally
    in `FB_init`, and never apply `{attribute 'no_copy'}` to heap pointers or runtime-mutated fields.
  - When an FB stores internal addresses (`ADR(_Static*)`, `REF=` to own/fallback fields, interfaces to embedded
    sub-objects, or raw pointers to own nodes), implement `FB_reinit()` to rebind them after copy, and call
    `SUPER^.FB_reinit()` in derived `FB_reinit()` overrides.

### Memory and Ownership

- TwinCAT skips `FB_exit` for intermediate stack FBs when an exception escapes their method (CODESYS CDS-94841). Use a
  cleanup-dependent local FB only if the method catches all escaping exceptions; otherwise keep it in a persistent
  FB/PROGRAM field or managed heap storage, restricting locals to passive types (`ERROR_MESSAGE`) or FBs with trivial
  `FB_exit`.
- `__DELETE(ptr)` calls `FB_exit` only via a concrete `POINTER TO FB_Type`; deleting via `PVOID` or an interface frees
  memory without `FB_exit`, risking resource/handle leaks.
- Store `__NEW(DerivedFB)` in `POINTER TO DerivedFB` (assigning to `POINTER TO BaseFB` fails with C0032), and check for
  null/OOM before dereferencing into an interface (`itf := derivedPtr^`) or base reference.
- If `FB_exit` violates its contract during `TryRelease`, the helper clears the passed pointer/interface and returns
  `FALSE` without guaranteeing deallocation or clearing aliases; never use or re-delete that partially destroyed object
  via other references.
- Value assignment of FBs performs a bitwise copy without `FB_init` or `FB_exit`, aliasing pointers, references, and
  interfaces. Avoid copying unless documented as supported, and document any non-copyable contract at the declaration
  (it applies even without attributes).
- Apply `{attribute 'no_assign'}` when copying breaks ownership, address bindings, or internal relationships (a
  borrowed dependency alone is insufficient), assessing impact on descendants and callers while preserving valid APIs;
  if a hard error blocks required usage, Build 4026 provides `{attribute 'no_assign_warning'}` (review resulting
  warnings). Obtain owner approval before adding, removing, or switching `no_assign` / `no_assign_warning` on existing
  types; never change them in bulk.

### Exception Objects

- In `Clone`, register dynamic exceptions via `DynamicMemoryManager.RegisterAutoDisposedObject` right after `__NEW` and
  the null guard, before copying payload (plain `__NEW` does not transfer ownership).
- Register outside lifecycle methods (no `FB_init` or deferred OOM registrars). `DynamicMemoryManager` owns registered
  dynamic exceptions until task cleanup; static instances remain caller-owned.
- When adding an exception type or payload, verify that `Clone` preserves the concrete type and all payload rather than
  assuming an inherited `Clone` suffices.
- Never retain exception references past task cleanup or pass them across tasks; copy error state into the Core `ERROR`
  FB (`Data/Errors/ERROR`) for independent long-term diagnostics.

## TwinCAT

### Declarations and Metadata

- Mark every new FB and `PROGRAM` (never `FUNCTION`) with
  `{attribute 'no_explicit_call' := 'do not call this function block directly'}`.
- Provide `ClassName` and `NamespaceName` properties on every new `PROGRAM`.
- Declare `_ClassName : STRING := __POUNAME();` in `VAR_STAT` for FBs (never instance `VAR`), and in `VAR` for
  `PROGRAM` (where `VAR_STAT` is invalid); `FUNCTION` declarations do not use `_ClassName`. Check reused templates
  against all metadata and inheritance rules.
- Extend `IObject` (or `__SYSTEM.IQueryInterface` when `IObject` is intentionally outside the contract) on every new
  root `INTERFACE` so `__QUERYINTERFACE` works, mark internal-only interfaces with `{attribute 'hide'}`, and keep
  interface property `<Get>`/`<Set>` nodes bodyless (empty `<Declaration>` only).
- Mark new `ENUM` types with `{attribute 'qualified_only'}`, `{attribute 'strict'}`, and `{attribute 'to_string'}` by
  default; omit `strict` and `to_string` only for bitflags or duplicate-value (aliased) enums.
- Add no attributes by default to `STRUCT`, `UNION`, or `TYPE` aliases; add `{attribute 'enable_dynamic_creation'}`
  or `{attribute 'pack_mode' := ...}` only when required by heap allocation or binary layout.
- Mark new GVLs with `{attribute 'qualified_only'}`.

### Compiler and Typing Rules

- Match signatures of implemented interface and overridden base members exactly, including parameter names, types, and
  sections (see Lifecycle Methods for derived `FB_init`).
- Do not redeclare fields already defined in a base FB (notably `_ClassName`).
- IEC identifiers are case-insensitive, and parameters/locals shadow instance members; qualify intended members with
  `THIS^.` (`THIS^.Name`), as implicit conversions can let shadowed expressions compile.
- `__QUERYINTERFACE` converts only between interfaces; obtain an FB pointer via `THIS` (`THIS^` is the instance) or
  `__QUERYPOINTER` from an interface.
- Assign an interface returned by a call to a typed local variable before comparing it with another interface or `0`.
- `REFERENCE TO` rules:
  - Check validity via `__ISVALIDREF`; never compare references to `0`.
  - Bind via `REF=`. In a reference property getter, `:=` dereferences the uninitialized return reference and crashes
    the PLC (Access Violation / Page Fault).
  - A `REFERENCE TO` property cannot be made truly read-only: `fb.Prop := val` dereferences and mutates the target even
    without a setter.
  - `REFERENCE TO` method parameters reject non-string literals and direct call results (`Method(ref := GetVal())` does
    not compile); pass an intermediate local variable.
- For `VAR_INPUT` parameters of type `ANY` or `ANY_<type>` (including `actual` and `expected` in assertions), pass
  variables — never literals (even type-prefixed), constants, properties, or direct call results.
- Default parameter values are unsupported for `ANY`/`ANY_<type>` and `VAR_IN_OUT CONSTANT`; pass those arguments
  explicitly.
- For new diagnostic string parameters, use `VAR_INPUT` for `STRING(255)` / `WSTRING(255)` and `VAR_IN_OUT CONSTANT`
  above 255 characters; preserve existing by-reference API signatures.
- An out-of-range literal passed to a subrange parameter (`DINT_INDEX`) fails at compile time; to test a runtime guard,
  assign the invalid value to a local of the underlying integer type and pass that local.
- `TO_STRING` / `TO_WSTRING` return 80 characters for short results and 255 for longer ones, never more; they truncate
  only beyond 255, so `STRING(255)` / `WSTRING(255)` values convert without loss.
- Generic FBs (`VAR_GENERIC CONSTANT`):
  - Initialize every declaration in `VAR_GENERIC CONSTANT`, even when all instances pass explicit arguments. Build 4026
    can report zero `FB_init` inputs for a specialization relying on inherited custom inputs; for reusable tests varying
    only by fixture mode, use a non-generic test configured via `FB_init`.
  - Derived generic FBs must not redeclare `VAR_GENERIC CONSTANT`; specialize the base (`EXTENDS Base<N>`) and use the
    inherited constant (`_ChildCount`) directly in internal arrays and signatures (`ARRAY [0.._ChildCount - 1]`).
  - Generic arrays `ARRAY [0..N - 1]` are empty when `N = 0`; do not add dummy elements or special storage to avoid
    this bound.

### Member Folders

Use these folders for `PROTECTED` and `INTERNAL` methods and properties in the TwinCAT object tree.
For a `PROGRAM`, use the service group.

| Member role | Methods only | Includes properties |
| --- | --- | --- |
| Override of a hook inherited from a base FB | `Overriden methods` | `Overriden members` |
| Hook introduced by this FB for descendants to override, with or without a default implementation | `Methods to override` | `Members to override` |
| Other service members | `Service methods` | `Service members` |

- Choose the name separately for each group. Use the `members` name when that group contains at least one property.
- Use the folder names exactly as shown, including the spelling `Overriden`.
- In `.TcPOU` files, use a `<Folder Name="...">` entry and set each grouped member's `FolderPath` to
  the matching folder path with a trailing backslash. Preserve useful subfolders within each group.

### Source Files and Projects

- Use UTF-8 with BOM and CRLF for TwinCAT source files (`.TcPOU`, `.TcDUT`, `.TcIO`, `.TcGVL`, etc.), preserving XML
  structure, CDATA, and existing IDs. Edit `.plcproj` in place without re-serializing XML.
- Start new object files with `<?xml version="1.0" encoding="utf-8"?>` and `<TcPlcObject Version="1.1.0.1">`,
  generating new unique GUIDs for the object and every nested element with an `Id` (methods, properties, accessors,
  folders). Place each object in its subsystem folder and register
  `<Compile Include="relative\path"><SubType>Code</SubType></Compile>` (plus `<Folder Include="...">` for new folders)
  in `.plcproj`.
- Preserve Referenced Library entries in `.plcproj`: keep square brackets in `Resolution` and `DefaultResolution`
  (project references) and do not alter library identity, `VirtualLibrary`, `PlaceholderReference`, or
  `PlaceholderResolution` without explicit instruction.
- Actual library resolution differs from source files, and valid XML does not imply ST compilation.
- For I/O models, derive data types, field widths, and mailbox/CoE support from the exact device revision and selected
  PDOs — never from ADC resolution or EL/EP prefixes alone.
