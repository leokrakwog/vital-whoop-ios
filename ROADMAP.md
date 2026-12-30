# VITAL roadmap

## Milestone 0 — foundation
- [x] SwiftUI app shell and five primary tabs.
- [x] Demo fixtures visibly marked as demo-only.
- [x] Pure Swift core package and SQLite storage.
- [x] RMSSD, provisional baseline readiness and Edwards-style training-load calculations.
- [x] WHOOP 5.0/MG frame-envelope decoder with CRC16-Modbus and CRC32 validation.
- [x] BLE fragment reassembler with header validation and strict frame-length checks.
- [x] Per-notification-channel reassembly pipeline in the platform-independent core.
- [x] Per-channel WHOOP notification counters and last-receive timestamps in Device diagnostics, reset per BLE session.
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
- [x] Discover the WHOOP 5 custom service, subscribe to its four notification channels and identify the command characteristic.
- [x] Run CLIENT_HELLO only after all supported notification subscriptions are active and readable firmware/hardware identity is available; correlate its command response before enabling history sync.
- [x] Preserve original custom-channel notification payloads locally before parsing.
- [x] Export complete CRC-valid WHOOP history/protocol frames (types 47/49/56) reconstructed from per-channel saved BLE notifications, with firmware metadata and without type-40 HR/RR samples or device identifiers.
- [x] Verify discovery, connection, standard HR/RR, battery and all four proprietary notification subscriptions on the physical WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0.
- [x] Capture and analyze a physical protocol export containing 1,639 CRC-valid R18 records, 18 CRC-valid R26 records and type-49 history boundaries on 50.44.1.0 / WG50_r45; raw biometric payloads are not committed to the repository.
- [x] Confirm complete frame reconstruction without invalid or truncated frames in the observed 50.44.1.0 capture.

## Milestone 2 — historical data pipeline
- [x] Validate the WHOOP 5 envelope and CRC16/CRC32; preserve raw fragments before interpretation.
- [x] Keep fragment buffers independent per GATT notification channel.
- [x] Add strict structural parsing for documented packet-47 R18/R20/R21/R26 shapes, with exact-length and sample-count bounds and opaque fallback for unknown variants.
- [x] Activate only the R18 packet-47 structural parser for WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0, gated by exact firmware, hardware, 124-byte length and marker 0x80 from the physical capture.
- [x] Re-decode already-persisted opaque R18 frames in-place after the matching firmware/hardware identity is confirmed, preserving raw frames and provenance.
- [x] Validate the R26 88-byte envelope on physical 50.44.1.0 / WG50_r45 captures; the updated full archive contains 58 CRC-valid frames across two bursts, with 1,450 raw codes and no nonzero padding; expose raw codes only.
- [x] Verify opaque-to-typed R26 persistence across SQLite reopen and JSON archive round-trip, retaining frame bytes, identity and receive-time provenance.
- [x] Expose aggregate raw-code range, delta direction and Int16 saturation diagnostics without assigning sample timing or calibrated units.
- [ ] Validate R20/R21 and unknown-layout handling against physical captures from each supported firmware version; synthetic tests alone are not device validation.
- [x] Add an atomic storage boundary that commits one device's raw frames, decoded samples and opaque cursor together; restore the cursor byte-for-byte after restart.
- [x] Add an atomic API capable of committing typed history records, raw frames, scalar samples and a cursor together; passive receive does not advance the cursor.
- [x] Add a testable type-49 reference-baseline classifier and bounded START/END/COMPLETE chunk accumulator in VITALCore.
- [x] Keep unvalidated type-47 historical payloads opaque on-device; permit only the target-validated R18/R26 formats for 50.44.1.0 / WG50_r45 while preserving original raw frames. Type-49 START/END/COMPLETE handling remains enabled.
- [x] Extract the exact eight-byte HISTORY_END token from raw bytes 21..<29 only when the entire token precedes the CRC32 trailer.
- [x] Implement the normal history command flow: CLIENT_HELLO, SEND_HISTORICAL_DATA (22), and per-chunk HISTORICAL_DATA_RESULT (23).
- [x] Serialize historical receive events and commit each END chunk, complete raw boundary frame and opaque token atomically in SQLite before sending ACK 23.
- [x] Require a successful CoreBluetooth write-with-response completion for every command; hold or omit ACK on missing token, queue error or failed local commit.
- [x] Add a history watchdog and a manual repeat-sync action; unacknowledged chunks remain replayable.
- [x] Expand the offline type-47 reference decoder to R16/R17 ECG and R22 queued-channel records, with raw-value preservation and synthetic CRC-valid tests.
- [x] Enforce an exact live type-47 firmware allowlist: decode only validated R18/R26 frames on 50.44.1.0 / WG50_r45; retain unvalidated layouts and profiles as opaque records.
- [x] Verify the CLIENT_HELLO/history transfer path reaches HISTORY_COMPLETE and two chunk ACK writes on physical WHOOP firmware 50.44.1.0 / WG50_r45; further firmware profiles still require independent captures.
- [x] Persist type-47 frames as raw records with the original GATT channel and phone receive time; exact retransmissions are deduplicated per device/channel.
- [x] Decode the R18 header and structural fields on device for firmware 50.44.1.0 / WG50_r45; R18 RR words remain diagnostic-only pending independent semantic validation.
- [x] Decode R26 on device for the exact 50.44.1.0 / WG50_r45 profile, retaining raw optical codes and footer metadata without calibration or physiology.
- [ ] Decode R20/R21 layouts on device only after matching target-firmware captures validate their offsets and semantics.
- [x] Include historical records and validated user settings in portable archive schema v3; preserve schema-v1/2 import compatibility.
- [x] Add a dedicated, bounded protocol-capture export for incoming complete history/protocol frames; malformed and incomplete frames are not promoted to capture records.
- [ ] Define retention, export-size limits and backup policies for long-term raw captures.

