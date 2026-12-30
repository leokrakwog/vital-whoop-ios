# Changelog

## 0.16.21 (build 44)

- Adds a non-scoring RR continuity diagnostic for the most recently active device: total/accepted/rejected intervals, latest five-minute counts and longest accepted run.
- Breaks continuity at rejected or implausible intervals and gaps above five seconds; does not bridge or correct RR observations.
- Shows the longest observed continuous run beside five-minute PRV so missing coverage is explained instead of silently appearing as an unavailable metric.
- Adds regression tests for gaps, rejected values, implausible values, recent-window coverage and multi-device isolation.

## 0.16.20 (build 43)

- Extends R26 raw diagnostics with min/median/max across all reconstructed codes, signed-delta direction counts and Int16 saturation counts.
- Requires exactly 25 reconstructed codes per R26 record before including it in aggregate diagnostics.
- Labels intra-window timing as unvalidated; no sample-rate, wavelength, calibration, signal-quality, SpO2 or physiological interpretation is introduced.
- Adds regression coverage for positive, negative, zero and saturated signed deltas and for reconstructed-code ranges.

## 0.16.19 (build 42)

- Adds SQLite-reopen and portable-archive round-trip tests for opaque-to-typed R26 re-decoding, proving the 88-byte raw frame, record ID, channel and phone receive timestamp remain unchanged.
- Adds raw-diagnostics regression coverage for two bursts, record-index gaps, 25 reconstructed codes per record, base-code summaries and raw footer counters.
- Audits the updated 2026-12-30 physical archive: 58 CRC-validated R26 frames across burst counters 39 and 44, 1,450 reconstructed raw codes, and 56 consecutive transitions across 57 record adjacencies.
- Confirms R26 decoder version 2 is intentional and independent of R18 decoder version 5; no optical values are calibrated or promoted to physiological samples.
- Updates the storage, roadmap and research documentation to reflect the full archive and current schema compatibility.

## 0.16.18 (build 41)

- Enables target-gated R26 decoding only for WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0, backed by 18 physical 88-byte R26 frames with valid CRCs, marker 0x80, consecutive record indexes and one-second header timestamps.
- Keeps the R26 base code, 24 signed deltas, burst counter, motion bits and footer values raw. No wavelength, calibrated unit, SpO2, sleep stage or physiological metric is inferred.
- Re-decodes previously stored opaque R26 records from their original CRC-validated frames when the exact device identity is confirmed; raw bytes, record IDs, channel and receive timestamps remain unchanged.
- Adds R26 raw-coverage diagnostics to Device and regression tests for target gating, marker/length fallback and signed-delta reconstruction.
- R20, R21 and all unvalidated firmware/layout combinations remain opaque.

## 0.16.17 (build 40)

- Adds a bounded, read-only WHOOP 5 GET_DATA_RANGE (command 34) preflight for the exact validated profile 50.44.1.0 / WG50_r45.
- Parses response write/read pointers and ring capacity, including wraparound, and surfaces pages-behind as a diagnostic only.
- Handles PENDING then SUCCESS. If probe fails, is malformed or times out after 2.5 seconds, VITAL still starts SEND_HISTORICAL_DATA (command 22).
- Ring-buffer backlog never gates or narrows transfer; zero pages-behind does not prove there is no older data stored elsewhere.
- Adds synthetic tests for command framing, pointer parsing, wraparound, PENDING replies and invalid bounds. No clock-setting, trim, erase or force-pointer commands are added.
## 0.16.16 (build 39)

- Extends the WHOOP 5 R18 decoder with observed sensor fields: dynamic acceleration, gravity vector, step/cadence counters, activity-class byte and auxiliary/skin temperature channels.
- Converts skin temperature from raw hundredths of °C with a 5–45 °C plausibility gate; auxiliary temperature channels from tenths of °C with a 0–60 °C gate. Original raw values remain in the stored payload.
- Adds descriptive sensor coverage and median summaries to the Sleep diagnostic screen. These are sensor signals, not core body temperature, diagnosis or validated sleep metrics.
- Keeps byte 82 as a raw experimental/status code only; no SpO₂ value is emitted.
- Bumps R18 decoder version to 5 and re-reads older stored records from original CRC-validated frames on the exact 50.44.1.0 / WG50_r45 profile.
- Adds parser/analyzer tests for field offsets, little-endian floats, plausibility gates and raw-only byte 82 handling.


