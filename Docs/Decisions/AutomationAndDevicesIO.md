# Automation, HMI and Devices.IO

## 2026-11-29. State reason, HMI commands and input validity

**Status.** The owner approved the behavior in chat. The changes are implemented in the source code. Checks in TwinCAT 3.1 Build 4026 are pending. [Checks](../../Audit/VALIDATION.md#23-automation-hmi-та-io)

- `OperationalStateReason` describes the current state. `SetOperationalState` can explicitly update its reason for the same state. Failure of the component's own reset hook leaves the component in `STOPPED`, retains the state reason and records `CRITICAL` in `_Error`. A regular stopped-hook exception is routed to the log with the category defined by the policy. The `SET_ERROR_AND_CONTINUE` reaction to critical child errors keeps traversing the remaining children.
- HMI keeps the existing flag and status structures. Separate `RequestedCommand`, `RequestId` and `AckId` symbols were added for the asynchronous client. One producer holds one active request. The client first publishes the command, then its non-zero ID, and waits for `AckId` to match. Acknowledgement means a completed attempt, including a regular exception. Component diagnostics are updated by their own cyclic path. The same published ID is executed once while it equals AckId. After reinitialization the client re-synchronizes the state.
- Physical reads and writes of the specific analog and digital components are performed after a successful `Initialize` when a binding exists. In `WORKING` and `STOPPED` they continue to process samples and commands. Scalar bindings to PLC variables are suitable for simulation. Without a binding, the analog input holds the last value with `SampleValid = FALSE`, and the analog output skips conversion and writing.
- `AnalogInput.SampleValid` shows the result of the last sample. `UseTxPDOState` explicitly enables sample rejection by bit 14 for the confirmed status PDO. When the sample is invalid, the last successful conversion is retained and `StatusWord` shows the current status. Bit 6 continues to control separate channel diagnostics. The check, disabled by default, preserves the behavior of channels with different status semantics. The properties are available on the specific `AnalogInput`; interface signatures remain compatible.
- EL3001 revision `0x00160000`, TxPDO `0x1A00` in the solution configuration has bit 6 `Error`, bit 14 `TxPDO State` and bit 15 `Toggle`. The sample wires `Value`, so enabling it on the physical channel requires a confirmed XAE link `Status`. The safe output value, when it is written and the reaction to loss of connection need a separate decision based on the test-bench parameters. [Solution mapping](../../Sources/TwinCAT.OpenFramework.tsproj#L1468)

## 2026-12-01. Interval correction in Samples

The owner approved in chat the HMI range from −30 % to +30 %, which the command and the visualization controller already support. The controller property and the HMI status use the same SINT-based SPEED_CORRECTION_PERCENT. For the physical analog controller a separate range from −20 % to +20 % was agreed. The considered option of narrowing the HMI to ±20 % was rejected. Verification in XAE is pending.

## 2026-12-01. Intersection phase name in HMI status

The owner approved extending LightsStateName to full INTERSECTION_LIGHTS_STATE names. The owner chose STRING(32) with a margin of 9 characters for future names. Short labels would require a separate enum-to-text mapping. ADS clients with a fixed binary structure layout need to update the offset description.
