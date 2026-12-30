# WHOOP 5.0 firmware 50.44.1.0 — physical capture analysis

## Device and capture

- VITAL: 0.16.8 (build 31), exported 2026-12-30.
- Device model: 5.0.
- Hardware revision: WG50_r45.
- Device Information firmware revision: 50.44.1.0.
- Capture archive: vital-whoop-protocol-capture, schema 1.

The raw capture contains personal physiological data and is intentionally not committed to this repository. The repository records only structural observations and synthetic, non-personal unit-test fixtures.

## Standard 0x2A37 RR unit cross-validation (VITAL 0.16.12, build 35)

The separate VITAL data archive exported at 2026-12-30 10:35:13 UTC contains both the standard Heart Rate Measurement notifications (0x2A37) and the parsed R18 history from the same physical device. A byte-level comparison was performed before applying any unit conversion:

- 464 standard 0x2A37 notification frames contained 636 raw RR words.
- 983 R18 records contained 1,334 raw RR words.
- 166 live RR packet sequences had an exact sequence match in the R18 record at the same whole-second timestamp or the immediately following second.
- 162 of those sequences matched at the same second; four matched at the next second. Across the 228 RR words in those matched sequences, 222 matched at the same timestamp and the remaining six were in the next-second matches.

The compared values are the original little-endian 16-bit integers, not milliseconds calculated by either parser. This same-device comparison supports the interpretation that, on this exact firmware/hardware profile, standard 0x2A37 RR words use the Bluetooth SIG 1/1024-second tick unit. The one-second timing offset in four matching sequences is retained as an observed alignment tolerance, not explained as a protocol guarantee.

Build 36 therefore selects the SIG conversion only for firmware 50.44.1.0 with hardware WG50_r45. The previously observed 50.41.1.0 millisecond profile remains separate. Unknown WHOOP 5 firmware/hardware combinations do not feed RR into analytics until their unit is validated. R18 history remains diagnostic-only because the quality-flag semantics and historical-to-nightly aggregation rules are still unverified.

No personal raw notifications, RR values or frame payloads are stored in the repository; only aggregate comparison counts and synthetic regression tests are retained.

## Observed envelope

The later, larger export from VITAL 0.16.11 (build 34) reports 1,492 notifications examined, 1,490 valid frames decoded, zero invalid frames and zero truncated frames. It includes 1,266 complete frames: 1,148 type-47 records and 118 type-49 control frames. All included frames were reconstructed from FD4B0005 in this export; this is an observation about this capture, not a claim that the other subscribed channels are unused.

The type-47 population separates into two layouts:

- 1,130 R18 records: exactly 124 bytes, layout byte 18, marker 0x80.
- 18 R26 records: exactly 88 bytes, layout byte 26, marker 0x80.

For the 1,130 R18 records, record indices and whole-second timestamps are unique. Their timestamps range from 2026-12-30 09:35:29 UTC through 10:16:57 UTC. Most adjacent records are one second apart; three observed gaps are 40, 565 and 757 seconds. The candidate HR byte at offset 22 ranges from 75 to 98. The candidate RR count byte at offset 23 is 0 for 454 records, 1 for 419, 2 for 254 and 3 for 3 records. These are structural observations only: an independent same-device comparison with the standard 0x2A37 stream supports the 1/1024-second RR unit for this exact profile (see the cross-validation section above), while the quality-flag semantics remain unvalidated.

The 118 type-49 frames represent 59 distinct raw events, each present twice in the export: 26 START (command 1), 26 END (command 2), and 7 COMPLETE (command 3) events. The app reached HISTORY_COMPLETE. Repetition is recorded as an export observation; the cause is not inferred.

The device advertised/subscribed to all four notification characteristics (FD4B0003, FD4B0004, FD4B0005 and FD4B0007). The presence of complete frames on FD4B0005 does not imply the other subscribed channels are inactive.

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
