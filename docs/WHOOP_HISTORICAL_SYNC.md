# WHOOP 5 historical synchronization in VITAL

VITAL 0.16.0 (build 23) implements the normal WHOOP 5/MG historical-read path using protocol facts independently implemented in Swift. No source code is copied from the projects referenced below.

## GATT session

1. Discover the custom WHOOP service and its command characteristic, and subscribe to all four supported notification channels.
2. Write the known 16-byte CLIENT_HELLO on the command characteristic using CoreBluetooth `.withResponse`.
3. Wait for a command response whose command is 145, origin sequence is 1 and result is success. Only then enable history synchronization.
4. Send command 22 (`SEND_HISTORICAL_DATA`) with payload `[0x00]`.
5. Reassemble notifications independently per characteristic; validate the frame header and CRCs; route type-49 START/END/COMPLETE metadata and type-47 history records.

## Chunk durability and ACK

- The offline/reference decoder recognizes R16/R17 ECG, R18 biometric, R20 optical, R21 inertial, R22 queued-channel and R26 optical layouts. It preserves raw waveform samples, flags and channel metadata but does not apply clinical interpretation.
- Live type-47 ingestion enforces `opaqueOnly` even when a frame length exactly matches one of these reference layouts; this is a deliberate firmware-compatibility gate.
- Type-49 HISTORY_END is accepted only when its metadata payload is at least 18 bytes. Its eight-byte opaque token is taken verbatim from absolute frame bytes `21..<29` only if all eight bytes occur before the declared CRC32 trailer.
- Before acknowledging a chunk, VITAL commits the type-47 records, the complete raw HISTORY_END frame and the original eight-byte token to SQLite in one transaction.
- Only after that commit succeeds does VITAL write command 23 with payload `[0x01] + endToken`, using `.withResponse`.
- If the token is incomplete, START was not seen, persistence fails or the command write fails, VITAL does not invent an ACK or advance the stored cursor. The strap may replay the chunk on a later pass.
- A watchdog ends a stalled session without acknowledging unfinished chunks. The user can request another history pass after a completed or timed-out session.

VITAL intentionally does not send trim, force-trim, force-read-pointer, erase, or undocumented high-frequency-sync maintenance commands. The app preserves raw type-47 frames and does not promote unvalidated optical or inertial values into analytics.

## Protocol research references

- [NOOP — WHOOP 5.0 reverse-engineering notes](https://github.com/ryanbr/noop/blob/main/docs/BLE_REVERSE_ENGINEERING.md): GATT profile, Puffin frame envelope, CLIENT_HELLO, history command/ACK and chunk-safety behavior. VITAL uses factual protocol information only and does not copy NOOP source code (PolyForm Noncommercial 1.0.0).
- [NOOP — transport protocol](https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_TRANSPORT.md): command/response framing and historical transfer details.
- [wearable5.0](https://github.com/LeonardSEO/wearable5.0): independent cross-implementation and real-frame test coverage for WHOOP 5/MG.
- [OpenStrap Edge issue 673](https://github.com/OpenStrap/edge/issues/673): user report dated 16 December 2026 that historical synchronization returned on WHOOP 5.0 WG50_r52 after installing firmware 50.41.1.0.

These references make the software implementation a reasonable target for firmware 50.41.1.0, but they do not replace a real connection test on the user's particular strap. The app, protocol state machine and synthetic tests are implemented before the device arrives; hardware validation is a distinct release check, not a prerequisite for implementing the application.
