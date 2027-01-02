# TwinCAT 3.1 Build 4026

## Exceptions and Lifecycle

### Exception Usage

- Use return values or state for expected outcomes (allowable absence, pending work, Try failure — never throw just to
  catch and convert to a status code) and exceptions for failures outside them, regardless of frequency. Validate
  arguments, preconditions, and terminal OOM; do not relax checks or bulk-replace agreed exceptions with error codes,
  and justify new `Throw` or `TRY/CATCH` usage (propagation, handling, or no-throw guarantee; see
  [Rational Exception Handling](../Concepts/Exceptions/ExceptionsConcept.md#when-to-use-exceptions)).
- Standard Beckhoff FBs signal operational failures via outputs or HRESULT. Check these results without a dedicated
  `TRY/CATCH`. This guarantee does not extend to OpenFramework or arbitrary third-party code.
- With valid memory, `ExceptionManager.GetLastException` returns a non-null diagnostic without throwing, allocating
  or calling callbacks. Skip catches solely for retrieval. Keep necessary handlers for subsequent inspection,
  cloning, propagation and callbacks.
- Every `CATCH` must recover, clean up, convert to a result/diagnostic, or rethrow with context, and define
  post-exception state if execution continues (catching alone does not restore invariants).
- `__TRY ... __FINALLY ... __ENDTRY` requires `__CATCH` to compile, and `__FINALLY` is skipped if `__CATCH` raises a
  secondary exception.
- On structured exception unwind from a `METHOD`, TwinCAT does not copy `VAR_OUTPUT` (`=>`) parameters back to the
  caller; contracts and callers must not rely on `VAR_OUTPUT` values when an exception is thrown.
- `Tc2_System.F_RaiseException`, `ExceptionManager.Throw` (for non-null exceptions),
  `ExceptionManager.RethrowLastException`, `Exceptions.Throw*` (and library wrappers such as
  `WorkflowExceptions.Throw*` / `FileSystemExceptions.Throw*`), `DynamicMemoryManager.RaiseAllocationFailure`,
  `DynamicMemoryManager.EnsureAllocated` (on null), `DynamicMemoryManager.AllocateBytes` (on zero size or OOM), and
  internal `throw*` helpers initiate structured stack unwinding immediately on the throwing path and never return
  normally to the following statement.
- Never place unreachable `RETURN;` statements or fallback return guards (e.g., `IF taskIndex = 0 THEN RETURN; END_IF`
  after `DynamicMemoryManager.GetCurrentTaskIndex`) after these throwing calls; perform any required state resets,
  lock releases, or cleanup before throwing or inside `__CATCH` / `__FINALLY` (observing `__FINALLY` and CDS-94841
  rules).

### Try Methods and Terminal OOM

- Try method: any method starting with `Try` (regardless of case or visibility). No exception may escape it, including
  from nested calls or callbacks; verify cleanup, ownership, and post-failure state against this contract. If a Try
  method directly catches terminal OOM, it returns failure, sets contracted outputs, and releases owned resources. If a
  nested operation already handled OOM, the outer Try method relies on that operation's actual result — the global latch
  alone does not force `FALSE`, clear outputs, or trigger rollback (in particular, a completed release may return
  `TRUE`).
- Terminal OOM: failed dynamic allocation after which subsequent PLC cycles must not continue.
  `DynamicMemoryManager.EnsureAllocated` / `AllocateBytes` / `RaiseAllocationFailure` detect null immediately, set the
  application-wide fatal allocation latch, and raise `RTSEXCPT_OUT_OF_MEMORY`; only application reinitialization clears
  it (never manual reset). Successful allocations do not read the latch. After a caught OOM, remaining work in the
  current cycle (later roots, error policies, I/O, logging, cleanup) may still execute before the final task boundary
  raises `RTSEXCPT_OUT_OF_MEMORY`.
- `DynamicMemoryManager.RaiseIfAllocationFailed` throws while the latch is set; call it outside Try methods and
  recoverable handlers at both task boundaries — at task entry before work and as the final action after handlers and
  `CleanupMemory` (`AutomationRunner.Execute` and standalone `TestRunner.Execute(cleanupTaskMemory := TRUE)` enforce
  both boundaries; standalone tasks and `TestRunner.Execute(cleanupTaskMemory := FALSE)` hosts must call both
  explicitly). Do not poll `HasAllocationFailed` or `RaiseIfAllocationFailed` internally across methods, phases, or
  `__CATCH` blocks.

### Lifecycle Methods

- `FB_init`, `FB_exit`, `FB_reinit`, and their helpers must complete without creating or raising exceptions and must
  not use throwing paths for routine failures.
- TwinCAT calls base `FB_init` implicitly and forwards matching parameter names even when a derived FB extends the
  parameter list; omit explicit `SUPER^.FB_init` and duplicate base-parameter copying.
- In base `FB_init`, do not call overridable methods or properties that read uninitialized derived instance fields.
  Initialized `VAR_STAT` fields (`_ClassName := __POUNAME()`) are ready, so a side-effect-free `ClassName` getter
  returning `_ClassName` is safe without lazy flags.
- `FB_init` parameter defaults compile on declarations but cannot be omitted at call sites: do not declare defaults;
  pass all extra arguments explicitly, including null references for optional dependencies.
- `PROGRAM` start/unload does not invoke `FB_init` or `FB_exit` automatically; manage program resources via a nested FB
  instance or explicit calls.
- Online Change relocation runs `FB_exit(bInCopyCode := TRUE)` (old) -> `FB_init(..., bInCopyCode := TRUE)` (new,
  before copy) -> bitwise field copy -> `FB_reinit()`. Assume relocation unless documented as non-relocatable:
  - `FB_exit`: guard heap buffers, dynamic children, and retained state with `IF NOT bInCopyCode`; release native
    resources that cannot survive bitwise copy (`FB_TcMessage`) and reset their flag (`_Created := FALSE`) for lazy
    recreation.
  - `FB_init`: guard initial configuration, side effects, and internal self-address/sub-object bindings with
    `IF NOT bInCopyCode`.
  - Apply `{attribute 'no_copy'}` only to borrowed dependencies assigned unconditionally from `FB_init` inputs
    (validators, comparers, `parent`, fixed strategies) so they track relocated targets; never apply it to heap pointers
    or runtime-mutated fields.
  - If an FB stores internal addresses (`ADR(_Static*)`, `REF=` to own/fallback fields, interfaces to embedded
    sub-objects, or raw pointers to own nodes), rebind them in `FB_reinit()` and call `SUPER^.FB_reinit()` in derived
    overrides.

### Memory and Ownership

- Keep dynamic allocation and per-cycle execution time bounded (PLC determinism: no unbounded loops, recursion, or
  cyclic heap churn).
- TwinCAT skips `FB_exit` for intermediate stack FBs when an exception escapes their method (CODESYS CDS-94841). Keep a
  cleanup-dependent local FB only when catching all escaping exceptions; otherwise store it in a persistent FB/`PROGRAM`
  field or managed heap storage, restricting locals to passive types (`ERROR_MESSAGE`) or FBs with trivial `FB_exit`.
- `__DELETE(ptr)` calls `FB_exit` only via a concrete `POINTER TO FB_Type`; deleting via `PVOID` or an interface frees
  memory without `FB_exit`.
- Store `__NEW(DerivedFB)` in `POINTER TO DerivedFB` (`POINTER TO BaseFB` fails with C0032), and verify immediately via
  `DynamicMemoryManager.EnsureAllocated` (or a local rollback branch calling `RaiseAllocationFailure` when state must
  be restored before raising) before dereferencing into an interface (`itf := derivedPtr^`) or base reference. Use
  `DynamicMemoryManager.AllocateBytes` for dynamic byte buffers.
- If `FB_exit` violates its contract during `TryRelease`, the helper clears the passed pointer/interface and returns
  `FALSE` without guaranteeing deallocation or clearing aliases; never use or re-delete that object via other
  references.
- FB value assignment performs a bitwise copy without `FB_init` or `FB_exit`, aliasing pointers, references, and
  interfaces. Avoid undocumented copying and document non-copyable contracts at the declaration (they apply even without
  attributes).
- Apply `{attribute 'no_assign'}` when copying breaks ownership, address bindings, or internal relationships (borrowed
  dependencies alone do not require it); use `{attribute 'no_assign_warning'}` in Build 4026 only when a hard error
  blocks valid usage (review resulting warnings). Obtain owner approval before adding, removing, or switching
  `no_assign` / `no_assign_warning` on existing types; never change them in bulk.

### Exception Objects

- In `Clone`, call `DynamicMemoryManager.RegisterAutoDisposedObject` right after `__NEW` and the null guard, before
  copying payload (plain `__NEW` does not transfer ownership). Register outside lifecycle methods (no `FB_init` or
  deferred OOM registrars); `DynamicMemoryManager` owns registered dynamic exceptions until task cleanup, while static
  instances remain caller-owned.
- Verify that `Clone` preserves the concrete type and all payload on every new or extended exception type rather than
  relying on an inherited `Clone`.
- Never retain exception references past task cleanup or pass them across tasks; copy diagnostics into the Core `ERROR`
  FB (`Data/Errors/ERROR`).

## TwinCAT

### Native FB state

- Reuse native FB command and status inputs/outputs only when their semantics match the required lifecycle. For
  edge-triggered FBs, distinguish an active request (`bBusy`) from a submitted request whose terminal result has
  not yet been consumed. Preserve rearming, polling, result consumption and cleanup before releasing borrowed
  resources.

### Declarations and Metadata

- Mark every new FB and `PROGRAM` (never `FUNCTION`) with
  `{attribute 'no_explicit_call' := 'do not call this function block directly'}`.
- Provide `ClassName` and `NamespaceName` properties on every new `PROGRAM` (except library
  `PROGRAM INTERNAL CurrentNamespace`, which exposes only `Name` to retrieve the library namespace and has no
  `_ClassName`, `ClassName`, or `NamespaceName`).
- Declare `_ClassName : STRING := __POUNAME();` in `VAR_STAT` for FBs (never instance `VAR`), and in `VAR` for
  `PROGRAM` (where `VAR_STAT` is invalid; exempt `CurrentNamespace` above); `FUNCTION` declarations do not use
  `_ClassName`. Check reused templates against all metadata and inheritance rules.
- Extend `IObject` (or `__SYSTEM.IQueryInterface` when `IObject` is intentionally outside the contract) on every new
  root `INTERFACE` so `__QUERYINTERFACE` works, mark internal-only interfaces with `{attribute 'hide'}`, and keep
  interface property `<Get>`/`<Set>` nodes bodyless (empty `<Declaration>` only).
- Mark new `ENUM` types with `{attribute 'qualified_only'}`, `{attribute 'strict'}`, and `{attribute 'to_string'}` by
  default; omit `strict` and `to_string` only for bitflags or duplicate-value (aliased) enums.
- Add no attributes by default to `STRUCT`, `UNION`, or `TYPE` aliases; add `{attribute 'enable_dynamic_creation'}`
  or `{attribute 'pack_mode' := ...}` only when required by heap allocation or binary layout.
- Mark new GVLs with `{attribute 'qualified_only'}`.

### Compiler and Typing Rules

- A public `INTERFACE` can declare `METHOD INTERNAL` and `PROPERTY INTERNAL`. These members are callable through the
  interface within its library. See `IChildAutomationComponent.CheckResetInterlocks` for the method pattern. Check
  concrete FB visibility separately. An `INTERNAL` interface method does not guarantee that the implementing FB
  accepts `METHOD INTERNAL`. Where required, use a hidden `INTERFACE INTERNAL` with unqualified methods and hidden
  public `METHOD FINAL` implementations. Hiding does not enforce access control ([Tasks.md](../Docs/Decisions/Tasks.md)).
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
  - Passing a `REFERENCE TO T` variable directly to `ANY` (`__SYSTEM.AnyType`) does not report `T`'s type class at
    runtime (it passes an unsupported `TypeClass` to `GenericTypeClasses`); keep a `POINTER TO T` and pass
    `ptr^` when a target variable must be forwarded dynamically to `ANY`.
- For `VAR_INPUT` parameters of type `ANY` or `ANY_<type>` (including `actual` and `expected` in assertions), pass
  variables — never literals (even type-prefixed), constants, properties, or direct call results.
- Default parameter values are unsupported for `ANY`/`ANY_<type>` and `VAR_IN_OUT CONSTANT`; pass those arguments
  explicitly.
- For new diagnostic string parameters, use `VAR_INPUT` for `STRING(255)` / `WSTRING(255)` and `VAR_IN_OUT CONSTANT`
  above 255 characters; preserve existing by-reference API signatures.
- An out-of-range literal passed to a subrange parameter (`DINT_INDEX`) fails at compile time; to test a runtime guard,
  assign the invalid value to a local of the underlying integer type and pass that local.
- `TO_UXINT` is not defined in Build 4026 (`C0046`); convert `PVOID` / pointer addresses via `TO_ULINT(...)` into
  `ULINT` locals (consistent with `Object.GetHashCode`).
- `TO_STRING` / `TO_WSTRING` return 80 characters for short results and 255 for longer ones, never more; they truncate
  only beyond 255, so `STRING(255)` / `WSTRING(255)` values convert without loss.
- `STRING` and `WSTRING` variables (including `VAR_IN_OUT`, `VAR_IN_OUT CONSTANT`, and `REFERENCE TO STRING` /
  `REFERENCE TO WSTRING` after `__ISVALIDREF`) support zero-based index access `str[i]` directly (`BYTE` for `STRING`,
  `WORD` for `WSTRING`); do not declare intermediate `POINTER TO BYTE`/`WORD`/`STRING`/`WSTRING` locals via `ADR` just
  for indexing.
- Generic FBs (`VAR_GENERIC CONSTANT`):
  - Initialize every declaration in `VAR_GENERIC CONSTANT`, even when all instances pass explicit arguments. Build 4026
    can report zero `FB_init` inputs for a specialization relying on inherited custom inputs; for reusable tests varying
    only by fixture mode, use a non-generic test configured via `FB_init`.
  - Derived generic FBs must not redeclare `VAR_GENERIC CONSTANT`; specialize the base (`EXTENDS Base<N>`) and use the
    inherited constant (`CHILD_COUNT`) directly in internal arrays and signatures (`ARRAY [0..CHILD_COUNT - 1]`).
  - Generic arrays `ARRAY [0..N - 1]` are empty when `N = 0`; do not add dummy elements or special storage to avoid
    this bound.

### Member Folders

Group non-public (`PRIVATE`, `PROTECTED`, `INTERNAL`) methods/properties per role, choosing `... methods` vs
`... members` (when the group includes at least one property) independently per group, using exact names (including
`Overriden`):
- Inherited hook overrides: `Overriden methods` / `Overriden members`
- Hooks introduced for descendants (with or without default body): `Methods to override` / `Members to override`
- Other service members (and all non-public `PROGRAM` members): `Service methods` / `Service members`
- In `.TcPOU`, declare `<Folder Name="...">`, set each member's `FolderPath` with a trailing `\`, and preserve useful
  subfolders within each group.

### Source Files and Projects

- Use UTF-8 with BOM and CRLF for TwinCAT source files (`.TcPOU`, `.TcDUT`, `.TcIO`, `.TcGVL`, etc.), preserving XML
  structure, CDATA, and existing IDs. Edit `.plcproj` in place without re-serializing XML.
- Start new object files with `<?xml version="1.0" encoding="utf-8"?>` and `<TcPlcObject Version="1.1.0.1">`,
  generating new unique GUIDs for the object and every nested element with an `Id` (methods, properties, accessors,
  folders). Place each object in its subsystem folder and register
  `<Compile Include="relative\path"><SubType>Code</SubType></Compile>` (plus `<Folder Include="...">` for new folders)
  in `.plcproj`.
- In `.plcproj`, agents may only add, remove, or rename `<Compile>` and `<Folder>` entries in place. Never touch
  library reference sections (`<PlaceholderReference>`, `<PlaceholderResolution>`, `<LibraryReference>`,
  `<ProjectReference>`) or `<PropertyGroup>` library identity metadata (`<LibraryReferences>`, `<VirtualLibrary>`,
  `<Placeholder>`, `<DefaultNamespace>`, `<Title>`, `<Company>`, `<ProjectVersion>`,
  `<LanguageModelAttributeForLibrary>`) without explicit owner instruction; always keep square brackets `[...]` in
  `Resolution` and `DefaultResolution` for Referenced Libraries (`Test-TwinCatFiles.ps1` enforces this against `HEAD`).
- Preserve `Disabled` attributes on `<Project>` nodes in `.tsproj` and project `.Build.0` entries in `.sln` (for all
  configurations); do not modify, regenerate, or re-save `.tsproj`/`.sln` without explicit instruction.
- Actual library resolution differs from source files, and valid XML does not imply ST compilation.
- For I/O models, derive data types, field widths, and mailbox/CoE support from the exact device revision and selected
  PDOs — never from ADC resolution or EL/EP prefixes alone (see [IOModels.md](../Guides/IOModels.md)).
