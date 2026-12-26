---
name: twincat-scaffolding
description: >-
  Deterministically creates TwinCAT 3.1 Build 4026 source files (.TcPOU, .TcIO, .TcDUT, .TcGVL), registers them
  in-place in .plcproj, and adds Folder/Method/Property members via PowerShell 5.1+ scripts. Use whenever creating new
  TwinCAT objects or adding members/folders to existing .TcPOU or .TcIO files.
---

# TwinCAT Scaffolding (`twincat-scaffolding`)

Use these deterministic PowerShell 5.1+ scripts instead of hand-writing TwinCAT XML, GUIDs, BOMs, or `.plcproj`
entries. Both scripts validate everything in memory before touching disk and exit non-zero without modifying any file
on failure.

## Enforced Invariants

- **Encoding & XML**: Always writes `.Tc*` files as UTF-8 **with BOM** (`EF BB BF`) and `CRLF` (`\r\n`), starts with
  `<?xml version="1.0" encoding="utf-8"?>` and `<TcPlcObject Version="1.1.0.1">`, uses tabs (`\t`) in ST sections, and
  assigns unique lowercase braced `{guid}` IDs to every object, `<Folder>`, `<Method>`, `<Property>`, `<Get>`, and
  `<Set>`.
- **Fail-before-write validation**: Rejects invalid IEC identifiers, duplicate member names (case-insensitive),
  misspelled `Overridden ` folder names (requires `Overriden methods` / `Overriden members`), prohibited DocGen XML
  entities (`&lt;`, `&gt;`, `&amp;`, `&quot;`, `&apos;`), ST/DocGen lines >140 chars (warns >120), `]]>` in CDATA,
  non-empty `.TcIO` accessor bodies, and invalid XML via `XmlDocument.LoadXml` (`PreserveWhitespace = $true`).
- **In-place `.plcproj` editing**: Preserves each `.plcproj`'s existing BOM state and `CRLF`, never re-serializes XML,
  and never modifies Referenced Library entries (`[...]`), `PlaceholderReference`, `.tsproj`, or `.sln`.

---

## 1. Create a New TwinCAT Object (`New-TwinCatObject.ps1`)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/New-TwinCatObject.ps1 `
    -Path <TargetPath> -ObjectKind <Kind> [options]
```

### Supported `-ObjectKind` Defaults

| `-ObjectKind` | Extension | Defaults Applied Automatically |
| --- | --- | --- |
| `FunctionBlock` | `.TcPOU` | `{attribute 'no_explicit_call' := 'do not call this function block directly'}`; `VAR_STAT` `{attribute 'hide'} _ClassName : STRING := __POUNAME();` on non-abstract FBs (omit via `-OmitClassNameField`); optional `-IncludeObjectMetadataProperties` adds `ClassName`, `NamespaceName`, `SelfSize` (`{attribute 'monitoring' := 'call'}`) |
| `Program` | `.TcPOU` | `{attribute 'no_explicit_call' := 'do not call this function block directly'}`; `_ClassName` in `VAR` (never `VAR_STAT`) plus `ClassName` and `NamespaceName` properties automatically omitted for `CurrentNamespace` or `-OmitProgramMetadata` |
| `Function` | `.TcPOU` | `FUNCTION <Name>[ : <ReturnType>]` with **no** `no_explicit_call` and **no** `_ClassName` |
| `Interface` | `.TcIO` | `EXTENDS IObject` unless `-NoExtends` or custom `-Extends` (multiline tab-indented when >=2 bases); adds `{attribute 'hide'}` for `-AccessModifier INTERNAL` or `-Hide`; no `<Implementation>` |
| `Enum` | `.TcDUT` | `{attribute 'qualified_only'}`, `{attribute 'strict'}`, `{attribute 'to_string'}` (use `-BitFlags` or `-AllowDuplicateValues` to keep only `qualified_only`); multiline `TYPE ... ( ... )[ <UnderlyingType>]; END_TYPE` |
| `Struct` | `.TcDUT` | No default attributes (opt-in `-EnableDynamicCreation`, `-PackMode`, `-Attributes`); optional single `-Extends`; multiline `STRUCT ... END_STRUCT` |
| `Union` | `.TcDUT` | No default attributes (opt-in `-PackMode`, `-Attributes`); multiline `UNION ... END_UNION` |
| `Alias` | `.TcDUT` | No default attributes; requires `-TargetType`; single-line `TYPE <Name> : <TargetType>; END_TYPE` |
| `Gvl` | `.TcGVL` | `{attribute 'qualified_only'}`; `VAR_GLOBAL CONSTANT` for `-Constant` or `-ParameterList` (`ParameterList="True"`); opt-in `-LinkAlways` for `.plcproj` |

### Header & Registration Options

- **Header order** (automatic): SPDX MIT license (`-CopyrightYear`, default `2026`; skip with `-NoLicense`) -> blank
  line -> optional comment (`-Summary`, `-Description`, `-CommentStyle Auto|DocGen|Plain`) -> blank line -> attributes
  -> declaration.
- **`-CommentStyle Auto`**: Selects plain `(* ... *)` for `INTERNAL` declarations and paths inside `*.Tests`,
  `*.Samples`, or `*.HowTo`; selects DocGen `(*! ... *)` for public library declarations. Never emits empty tags.
- **Project registration**: Enabled by default (finds nearest parent `*.plcproj` or uses `-ProjectPath`), idempotently
  adds missing `<Folder Include="..." />` and `<Compile Include="..."><SubType>Code</SubType></Compile>`. Pass
  `-SkipProjectRegistration` to skip, or `-Force` to overwrite an existing target file.

### Examples

```powershell
# Concrete FB implementing an interface with Object metadata properties
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/New-TwinCatObject.ps1 `
    -Path Sources\TwinCAT.OpenFramework.Core\Example\SampleService.TcPOU `
    -ObjectKind FunctionBlock -Extends Object -Implements ISampleService `
    -IncludeObjectMetadataProperties -Summary 'Executes sample operations.'

# Test FB (Auto selects plain ST comment, never DocGen)
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/New-TwinCatObject.ps1 `
    -Path Sources\TwinCAT.OpenFramework.Tests\Tests\Core\SampleServiceTest.TcPOU `
    -ObjectKind FunctionBlock -Extends TOF_Testing.SingleCycleTest `
    -Summary 'Verifies SampleService contract.'

