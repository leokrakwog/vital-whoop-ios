# WHOOP 5.0 firmware 50.44.1.0 — physical capture analysis

## Device and capture

- VITAL: 0.16.8 (build 31), exported 2026-12-30.
- Device model: 5.0.
- Hardware revision: WG50_r45.
- Device Information firmware revision: 50.44.1.0.
- Capture archive: vital-whoop-protocol-capture, schema 1.

The raw capture contains personal physiological data and is intentionally not committed to this repository. The repository records only structural observations and synthetic, non-personal unit-test fixtures.

## Additional R18 sensor fields (build 39)

A byte-by-byte review of the user's exported 124-byte records and an independent WHOOP 5 reference decoder supports the following offsets: dynamic acceleration float32 LE @41; gravity X/Y/Z float32 LE @45/49/53; step counter u16 @57; cadence raw u16 @59; hardware step counter u16 @61; activity class @63; auxiliary signed temperatures @69/71 (tenths °C); skin-temperature u16 @73 (hundredths °C); band-state byte @81; byte @82 remains an experimental/status field. The independent analysis treats byte 82 as SpO2-related only during scheduled windows but explicitly notes that there is no same-night WHOOP app reference, so VITAL preserves it raw and does not report SpO2.

For the user's export, 1,639 complete R18 records were available from 2026-12-30 09:35:29 to 10:34:28 UTC. The stored offsets yielded: skin raw 3,257–3,434 (32.57–34.34 °C after the reference /100 conversion); auxiliary raw 275–318 and 302–329 (27.5–31.8 °C and 30.2–32.9 °C after /10); gravity magnitude median about 0.9995 g; band-state high bits were WAKE for all 1,639 records; byte 82 was 0 for all 1,639. The step counter at offset 57 was constant 2,356 and the hardware counter at offset 61 ranged 3,501–3,531. This archive is a roughly one-hour morning sample, not the preceding overnight period.

Build 39 bumps the decoder version to 5 and refreshes the typed R18 payload from the original raw frames on the exact 50.44.1.0 / WG50_r45 profile. The UI shows medians and raw counters only; skin temperature is peripheral skin temperature, not core body temperature or a fever diagnosis. Byte 82 remains raw-only and does not generate an SpO2 estimate. These signals do not create sleep sessions or feed Readiness.

## R18 band-state byte and Sleep-screen coverage (build 38)

The 124-byte R18 record contains an additional byte at frame offset 81. VITAL now preserves the complete byte and exposes the current reverse-engineered fields as raw values: bits 4–5 = coarse band state (0 wake / 1 still / 2 asleep / 3 up), bits 0–1 = on-wrist/validity code, bits 2–3 = wake-quality code, bits 6–7 reserved/unknown. These are diagnostic fields, not REM/light/deep stages.

The Sleep screen displays counts and the first/last timestamp for decoded R18 band-state samples. No sleep session, sleep duration, stage breakdown or Readiness input is synthesized from this byte. Unknown field semantics remain raw, and the on-wrist code is shown only as non-zero coverage rather than asserting a specific worn/unworn meaning.

Build 38 raises the decoder version to 4. On connection to the exact 50.44.1.0 / WG50_r45 profile, existing 124-byte R18 rows with an older decoder version are re-read from their original CRC-validated raw frames, so the band-state byte and corrected RR millisecond representation become available without asking the strap to resend already stored data.

## Standard 0x2A37 RR transport parity (VITAL 0.16.12, build 35)

The separate VITAL data archive exported at 2026-12-30 10:35:13 UTC contains standard Heart Rate Measurement notifications (0x2A37) and parsed R18 history from the same physical device. A byte-level comparison was performed before applying any unit conversion:

- 464 standard 0x2A37 notification frames contained 636 raw RR words.
- 983 R18 records contained 1,334 raw RR words.
- 166 live RR packet sequences had an exact sequence match in the R18 record at the same whole-second timestamp or the immediately following second.
- 162 of those sequences matched at the same second; four matched at the next second. Across the 228 RR words in those matched sequences, 222 matched at the same timestamp and six in the next-second matches.