## Milestone 3 — validated analytics
- [x] Edwards-style cardiovascular load wired to accepted real HR observations, with per-minute coverage and continuity gates and a user-supplied maximum HR.
- [x] Short-term RMSSD analyzer over accepted contiguous RR observations with explicit sample-count and time-gap requirements; kept separate from nightly HRV/readiness.
- [x] Five-minute RR time-domain metrics (RMSSD, SDRR, pRR20, pRR50, mean/median RR and CVRR) with one-device isolation, coverage and quality gates; PPG-derived PRV remains separate from readiness.
- [x] Poincaré SD1/SD2 axes and SD1/SD2 ratio from the same accepted contiguous RR pairs, with reference-formula tests; PPG-derived PRV only, not readiness.
- [x] Add a non-correcting local-median RR outlier screen with continuity segmentation, transparent candidate counts and synthetic tests; it does not identify ectopy or feed readiness.
- [x] Expose RR accepted/rejected counts and longest continuous runs by device and recent window; keep this diagnostic separate from PRV scoring.
- [ ] HRV quality and ectopic-beat handling; compare independent implementations.
- [x] Personal baseline coverage by metric over completed days, with minimum seven-day threshold and transparent 7/14/21-day confidence tiers; confidence describes sample coverage, not clinical accuracy.
- [x] Preserve monotonically increasing per-device RR sample order across packet boundaries and same-second timestamps; restore sequence high-water marks from persisted samples without inferring beat timestamps.
- [ ] HRV analysis windows from contiguous validated RR series.
- [ ] Sleep-window detection and sleep staging only after required accelerometer/HR features are validated.
- [ ] RHR, respiratory rate and stress calculations with method citations and quality flags.
- [ ] Exercise load/TRIMP and fitness trends; only calculate VO2max when inputs support it.
- [ ] Compare VITAL outputs with external exports and known reference implementations.

## Milestone 4 — product polish
- [x] Validated JSON archive import with SQLite deduplication and preservation of existing daily snapshots.
- [x] Versioned JSON export for snapshots, physiological samples and original BLE payloads; demo and simulated data excluded.
- [x] Version portable personal settings with the data archive; validate the maximum-HR value, preserve existing valid local settings on restore, and retain schema-1/2 import compatibility. Bluetooth pairing identifiers remain local.
- [ ] Import Apple Health/CSV where technically and legally appropriate.
- [ ] Export user data in documented formats.
- [ ] Accessibility, localization, battery use and background BLE investigation.
- [ ] Prepare repeatable signed IPA release instructions for AltStore/SideStore.

## Release gate

VITAL must not display a metric as real unless it is derived from real input data with an identifiable method. A metric without adequate signal quality or baseline must display insufficient data instead of a score. The app is for personal wellness exploration, not medical diagnosis.