# Passive I/O model struct extending base terminal (use -Command when passing PowerShell arrays)
powershell -NoProfile -ExecutionPolicy Bypass -Command "& '.agents/skills/twincat-scaffolding/scripts/New-TwinCatObject.ps1' -Path Sources\TwinCAT.OpenFramework.IO.Models\DigitalIO\Inputs\EL1008\EL1008_EX.TcDUT -ObjectKind Struct -Extends EL1008 -Fields @('WcState AT %I* : BOOL', 'InputToggle AT %I* : BOOL', 'State AT %I* : UINT') -Summary 'Beckhoff EL1008_EX: Extended 8-channel digital input terminal with diagnostics.'"
```

*(Note: With `powershell -File`, pass comma-separated strings for `-Extends`, `-Implements`, and `-Values`, or use
`-Body` / `-Command "& '...' -Fields @(...)"` for multi-element arrays.)*

---

## 2. Add a Folder, Method, or Property (`Add-TwinCatMember.ps1`)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/Add-TwinCatMember.ps1 `
    -Path <ExistingTcPouOrTcIo> -MemberKind Folder|Method|Property [options]
```

### Member Rules

- **`Folder`**: Requires `-FolderPath` (supports nested `Group\Subfolder`). Idempotently creates missing `<Folder>`
  nodes (expanding self-closing parent `<Folder ... />` tags in place). Rejects `FUNCTION` POUs and `Overridden `.
- **`Method`**: Requires `-Name`. Optional `-ReturnType`, `-AccessModifier` (`PUBLIC|PRIVATE|PROTECTED|INTERNAL`),
  `-Abstract`/`-Final`, `-FolderPath`, `-Attributes`, `-Summary`, `-Description`, `-Params` (hashtable/ordered dict or
  `string[]` of `'paramName=description'`), `-CommentStyle`, `-VarDeclaration` (or full `-Declaration`),
  `-Implementation`.
  - On `.TcPOU`: `PRIVATE`, `PROTECTED`, and `INTERNAL` require `-FolderPath` (unless `-AllowRootNonPublic`);
    auto-creates missing `<Folder>` declarations (unless `-RequireExistingFolder`) and appends the required trailing `\`.
  - On `.TcIO`: rejects access modifiers, `-Abstract`/`-Final`, and non-empty `-Implementation` (emits `<Declaration>`
    only).
- **`Property`**: Requires `-Name` and `-ValueType` (or `-Declaration`). `-Accessors Get|Set|GetSet` (default `Get`).
  Adds `{attribute 'monitoring' := 'call'}` by default on both `.TcPOU` and `.TcIO` (disable via
  `-OmitMonitoringAttribute`).
  - On `.TcIO`: emits strictly **bodyless** `<Get>`/`<Set>` (empty `<Declaration><![CDATA[]]></Declaration>`, no
    `<Implementation>`) and rejects non-empty accessor declarations/bodies.

### Examples

```powershell
# Add a PROTECTED hook override in 'Overriden methods' (auto-creates folder + trailing '\')
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/Add-TwinCatMember.ps1 `
    -Path Sources\TwinCAT.OpenFramework.Core\Example\SampleService.TcPOU `
    -MemberKind Method -Name OnExecute -AccessModifier PROTECTED -FolderPath 'Overriden methods' `
    -Summary 'Performs one cycle of sample work.'

# Add a read/write property to an interface (bodyless Get/Set + monitoring attribute)
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/twincat-scaffolding/scripts/Add-TwinCatMember.ps1 `
    -Path Sources\TwinCAT.OpenFramework.Core\Example\ISampleService.TcIO `
    -MemberKind Property -Name Enabled -ValueType BOOL -Accessors GetSet `
    -Summary 'Gets or sets whether the service is enabled.'
```

---

## 3. Post-Generation Check

After generating or updating TwinCAT files, run the read-only static checker on the touched files:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/deliver-change/scripts/Test-TwinCatFiles.ps1 <paths...>
```