This establishes that the two transports expose the same raw RR words on this device. It does NOT, by itself, determine their unit. WHOOP 5 protocol research independently identifies type-40 and R18 interval words as milliseconds on observed WHOOP 5 firmware; build 37 therefore keeps the exact 50.44.1.0 / WG50_r45 profile in milliseconds, consistent with the previously observed 50.41.1.0 profile. The type-40 parser is corrected to preserve those raw millisecond words too. This is separate from the generic Bluetooth SIG parser, which still converts SIG-format RR ticks using 1000/1024.

The unit conclusion for 50.44.1.0 is a firmware-profile compatibility decision supported by the same-device transport parity and the wider WHOOP 5 observations; we have not independently calibrated the interval clock against an external timing reference on this exact firmware. Unknown WHOOP 5 profiles remain unclassified and do not feed RR into analytics.

No personal raw notifications, RR values or frame payloads are stored in the repository; only aggregate comparison counts and synthetic regression tests are retained.

## Observed envelope

The later, larger export from VITAL 0.16.11 (build 34) reports 1,492 notifications examined, 1,490 valid frames decoded, zero invalid frames and zero truncated frames. It includes 1,266 complete frames: 1,148 type-47 records and 118 type-49 control frames. All included frames were reconstructed from FD4B0005 in this export; this is an observation about this capture, not a claim that the other subscribed channels are unused.

The type-47 population separates into two layouts:

- 1,130 R18 records: exactly 124 bytes, layout byte 18, marker 0x80.
- 18 R26 records: exactly 88 bytes, layout byte 26, marker 0x80.

For the 1,130 R18 records, record indices and whole-second timestamps are unique. Their timestamps range from 2026-12-30 09:35:29 UTC through 10:16:57 UTC. Most adjacent records are one second apart; three observed gaps are 40, 565 and 757 seconds. The candidate HR byte at offset 22 ranges from 75 to 98. The candidate RR count byte at offset 23 is 0 for 454 records, 1 for 419, 2 for 254 and 3 for 3 records. These are structural observations only: the same-device comparison confirms raw RR transport parity; WHOOP 5 RR words are interpreted as milliseconds, while the quality-flag semantics remain unvalidated.

The 118 type-49 frames represent 59 distinct raw events, each present twice in the export: 26 START (command 1), 26 END (command 2), and 7 COMPLETE (command 3) events. The app reached HISTORY_COMPLETE. Repetition is recorded as an export observation; the cause is not inferred.

The device advertised/subscribed to all four notification characteristics (FD4B0003, FD4B0004, FD4B0005 and FD4B0007). The presence of complete frames on FD4B0005 does not imply the other subscribed channels are inactive.

## Decoder policy introduced in 0.16.9

The live type-47 parser now selects a target-specific policy only when both Device Information values match:

- Firmware: 50.44.1.0
- Hardware: WG50_r45

That policy decodes only layout 18 when the marker is 0x80 and the parser's existing exact-length check confirms 124 bytes. Any other layout, marker, firmware or hardware profile remains opaque. The original verified frame is retained.

R18's HR and RR fields are exposed only as structural/diagnostic record data. The R18 RR words are retained as millisecond values, but historical RR remains diagnostic-only: quality acceptance and historical-to-nightly aggregation rules have not been independently validated, so these rows are not inserted into physiological sample tables and do not feed PRV, HRV, Readiness or training load. The capture is insufficient to validate R20, R21, R26 or other packet-47 layouts.

## Tests

Synthetic CRC-valid fixtures exercise the firmware-gated R18 policy, marker requirement and opaque fallback for unvalidated layouts. Raw biometric capture payloads are deliberately excluded from test resources and repository history.


## Persisted-record refresh in 0.16.10

Build 33 introduced an identity-gated refresh of records already present in the local SQLite database. Build 37 extends that refresh to re-read every eligible stored 124-byte R18 raw frame whose decoder version is older than 3. When the connected WHOOP reports exactly firmware 50.44.1.0 and hardware WG50_r45, VITAL updates only the decoded header/payload and decoder version. It preserves the same database record ID, original raw frame, device ID, GATT service/channel and phone receive timestamp.

This means records downloaded by build 31 while the live parser was raw-only can be interpreted locally after updating the app; the strap does not need to replay already-acknowledged chunks. No new physiological samples are generated, and historical RR values remain diagnostic-only. Other layouts and firmware profiles are untouched.
