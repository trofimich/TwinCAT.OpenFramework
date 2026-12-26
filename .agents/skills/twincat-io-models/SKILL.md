---
name: twincat-io-models
description: >-
  Procedure and review checklist for modeling Beckhoff EtherCAT I/O terminals in TwinCAT.OpenFramework.IO.Models
  (TOF_IOModels). Use whenever adding, modifying, testing, or reviewing I/O terminal .TcDUT models and Guides/IOModels.md.
---

# EtherCAT I/O Models Procedure & Checklist (`twincat-io-models`)

Follow `Guides/IOModels.md` and `AgentRules/TWINCAT.md` whenever creating, updating, testing, or reviewing Beckhoff I/O
terminal models in `Sources/TwinCAT.OpenFramework.IO.Models/` (`TOF_IOModels`).

## 1. Passive Model Contract

Every terminal `.TcDUT` is a passive PLC `STRUCT` using `AT %I*` / `AT %Q*` located fields:

- Does **not** configure EtherCAT terminals, PDO assignments, scaling, or CoE parameters.
- Does **not** create hardware links automatically or validate physical readings (an unlinked `%I*` reads `0` and can
  look valid unless bus and channel status are checked).
- Does **not** advance serial or fieldbus protocols on its own.
- Is **single-task** unless externally synchronized; copying a record copies current values only without creating I/O
  links or providing an atomic multi-field snapshot.
- Is **not** a packed EtherCAT wire buffer: `SIZEOF(record)` includes compiler alignment padding; do **not** add
  `{attribute 'pack_mode' := ...}` unless an explicit binary-layout contract requires it.

## 2. Step-by-Step Authoring Procedure

### Step 1 — Verify Exact Hardware & ESI Specification

- Derive every channel, IEC data type, direction (`%I*` vs `%Q*`), `TxPDO`/`RxPDO` index, CoE subindex, firmware or
  hardware revision requirement, and CoE mailbox presence strictly from the exact Beckhoff ESI XML and terminal
  documentation.
- **Never** guess PDO width from ADC resolution (for example, `EL3078` uses 32-bit `REAL` at `0x60n0:13`, not `INT`).
- **Never** infer CoE mailbox support from the `EL` vs `EP` prefix alone.
- Record the exact selected PDO boundary and explicitly list excluded optional, compact, or alternative PDO modes.

### Step 2 — Folder Placement, Naming, and Channel Reuse

- Place `.TcDUT` files under:
  `Sources/TwinCAT.OpenFramework.IO.Models/<Category>/[<Direction>/]<TERMINAL_ID>/`
  (for example `AnalogIO/Inputs/EL3078/`, `DigitalIO/Inputs/EP1809_0021/`, `Weighing/EL3356/`, `PowerMeasurement/EL3413/`).
- Use `UPPER_SNAKE_CASE` for all type and folder names, replacing hyphens in product modification codes with `_`
  (e.g., `EP1809-0021` -> `EP1809_0021`, `EL3356-0010` -> `EL3356_0010`).
- Reuse existing shared channel structs whenever the PDO layout and status semantics match (`ANALOG_INPUT_INT_CHANNEL`,
  `ANALOG_INPUT_DINT_CHANNEL`, `ANALOG_INPUT_REAL_CHANNEL`, `RTD_INPUT_CHANNEL`, `THERMOCOUPLE_INPUT_CHANNEL`,
  `COUNTER_CHANNEL`, etc.). Create a specialized `*_CHANNEL` struct only when status or PDO fields differ.

### Step 3 — Build Extended Diagnostic Struct (`<TERMINAL>_EX`)

Declare `TYPE <TERMINAL>_EX EXTENDS <TERMINAL> :` with the exact slave `InfoData` fields supported by that terminal:

| Field | Type & Location | Inclusion Rule |
| --- | --- | --- |
| `WcState` | `AT %I* : BOOL` | Always include (`TRUE` = EtherCAT process-data exchange failed; inputs invalid). |
| `InputToggle` | `AT %I* : BOOL` | Include **only** on terminals with an input-update toggle (change bit, **not** a "data OK" flag). Omit on pure output terminals (`EL4xxx_EX`, `EP2xxx_EX`). |
| `State` | `AT %I* : UINT` | Always include (acyclic EtherCAT slave/link state; does not prove live channel validity). |
| `AdsAddr` | `AT %I* : Global.AMSADDR` | Include **only** when the terminal has a CoE mailbox. **Omit** on simple discrete IP67 boxes (`EP1008_0001`, `EP1008_0002`, `EP1018_0001`, `EP1809_0021`, `EP2008_0001`, `EP2008_0002`, `EP2809_0021`, `EP2624_0002`); **keep** on analog/serial EP boxes with CoE (`EP3174_0002_EX`, `EP4174_0002_EX`, `EP6001_0002_EX`, `EP6002_0002_EX`). |

### Step 4 — Scaffold, Document, and Sync Guide

1. Generate the `.TcDUT` files and register them in `TwinCAT_OpenFramework_IO_Models.plcproj` using
   `.agents/skills/twincat-scaffolding/SKILL.md` (`New-TwinCatObject.ps1 -ObjectKind Struct`, no default attributes).
2. Write DocGen comments per `.agents/skills/twincat-docgen/SKILL.md`, explicitly documenting:
   - Passive contract (no config/linking/validation/atomicity/wire packing).
   - Selected PDO indices, revision/firmware preconditions, and excluded optional/compact PDOs.
   - Channel validity semantics, scaling/units, selector handshake rules (for power terminals, read `VariantValue` only
     after input `Index` — and `Channel` on Auxiliary — confirms the requested output selector and status is valid), and
     device-specific relay ratings when applicable.
3. Update the mapping and mailbox tables in `Guides/IOModels.md` to stay synchronized with the library.

### Step 5 — Tests & Commissioning Checks

1. Add PLC field type and byte-width assertions via `ANY` (passing typed local variables, never literals or properties)
   in `IOModelsTest` (`Sources/TwinCAT.OpenFramework.Tests/Tests/Devices/IO/`).
2. Queue hardware and TwinCAT XAE checks in `Audit/VALIDATION.md` (unit tests cannot verify physical wiring or XAE
   links):
   - Matching PDO selection and terminal revision/firmware in XAE.
   - Exact direction and bit width of every linked field (never mask mismatches via truncation).
   - Presence/absence of `InputToggle` and `AdsAddr` against the real slave's `InfoData`.
   - Commissioning verification of bus loss (`WcState`), channel faults, selector switching, scaling, and recovery.

## 3. Review Checklist

- Confirm no `pack_mode` or default attributes were added to `STRUCT` declarations without an explicit contract.
- Verify every field type, direction, `InputToggle`, and `AdsAddr` matches the documented Beckhoff ESI/PDO layout.
- Verify `Guides/IOModels.md`, `IOModelsTest`, `TwinCAT_OpenFramework_IO_Models.plcproj`, and `Audit/VALIDATION.md` are
  all updated consistently, and run `Test-TwinCatFiles.ps1` on all touched files.
