# VITAL roadmap

## Milestone 0 — foundation
- [x] SwiftUI app shell and five primary tabs.
- [x] Demo fixtures visibly marked as demo-only.
- [x] Pure Swift core package and SQLite storage.
- [x] RMSSD, provisional baseline readiness and Edwards-style training-load calculations.
- [x] WHOOP 5.0/MG frame-envelope decoder with CRC16-Modbus and CRC32 validation.
- [x] BLE fragment reassembler with header validation and strict frame-length checks.
- [x] Per-notification-channel reassembly pipeline in the platform-independent core.
- [x] Bluetooth SIG Heart Rate Measurement parser for HR and RR intervals.
- [x] Atomic persistence batches, legacy JSON migration and isolated HR/RR simulator.
- [x] GitHub Actions workflow for Linux tests and an unsigned iOS build on macOS.

## Milestone 1 — actual strap acquisition
- [x] Read Device Information values only after the BLE value callback returns the characteristic data; keep discovery and value parsing in their correct CoreBluetooth lifecycle callbacks.
- [x] Read and display standard Device Information Service manufacturer/model/hardware/firmware fields; avoid collecting the serial number.
- [x] Decode the documented WHOOP 5/MG realtime type-40 HR/RR packet into local HR/RR samples, retaining the complete raw frame and distinct device/receive timestamps.
- [x] Apply WHOOP 5 RR millisecond semantics only to devices advertising/discovering the WHOOP 5/MG service or explicitly named WHOOP 5/MG; generic WHOOP-name matches do not trigger the override.
- [x] Apply WHOOP 5 firmware 50.41.1.0 RR millisecond semantics on standard 0x2A37 only for identified WHOOP 5 devices; generic BLE devices retain the SIG tick conversion.
- [x] Broad BLE discovery fallback; likely WHOOP devices are ranked first.
- [x] Bounded automatic reconnect after the user explicitly selects a peripheral.
- [x] Restore the selected peripheral after Bluetooth becomes available; explicit disconnect disables retries.
- [x] Connection and GATT service-discovery timeouts with explicit status reporting.
- [x] Discover the WHOOP 5 custom service and subscribe passively to its four documented notification channels when exposed.
- [x] Preserve original custom-channel notification payloads locally before parsing.
- [x] Export complete CRC-valid WHOOP history/protocol frames (types 47/49/56) reconstructed from per-channel saved BLE notifications, with firmware metadata and without type-40 HR/RR samples or device identifiers.
- [ ] Verify discovery, connection, standard HR/Battery and proprietary notification subscriptions on the physical strap; the supplied firmware image contains an embedded `50.41.1.0` string, but the installed Device Information revision still needs to match.
- [ ] Capture sanitized protocol fixtures from the user's own device.
- [ ] Confirm notification sequence and fragment boundaries on firmware 50.41.1.0.

## Milestone 2 — historical data pipeline
- [x] Validate the WHOOP 5 envelope and CRC16/CRC32; preserve raw fragments before interpretation.
- [x] Keep fragment buffers independent per GATT notification channel.
- [x] Add strict structural parsing for documented packet-47 R18/R20/R21/R26 shapes, with exact-length and sample-count bounds and opaque fallback for unknown variants.
- [ ] Activate each packet-47 schema on device only after obtaining sanitized WHOOP 5.0 fixtures correlated with the physical strap's Device Information firmware revision; the supplied image contains an internal `50.41.1.0` version literal, but is not itself a BLE capture.
- [ ] Validate R18/R20/R21/R26 and unknown-layout handling against sanitized captures from each supported firmware version; synthetic tests alone are not device validation.
- [x] Add an atomic storage boundary that commits one device's raw frames, decoded samples and opaque cursor together; restore the cursor byte-for-byte after restart.
- [x] Add an atomic API capable of committing typed history records, raw frames, scalar samples and a cursor together; passive receive does not advance the cursor.
- [x] Add a testable type-49 reference-baseline classifier and bounded START/END/COMPLETE chunk accumulator in VITALCore.
- [x] Keep live type-47/type-49 device ingestion raw-only until packet layouts and boundary semantics are verified against the installed target firmware.
- [ ] Enable type-49 START/END/COMPLETE classification and END-boundary chunk persistence on device only after sanitized firmware-matched captures validate the command values and metadata payload shape.
- [ ] Connect the durable checkpoint API to a WHOOP-specific offload state machine only after command/ack semantics and target-firmware fixtures are verified.
- [x] Persist type-47 frames as raw records with the original GATT channel and phone receive time; exact retransmissions are deduplicated per device/channel.
- [ ] Decode strap timestamps and typed R18/R20/R21/R26 fields on device after target-firmware fixtures validate offsets and layout semantics.
- [x] Include historical records in portable archive schema v2 and preserve schema-v1 import compatibility.
- [x] Add a dedicated, bounded protocol-capture export for incoming complete history/protocol frames; malformed and incomplete frames are not promoted to capture records.
- [ ] Define retention, export-size limits and backup policies for long-term raw captures.

## Milestone 3 — validated analytics
- [x] Edwards-style cardiovascular load wired to accepted real HR observations, with per-minute coverage and continuity gates and a user-supplied maximum HR.
- [x] Short-term RMSSD analyzer over accepted contiguous RR observations with explicit sample-count and time-gap requirements; kept separate from nightly HRV/readiness.
- [x] Five-minute RR time-domain metrics (RMSSD, SDRR, pRR20, pRR50, mean/median RR and CVRR) with one-device isolation, coverage and quality gates; PPG-derived PRV remains separate from readiness.
- [ ] HRV quality and ectopic-beat handling; compare independent implementations.
- [ ] Personal baselines with minimum sample thresholds and confidence.
- [ ] HRV analysis windows from contiguous validated RR series.
- [ ] Sleep-window detection and sleep staging only after required accelerometer/HR features are validated.
- [ ] RHR, respiratory rate and stress calculations with method citations and quality flags.
- [ ] Exercise load/TRIMP and fitness trends; only calculate VO2max when inputs support it.
- [ ] Compare VITAL outputs with external exports and known reference implementations.

## Milestone 4 — product polish
- [x] Validated JSON archive import with SQLite deduplication and preservation of existing daily snapshots.
- [x] Versioned JSON export for snapshots, physiological samples and original BLE payloads; demo and simulated data excluded.
- [ ] Persist and migrate user settings and data safely.
- [ ] Import Apple Health/CSV where technically and legally appropriate.
- [ ] Export user data in documented formats.
- [ ] Accessibility, localization, battery use and background BLE investigation.
- [ ] Prepare repeatable signed IPA release instructions for AltStore/SideStore.

## Release gate

VITAL must not display a metric as real unless it is derived from real input data with an identifiable method. A metric without adequate signal quality or baseline must display insufficient data instead of a score. The app is for personal wellness exploration, not medical diagnosis.