## 0.16.15 (build 38)

- Preserves the complete WHOOP 5 R18 band-state byte at frame offset 81 and exposes its currently documented subfields as raw diagnostics.
- Adds a Sleep-screen coverage panel for coarse band states (wake/still/asleep/up), the raw on-wrist validity flag coverage and the time span represented by synced R18 records.
- The band state is not REM/light/deep sleep, creates no sleep session and does not feed sleep duration or Readiness.
- Bumps the R18 decoder version to 4 and re-reads older stored R18 frames from immutable raw bytes on the exact 50.44.1.0 / WG50_r45 profile, so corrected RR milliseconds and the new byte are available without another transfer.
- Adds regression tests for parsing and coverage counts; refreshes diagnostics after database restore, durable history chunks and re-decode.

## 0.16.14 (build 37)

- Corrects WHOOP 5 type-40 and R18 RR conversion: interval words are already milliseconds and are no longer scaled by 1000/1024. The decoder version is bumped so already-downloaded R18 rows are re-read from their original raw frames.
- Corrects the standard 0x2A37 profile for the exact 50.44.1.0 / WG50_r45 device to retain WHOOP's observed millisecond unit. The raw live/R18 comparison establishes transport parity, not a Bluetooth tick unit.
- Keeps firmware gating: 50.44.1.0 requires WG50_r45; the previously observed 50.41.1.0 profile remains millisecond-based; unknown profiles withhold RR from analytics.
- Retains the generic Bluetooth SIG 1/1024-second parser for non-WHOOP peripherals and protects both unit paths with regression tests.
- This is a decoder correctness fix only; historical RR remains diagnostic-only and no sleep stages, nightly HRV or readiness are inferred.

## 0.16.12 (build 35)

- Records the larger physical WHOOP 5.0 / firmware 50.44.1.0 capture: 1,130 structurally matching R18 records, 18 R26 records and 59 distinct type-49 control events (each exported twice).
- Adds regression tests proving the exact firmware policy decodes the observed R18 envelope while retaining the observed R26 layout and wrong-marker R18 frames as opaque.
- Keeps candidate R18 HR/RR/quality fields diagnostic-only; no unvalidated RR semantics are connected to physiological analytics.

## 0.16.11 (build 34)

- Keep the last successful SQLite commit status visible while incoming BLE events are coalesced for the next write, preventing the Device screen from flickering between queued and updated during normal live acquisition.
- Save failures remain explicit and continue to report that data is retained in the pending queue.

## 0.16.10 (build 33)

- Re-decodes previously persisted opaque R18 frames after the exact WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0 identity is confirmed; no second strap transfer is required for records already stored locally.
- Updates only parsed metadata/payload fields in SQLite, retaining the original frame bytes, record ID, device, channel and phone receive timestamp.
- Keeps historical RR fields diagnostic-only and out of physiological samples, PRV, HRV, Readiness and training load.
- Adds a persistence regression test covering opaque-to-R18 re-decoding across database reopen.
- Waits for readable firmware and hardware identity before CLIENT_HELLO; other profiles remain opaque.

## 0.16.9 (build 32)

- Validates the WHOOP 5.0 50.44.1.0 / WG50_r45 profile against a physical protocol capture containing 18 CRC-valid 124-byte R18 records with the expected marker and sequential record headers.
- Enables R18 structural decoding only for that exact firmware/hardware pair; all other packet-47 layouts and firmware profiles remain raw.
- Delays CLIENT_HELLO until readable firmware and hardware identity values are available, preventing the first history chunk from racing Device Information reads.
- Keeps historical RR words diagnostic-only: they are not converted into physiological samples and do not feed PRV, HRV or Readiness.
- Adds target-policy tests for R18 decoding, marker enforcement and opaque fallback for unvalidated layouts.
- Shows the full short characteristic identifier (FD4B0003/0004/0005/0007) in Device diagnostics instead of the identical UUID suffix.

## 0.16.8 (build 31)

- Adds per-channel WHOOP notification counters and last-receive timestamps to Device diagnostics, reset for each BLE session.
- Corrects Device help text to describe the implemented CLIENT_HELLO, historical request, type-49 chunk handling and post-commit ACK flow.
- Keeps unvalidated type-47 physiological layouts opaque on the live path; no decoding or analytics assumptions are promoted by this diagnostic update.


