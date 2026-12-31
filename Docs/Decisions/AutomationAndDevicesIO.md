# Automation, HMI and Devices.IO

## 2026-12-30. Reset interlock exception and terminal OOM clarification

**Status.** The owner approved this clarification in chat (2026-12-30), aligning Reset interlocks with the
[task-boundary OOM decision](Exceptions.md#oom-task-boundary-checks-2026-12-30) while preserving the
2026-12-22 history below.

- When `IResetInterlock.CheckResetPermission` raises any exception — including terminal OOM —
  `AutomationComponent.CheckResetInterlocks` catches it, attempts to log it at `ERROR` via
  `LogManager.TryLogException`, and denies reset. An initial denial skips all reset hooks. A denial on recheck
  blocks entry into `WORKING` without undoing completed hooks or child resets. In either case the component
  attempting reset stays `STOPPED`, preserves `OperationalStateReason` and its previous `Error`, and records
  `"Reset interlock evaluation failed"` in `ResetBlockReason` with an optional descendant path suffix on branches.
- The fatal allocation latch remains set and exits at the outer task boundary (`AutomationRunner.Execute` or
  standalone `DynamicMemoryManager.RaiseIfAllocationFailed`).

## 2026-12-30. Naming contract alignment (`Automation`, `Devices.IO`, `Samples`)

With owner approval (2026-12-30), breaking API and parameter renames were applied across `TOF_Automation` and
`TOF_Devices_IO` (preserving existing GUIDs and runtime behavior):

- **`Automation` (`TOF_Automation`)**: `AutomationComponent.OnHandleException` -> `HandleException`;
  `BranchAutomationComponent.Validate` (and overrides) -> `ValidateConfiguration`;
  `ISimulatable.SimulationMode` -> `SimulationEnabled`; `IConfigurableSimulatable.SetSimulationMode(value)` -> `(enabled)`;
  `IChildConfigurableSimulatable.SetSimulationModeOverride(value)` -> `(overrideMode)`;
  `HmiAutomationComponentElement.AckId` -> `AcknowledgedRequestId`.
- **`Devices.IO` (`TOF_Devices_IO`)**: `IAnalogOutput.BindTo*IO(rawVariable)` -> `(rawValue)`;
  `IAnalogInput.BindTo*IO(rawValues)` -> `(rawChannel)`; `ANALOG_INPUT_STATUS` `Error` -> `HasError`,
  `ValueBiggerOrEqualLimit1/2` -> `ValueGreaterOrEqualLimit1/2`, and
  `ValueSmallerOrEqualLimit1/2` -> `ValueLessOrEqualLimit1/2`.
- **`Samples` I/O bindings retained**: `TerminalModels.DI_1`, `DO_2`, and `AI_3` are intentionally retained without
  renaming because 44 XAE links in `TwinCAT.OpenFramework.tsproj` bind directly to those symbol names.

Compatibility (breaking change): external callers and subclasses must update references and rebuild.

## 2026-11-29. State reason, HMI commands and input validity

**Status.** The owner approved the behavior in chat; implemented in source code.

- `OperationalStateReason` describes the current state. `SetOperationalState` can explicitly update its reason for the same state. Failure of the component's own reset hook leaves the component in `STOPPED`, retains the state reason and records `CRITICAL` in `_Error`. A regular stopped-hook exception is routed to the log with the category defined by the policy. The `SET_ERROR_AND_CONTINUE` reaction to critical child errors keeps traversing the remaining children.
- HMI keeps the existing flag and status structures. Separate `RequestedCommand`, `RequestId` and `AckId` symbols were added for the asynchronous client. One producer holds one active request. The client first publishes the command, then its non-zero ID, and waits for `AckId` to match. Acknowledgement means a completed attempt, including a regular exception. Component diagnostics are updated by their own cyclic path. The same published ID is executed once while it equals AckId. After reinitialization the client re-synchronizes the state.
- Physical reads and writes of the specific analog and digital components are performed after a successful `Initialize` when a binding exists. In `WORKING` and `STOPPED` they continue to process samples and commands. Scalar bindings to PLC variables are suitable for simulation. Without a binding, the analog input holds the last value with `SampleValid = FALSE`, and the analog output skips conversion and writing.
- `AnalogInput.SampleValid` shows the result of the last sample. `UseTxPDOState` explicitly enables sample rejection by bit 14 for the confirmed status PDO. When the sample is invalid, the last successful conversion is retained and `StatusWord` shows the current status. Bit 6 continues to control separate channel diagnostics. The check, disabled by default, preserves the behavior of channels with different status semantics. The properties are available on the specific `AnalogInput`; interface signatures remain compatible.
- EL3001 revision `0x00160000`, TxPDO `0x1A00` in the solution configuration has bit 6 `Error`, bit 14 `TxPDO State` and bit 15 `Toggle`. The sample wires `Value`, so enabling it on the physical channel requires a confirmed XAE link `Status`. The safe output value, when it is written and the reaction to loss of connection need a separate decision based on the test-bench parameters. [Solution mapping](../../Sources/TwinCAT.OpenFramework.tsproj#L1468)

## 2026-12-01. Interval correction in Samples

The owner approved in chat the HMI range from −30 % to +30 %, which the command and the visualization controller already support. The controller property and the HMI status use the same SINT-based SPEED_CORRECTION_PERCENT. For the physical analog controller a separate range from −20 % to +20 % was agreed. The considered option of narrowing the HMI to ±20 % was rejected.

## 2026-12-01. Intersection phase name in HMI status

The owner approved extending LightsStateName to full INTERSECTION_LIGHTS_STATE names. The owner chose STRING(32) with a margin of 9 characters for future names. Short labels would require a separate enum-to-text mapping. ADS clients with a fixed binary structure layout need to update the offset description.

## 2026-12-22. Reset interlock contract

**Status.** The owner approved the behavior in chat; implemented in source code.

- `IResetInterlock` is an optional component role; `Reset` evaluates it on the enabled `STOPPED` component and its
  enabled `STOPPED` descendants before clearing `Error` or invoking reset hooks. Parent and ancestor guards are
  not evaluated by a direct descendant `Reset`: alarms and guards belong on the nodes whose conditions they
  represent, and walking ancestors was rejected to avoid unintended blocking and duplicate evaluation.
  Evaluations are synchronous and side-effect-free. Guard exceptions cause denial as clarified above.
- An initial denial skips reset hooks. Any denial preserves `Error` and `OperationalStateReason` and records
  the reason in `ResetBlockReason`. An enabled `STOPPED` Reset attempt clears it before evaluation. A failed hook leaves
  it empty. A blank guard reason is replaced with `"Reset interlock denied"`. The reason comes before an optional
  bracketed path suffix so path growth cannot truncate the guard reason; the path is built only on denial.
  `Leaf.Reset` rechecks after `OnReset`; `Branch.Reset` rechecks after `OnBeforeChildrenReset`, lets each enabled
  `STOPPED` child reset itself, rechecks after `OnAfterChildrenReset`, and inspects the child's state and
  `ResetBlockReason` instead of prechecking it twice; later denials do not roll back completed effects. The
  previous `Error` is cleared only when all checks and hooks succeed before entering `WORKING`; a reset hook
  failure replaces it with a copied `CRITICAL` error.
- `HMI_AUTOMATION_COMPONENT_STATUSES` publishes `ResetBlockReason` after `OperationalStateReason`; ADS clients with
  a fixed binary layout must update their offset description.
- Alternatives considered: replacing `OperationalStateReason` with the denial reason (rejected to keep the stop
  reason readable), keeping the path prefix before the reason (rejected because deep paths truncated the cause),
  and leaving guard exceptions silently folded into the fixed text (rejected for diagnostics).

## 2026-12-23. `ResetBlockReason` capacity for the reason and path

**Status.** The owner approved the focused reset-only variant in chat; implemented in source code.

- Only `ResetBlockReason` uses `TOF_Core.ERROR_MESSAGE` capacity (500 wide characters by default via
  `Parameters.ERROR_MESSAGE_WIDE_CHAR_SIZE`); `OperationalStateReason`, `Stop`, `SetOperationalState` and
  `IResetInterlock.CheckResetPermission` keep `WSTRING(255)`.
- A denial stores the full guard reason first. When the relative path is non-empty and capacity remains after
  the reason, a bracketed path suffix is appended with a wide-string fitting helper; excess path text is
  truncated with U+2026 while the guard reason prefix is never truncated.
- `HMI_AUTOMATION_COMPONENT_STATUSES.ResetBlockReason` uses the same `ERROR_MESSAGE` capacity while
  `OperationalStateReason` keeps its narrower field. Fixed-layout ADS clients must update the last field width
  and structure size; offsets of preceding fields are unchanged.
- Alternatives considered: migrating both reasons and the full Stop/SetOperationalState/guard pipeline to
  `ERROR_MESSAGE` (rejected as a broader breaking API and memory change without a current need for longer
  operational reasons), and keeping `WSTRING(255)` (rejected because long guard reasons lost the path suffix).

## 2026-12-24. Orthogonal `Enabled` and `OperationalState` hierarchy invariants

**Status.** The owner approved the behavior in chat; implemented in source code.

- `OperationalState` and `Enabled` follow two explicit axes:
  - **Stop-latch axis (`OperationalState`):** transitions into `STOPPED` (`Stop`, runtime fault reactions, parent
    cascade, and the `advanceStoppedChildren` safety guard for `WORKING` children) always ignore `Enabled`.
    Direct child `Reset` is rejected when `Parent.OperationalState <> OPERATIONAL_STATE.WORKING` (blocking
    `INITIALIZING`, `STOPPED`, and `INVALID`) without clearing `Error`, changing `OperationalStateReason`, or
    invoking reset hooks, recording `"Parent component (<Name>) is <State>"` in `ResetBlockReason`; post-hook
    rechecks enforce the same condition. Parent `IResetInterlock` guards remain excluded from direct child
    `Reset` per the 2026-12-22 decision.
  - **Parent-orchestrated `Reset`.** A branch remains `STOPPED` until its children and reset hooks succeed.
    `BranchAutomationComponent.Reset` invokes a library-only child reset operation that bypasses only the
    parent-state check. The [2026-12-28 decision](#2026-12-28-internal-child-reset-contract) records where
    this operation is declared.
  - **Execution/bypass axis (`Enabled`):** `InputLeafAutomationComponent.ProcessInput`,
    `OutputLeafAutomationComponent.ProcessOutput`, `InputOutputLeafAutomationComponent.ProcessInput`/`ProcessOutput`,
    and `CompositeAutomationComponent.ProcessInput`/`ProcessOutput` enforce `Enabled` themselves (and
    `Composite` rechecks `Enabled` during traversal before each child and `OnAfterChildren*`). Controller
    cycle-service hooks, events, `RequestActionAdmission`, and startup `Initialize` remain independent of
    `Enabled`. Upward `Enable(includeChildren := FALSE)` propagation is retained to maintain the tree invariant
    `child.Enabled => parent.Enabled`.
- Alternatives considered: rejecting direct child `Reset` only when `Parent.OperationalState = STOPPED`
  (rejected because `INITIALIZING` and `INVALID` parents must not host directly reset `WORKING` children),
  keeping the cyclic `advanceStoppedChildren` guard as the sole enforcement (rejected because it allowed a
  spurious `STOPPED -> WORKING -> STOPPED` cycle), and adding a parameter to public `IAutomationComponent.Reset`
  (rejected to preserve the public contract).

## 2026-12-28. Internal child reset contract

**Status.** The owner approved the interface consolidation in chat.

- `IChildAutomationComponent` declares `CheckResetInterlocks` and `ResetFromParent` as internal methods.
  Both operations are required for every child, so branch reset calls them directly on enabled `STOPPED`
  children. The previous design discovered two separate hidden interfaces for these operations.
- `IResetInterlock` remains an optional role. Each implemented guard can deny the reset during
  `CheckResetInterlocks`. The leaf and branch base FBs supply the required child methods to their
  descendants. A direct implementation of `IChildAutomationComponent` or a derived interface must supply
  both operations. Application code requests recovery through `Reset`, which enforces the parent-state
  rule for direct child calls.
