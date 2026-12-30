# WHOOP 5.0 firmware 50.44.1.0 — physical capture analysis

## Device and capture

- VITAL: 0.16.8 (build 31), exported 2026-12-30.
- Device model: 5.0.
- Hardware revision: WG50_r45.
- Device Information firmware revision: 50.44.1.0.
- Capture archive: vital-whoop-protocol-capture, schema 1.

The raw capture contains personal physiological data and is intentionally not committed to this repository. The repository records only structural observations and synthetic, non-personal unit-test fixtures.

## Observed envelope

The export summary reports 77 notifications examined, 75 valid frames decoded, zero invalid frames and zero truncated frames. Twenty-eight complete frames were included: 18 type-47 records and 10 type-49 control frames.

All 18 type-47 frames share this structural signature:

- Exactly 124 bytes.
- Packet type 47.
- Layout byte 18 (R18).
- Marker byte 0x80.
- Consecutive record indices across the captured batch.
- Consecutive whole-second record timestamps.
- Delivered on characteristic FD4B0005 during this capture.

The device advertised/subscribed to all four notification characteristics (FD4B0003, FD4B0004, FD4B0005 and FD4B0007). The fact that complete historical frames in this export were reconstructed from FD4B0005 does not imply the other notification channels were inactive.

The type-49 messages include START, END and COMPLETE events. The Device screen reported HISTORY_COMPLETE and two acknowledged historical chunks.

## Decoder policy introduced in 0.16.9

The live type-47 parser now selects a target-specific policy only when both Device Information values match:

- Firmware: 50.44.1.0
- Hardware: WG50_r45

That policy decodes only layout 18 when the marker is 0x80 and the parser's existing exact-length check confirms 124 bytes. Any other layout, marker, firmware or hardware profile remains opaque. The original verified frame is retained.

R18's HR and RR fields are exposed only as structural/diagnostic record data. The RR unit conversion inherited from the reference parser has not been independently validated for this firmware, so historical RR values are not inserted into physiological sample tables and do not feed PRV, HRV, Readiness or training load. The capture is insufficient to validate R20, R21, R26 or other packet-47 layouts.

## Tests

Synthetic CRC-valid fixtures exercise the firmware-gated R18 policy, marker requirement and opaque fallback for unvalidated layouts. Raw biometric capture payloads are deliberately excluded from test resources and repository history.


## Persisted-record refresh in 0.16.10

Build 33 adds a one-time, identity-gated refresh of records already present in the local SQLite database. When the connected WHOOP reports exactly firmware 50.44.1.0 and hardware WG50_r45, VITAL revalidates eligible stored 124-byte R18 raw frames and updates only the decoded header/payload and decoder version. It preserves the same database record ID, original raw frame, device ID, GATT service/channel and phone receive timestamp.

This means records downloaded by build 31 while the live parser was raw-only can be interpreted locally after updating the app; the strap does not need to replay already-acknowledged chunks. No new physiological samples are generated, and historical RR values remain diagnostic-only. Other layouts and firmware profiles are untouched.