## 0.16.7 (build 30)

- Adds Poincaré SD1 and SD2 axes and the SD1/SD2 ratio to the five-minute RR-derived PRV analysis.
- Calculates both axes from the exact same accepted successive RR pairs as the other time-domain metrics; rejected intervals and gaps above five seconds still break adjacency.
- Uses Welford's online sample-variance algorithm so constant Poincaré axes remain exactly zero rather than acquiring a spurious floating-point variance.
- Shows SD2 and SD1/SD2 in Trends; SD1 remains available in the result model but is not duplicated as a separate card because of its close mathematical relationship to RMSSD.
- Leaves all Poincaré outputs outside Recovery/Readiness and does not add ectopic-beat correction or ECG-HRV claims.
- Adds an independent reference-formula test for both rotated axes, the ratio and zero-variance handling.


## 0.16.5 (build 28)

- Upgrades portable backup archives to schema version 3 and includes the validated personal maximum-heart-rate setting.
- Continues to import schema-version 1 and 2 archives without settings; missing preference data leaves local settings unchanged.
- Restores an archived maximum HR only when the device has no valid local value, and validates imported values to 100–240 bpm.
- Deliberately excludes Bluetooth peripheral identifiers and pairing preferences from portable backups.
- Adds compatibility, validation, round-trip and non-overwrite policy tests.


## 0.16.4 (build 27)

- Assigns monotonically increasing RR sample sequence indices per device across packet boundaries, so packets sharing a whole-second timestamp retain their receive order.
- Restores per-device sequence high-water marks from SQLite samples on launch and archive import; rejected intervals still occupy a sequence position and break adjacency.
- Adds deterministic tests for same-timestamp multi-packet ordering, per-device isolation, persisted-index restoration and rejected-interval positioning.
- Does not infer per-beat timestamps from the unresolved packet subsecond field, synthesize missing intervals or perform ectopic correction.

## 0.16.3 (build 26)

- Adds per-metric rolling 28-day personal-baseline coverage in Trends.
- Counts completed real-data days once per metric, excluding demo data, incomplete current day, invalid values and duplicate days.
- Requires seven valid days before a baseline is considered available; reports initial, medium and high coverage tiers at 7, 14 and 21 days.
- Explicitly describes confidence as sample coverage, not clinical certainty or sensor accuracy.
- Adds deterministic tests for thresholds, metric independence, duplicate-day handling and exclusion rules.


## 0.16.2 (build 25)

- Adds a conservative, non-correcting local-median RR anomaly screen with gap/rejection segmentation and transparent assessment counts.
- Exposes possible statistical outlier candidates in Trends without modifying RR samples or feeding PRV, Readiness or cardiovascular load.
- Adds synthetic tests for stable series, isolated deviations, rejected intervals, long gaps, device isolation and invalid parameters.
- Keeps ectopic-beat identification/correction explicitly unimplemented pending independent validation and real WHOOP captures.


## 0.16.1 (build 24)

- Expands the offline type-47 reference decoder to historical layouts R16/R17 ECG and R22 queued-channel records, preserving raw sample/flag/metadata values without clinical interpretation.
- Enforces `.opaqueOnly` before decoding even when a type-47 frame happens to match a known layout length; live WHOOP ingestion therefore continues to preserve full raw frames.
- Adds exact-length CRC-valid fixture tests for R16, R17, R22 and for the opaque live-decoding policy.

## 0.16.0 (build 23)

- Adds the WHOOP 5/MG command codec for the published CLIENT_HELLO frame, SEND_HISTORICAL_DATA (22), HISTORICAL_DATA_RESULT (23), response parsing and CRC-framed command construction.
- Starts CLIENT_HELLO after all supported notification channels are subscribed; starts the history request only after the matching command response is accepted.
- Reassembles and classifies type-49 START/END/COMPLETE metadata, while keeping type-47 layouts opaque pending firmware-matched fixtures.
- Extracts HISTORY_END's original eight-byte token from frame offsets 21..<29 only when the bytes are fully inside the validated payload, before the CRC32 trailer.
- Serializes historical records and metadata in receive order. END chunks, their complete raw boundary frame and the opaque token are committed atomically to SQLite before ACK 23 is written with response.
- Uses a serialized command-write queue, response correlation, connection resets, a client-hello timeout and a historical transfer watchdog; adds manual history resync UI and chunk ACK counter.
- Missing tokens, malformed END frames, database failures and GATT write errors never advance the strap with a speculative ACK. Unacknowledged data remains eligible for retransmission.
- No trim, force-read-pointer, erase or undocumented high-frequency-sync maintenance commands are included.

## 0.15.3 (build 22)

- Adds a dedicated WHOOP protocol-capture JSON export reconstructed from the stored raw GATT notification fragments using the existing per-characteristic reassembler and frame CRC validation.
- Includes only complete incoming protocol/history frames of types 47, 49 and 56, retaining exact frame bytes, channel UUID and receive time together with model/hardware/firmware revision metadata.
- Explicitly excludes realtime type-40 HR/RR frames, decoded physiological samples, Bluetooth peripheral identifier and serial number from the dedicated capture archive.
- Adds a device-scoped raw-notification query, a bounded capture size, capture summary counters for invalid/filtered/truncated frames, and tests for fragmented/interleaved channels, CRC failures and privacy exclusions.
- The capture is receive-only: it does not initiate a session, write to the command characteristic, send ACKs or advance a cursor.

## 0.15.2 (build 21)

- Adds an explicit historical decoding policy: `referenceBaseline` remains available for offline parser fixtures, while the CoreBluetooth receive path selects `opaqueOnly` for both type-47 records and type-49 metadata until target-firmware captures validate the layouts and command semantics.
- Keeps envelope/CRC validation and persists the complete type-47/type-49 frames with their original channel and receive timestamp; type-47 layout bytes remain visible but header fields and typed R18/R20/R21/R26 fields are not inferred on-device.
- Prevents unverified type-49 command values from opening or closing the historical chunk accumulator on the physical device. No guessed START/END/COMPLETE meaning is allowed to affect persistence boundaries.
- Adds tests proving that opaque-only type-47 and type-49 paths preserve their exact raw frame and payload while declining reference-layout/boundary classification.
- Extends firmware analysis with the nested 512-byte image-header layout, vector-table evidence and Thumb disassembly observations. The file remains a raw firmware image without source-level symbols; no command or ACK byte layout is inferred.

## 0.15.0 (build 19)

- Adds a CRC-validated WHOOP type-49 metadata parser for HISTORY_START, HISTORY_END and HISTORY_COMPLETE, retaining the complete raw payload and frame.
- Adds a bounded pure-Swift chunk accumulator that stages type-47 records between START and END, supports multiple END-delimited chunks and discards incomplete sessions.
- Integrates type-49 notifications into the iOS receive path. A chunk is persisted only after END; records outside an active session continue through passive persistence.
- Keeps END payload bytes opaque: no timestamp, trim cursor or ACK token is inferred from unvalidated offsets. No command, history request, ACK or cursor advancement is sent or performed.
- Adds tests for metadata classification, CRC/type rejection, chunk boundaries, multiple chunks, incomplete sessions and capacity overflow.
- Inspects the uploaded Maverick firmware image (SHA-256 `1eddf82b2f97d28cad36baf494eae250130e2bd0fe54a538fca68593f8ff0c04`). Embedded metadata reports `50.41.x.x` and build time `2026-07-29T18:10:29`; the image contains history-transfer, phone-response, retry, flash-trim and wrap-state strings. The filename labels it 50.41.1.0, but the masked embedded version does not independently confirm that patch. See `docs/WHOOP_50_41_1_0_FIRMWARE_ANALYSIS.md`.


## 0.14.0 (build 18)

- Adds SQLite schema migration 3 and a `historical_records` table for parsed WHOOP type-47 records, complete validated frames, device/channel provenance, strap timestamps, receive times and decoder version.
- Persists R18/R20/R21/R26 payloads as typed, Codable structures while preserving opaque layouts and mismatched-length records with their original bytes.
- Deduplicates exact retransmissions using device ID, notification channel and complete raw-frame bytes; record-index reuse alone is not treated as identity.
- Adds actor-isolated save/query/count APIs and an atomic historical-sync commit that inserts records, raw frames, scalar samples and the next opaque cursor together.
- Streams parsed type-47 records from CoreBluetooth into SQLite without issuing proprietary commands or advancing a sync cursor.
- Upgrades portable JSON archives to schema v2 and includes historical records in export/import; schema-v1 archives remain importable with an empty historical-record collection.
- Adds tests for record persistence/reopen, exact duplicate handling, atomic record/cursor commit, archive round-trip, idempotent import and schema-v1 compatibility.

## 0.13.0 (build 17)

- Adds strict, pure-Swift structural decoding for historical packet-47 layouts R18 (124 bytes), R20 (2,140 bytes), R21 (1,244 bytes) and R26 (88 bytes).
- Revalidates the WHOOP envelope at the parser boundary, checks fixed lengths and bounds-checks R18/R20/R21 sample counts before reading arrays.
- Retains raw RR words, optical codes, IMU vectors, metadata and the complete validated frame; no wavelength, optical calibration, IMU scale, sleep stage or clinical interpretation is inferred.
- Unknown layouts and known layouts with a different frame length stay opaque instead of being forced through a possibly incompatible schema.
- Adds deterministic tests for known field offsets, signed samples, counts, length mismatch, unknown layouts, CRC failures and unsupported packet types.
- Displays recognized historical layout metadata in Device diagnostics without initiating a command or promoting raw values into analytics.
- Uses the current protocol reference's 50.42.1.0 layout baseline as a research boundary; physical compatibility with target firmware 50.41.1.0 remains unverified.

## 0.12.0 (build 16)

- Adds an opaque, Codable per-device synchronization checkpoint model.
- Adds actor-isolated APIs to read a device checkpoint and atomically commit one device's WHOOP samples, original raw frames and next cursor in a single SQLite transaction.
- Stores cursors as Base64 only as a reversible SQLite representation; the public API exposes the original bytes without interpreting them.
- Filters out simulated/imported data and records explicitly associated with another device from a WHOOP sync batch.
- Adds persistence/reopen tests for cursor byte fidelity, raw-frame/sample durability, device isolation and invalid device IDs.
- Does not send WHOOP commands, acknowledge historical chunks or enable type-47 decoding; those remain gated on verified target-firmware fixtures and protocol validation.

## 0.11.0 (build 15)

- Adds a pure-Swift five-minute RR time-domain analyzer for RMSSD, SDRR, pRR20, pRR50, mean/median RR and CVRR.
- Enforces one-device isolation, at least 240 seconds of observed span, 100 accepted intervals, 80 valid successive pairs, at least 80% accepted intervals and a five-second adjacency gap limit.
- Rejected or implausible intervals break successive-pair calculations; no ectopic-beat interpolation is claimed.
- Adds the metrics to Trends, labelled as PPG-derived PRV and explicitly excluded from Recovery/Readiness.
- Adds deterministic tests for known vectors, pNN thresholds, gaps, rejected beats, device isolation and configuration validation.

## 0.10.1 (build 14)

- Fixes Device Information Service value handling by parsing manufacturer/model/hardware/firmware strings in the CoreBluetooth value-update callback, after the characteristic read completes.
- Keeps characteristic discovery limited to scheduling reads and subscriptions; it no longer references a value before one is received.

## 0.10.0 (build 13)

- Reads the standard Device Information Service (0x180A): manufacturer, model number, hardware revision and firmware revision.
- Displays device identity and firmware on the Device screen so hardware/firmware compatibility can be checked without relying only on the Bluetooth name.
- Uses explicit MG model and WG50 hardware-revision signals as additional evidence for WHOOP 5 RR profile selection.
- Does not read or persist the serial-number characteristic.


## 0.9.0 (build 12)

- Adds a pure Swift decoder for WHOOP 5/MG realtime packet type 40: Unix timestamp, heart rate, declared R-R count and 1/1024-second RR words.
- Routes valid type-40 HR/RR measurements into the same local sample pipeline as standard HR notifications, retaining the actual proprietary service and notification-channel UUIDs.
- Stores sample timestamps from the strap separately from phone-side raw-frame receive timestamps.
- Preserves the complete CRC-validated type-40 frame for traceability and keeps original GATT notification fragments in the raw archive.
- Adds tests for timestamp/HR/RR decoding, zero RR words, wrong packet types and truncated RR payloads.
- Does not send a client hello, write proprietary commands or start historical offload.


## 0.8.1 (build 11)

- Corrects two test fixture byte arrays for the standard Heart Rate Measurement RR parser; no parser behavior change.
- Distinguishes WHOOP 5/MG candidates from generic WHOOP-name matches when selecting the WHOOP-specific RR unit profile. Generic WHOOP models retain the SIG conversion unless the WHOOP 5/MG custom service is discovered.


## 0.8.0 (build 10)

- Corrects WHOOP 5.0/MG RR interpretation on the standard 0x2A37 characteristic: an identified WHOOP 5 uses raw milliseconds, while generic BLE devices retain the Bluetooth SIG 1/1024-second conversion.
- Retains raw RR words and the selected unit on parsed measurements for traceability.
- Adds validated JSON archive restoration into SQLite.
- Archive restore inserts only missing day keys and UUID-backed samples/frames; it never replaces existing day snapshots or duplicates records.
- Adds an iOS file importer for VITAL JSON backups.
- Isolates HRV and cardiovascular-load analysis by device ID, including unlabelled records.
- Adds regression tests for RR units, cross-device isolation, archive validation and non-destructive restore.


## 0.6.0 (build 8)

- Adds a quality-gated Edwards cardiovascular-load analyzer over real HR samples.
- Includes only minute buckets with at least 45 seconds of accepted coverage and no sample gap above five seconds; partial minutes are not interpolated.
- Adds a locally persisted maximum-heart-rate setting and wires the derived load into the Load screen.
- Keeps this independent score separate from WHOOP Strain and excludes demo/simulated observations.
- Adds tests for complete-minute load, sparse/gapped minutes, data provenance and maximum-HR validation.


## 0.5.0 (build 7)

- Adds a conservative rolling short-term RMSSD analyzer over accepted RR intervals, with adjacency breaks for rejected beats, device isolation, time-gap checks and a minimum 30-interval threshold. This result is not used as nightly HRV or readiness.
- Restores recent RR observations from SQLite and exposes the short-term RMSSD indicator on the Trends screen.
- Adds a versioned JSON archive export containing persistent snapshots, physiological samples and original BLE payloads, with demo/simulated data excluded.
- Adds an iOS share-sheet action to save or share the local archive.
- Adds automated tests for RR window quality and archive round-trip/provenance.


## 0.4.0 (build 6)

- Broad BLE discovery fallback; WHOOP service/name matches are ranked first.
- Bounded automatic reconnect after an explicitly selected peripheral disconnects; explicit disconnect clears the saved target.
- Restores the selected peripheral after Bluetooth becomes available and adds a GATT service-discovery timeout.
- Adds a read-only WHOOP 5.0 GATT profile with four documented notification-channel UUIDs. The separate command characteristic is never written.
- Subscribes only to notification/indication characteristics exposed by the peripheral.
- Reassembles WHOOP 5 frames independently per notification channel and rejects trailing bytes in strict frame decoding.
- Archives original custom-channel notification payloads in SQLite before interpretation.
- Adds tests for channel isolation, GATT UUID classification and strict frame-length validation.
- Updates Device diagnostics and CI workflow (macOS 15 Intel, Node 24 actions and cancellation of obsolete runs).

## 0.3.0 (build 5)

- Replaces JSON snapshot persistence with a versioned SQLite database.
- Adds schema migrations for daily snapshots, physiological samples, raw BLE frames and device sync state.
- Automatically imports the previous daily-snapshots.json file once and keeps a migrated backup.
- Stores timestamped HR/RR observations with origin, quality, device ID, sequence and source-frame linkage.
- Stores standard Heart Rate Measurement payloads as raw frames, with atomic batch writes.
- Adds bounded read APIs for historical samples and raw frames.
- Adds an isolated deterministic HR/RR simulator; simulated values are excluded from real-data persistence.

## 0.2.2 (build 4)

- Coalesces frequent BLE heart-rate updates and flushes pending snapshots when the app leaves the active scene.
- Adds BLE scan and connection timeouts.

## 0.2.1 (build 3)

- Adds data-origin safeguards, RMSSD adjacency correction, serialized persistence and sensor-contact validation.
- BLE scanner is owned by the app, not the Device tab.

## 0.2.0 (build 2)

- Adds launch-screen metadata, responsive dashboard improvements and initial live-HR persistence.

The WHOOP BLE implementation remains read-only and requires validation with the physical WHOOP 5.0.
