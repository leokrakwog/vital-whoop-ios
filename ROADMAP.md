# VITAL roadmap

## Milestone 0 — foundation
- [x] SwiftUI app shell and five primary tabs.
- [x] Demo fixtures visibly marked as demo-only.
- [x] Pure Swift core package.
- [x] Basic RMSSD implementation with physiological interval bounds.
- [x] Provisional personal-baseline readiness composite with abstention when data are insufficient.
- [x] Edwards-style zone-weighted training-load calculator (not WHOOP Strain).
- [x] WHOOP 5.0/MG frame envelope decoder with CRC16-Modbus and CRC32 validation.
- [x] BLE fragment reassembler.
- [x] Bluetooth SIG Heart Rate Measurement (2A37) parser for HR and RR intervals.
- [x] BLE discovery/connection layer, read-only enumeration of the custom WHOOP GATT service and subscription attempts for standard HR and Battery characteristics (hardware validation pending).
- [x] SQLite storage with schema migrations, daily snapshots, decoded samples and original BLE frames.
- [x] One-time migration from the prototype JSON snapshot file with a retained backup.
- [x] Atomic persistence batches for snapshots, scalar samples and raw frames.
- [x] Isolated deterministic HR/RR simulator; simulated data rejected by the real-data repository.
- [x] 26 automated core tests passing on the available Swift 6.2 Linux toolchain.
- [x] GitHub Actions workflow for Linux tests and an unsigned iOS build on macOS.

## Milestone 1 — actual strap acquisition
- [ ] Verify on the physical WHOOP that connection and standard Heart Rate/Battery subscriptions work on firmware 50.41.1.0.
- [ ] Complete the BLE connection state machine, automatic reconnect policy and explicit disconnect recovery. Timeout handling is present from 0.2.2.
- [ ] Capture sanitized protocol fixtures from the user's own device for reproducible tests.
- [ ] Verify custom 5.0 notifications, packet sequencing and notification fragment boundaries.
- [ ] Confirm firmware 50.41.1.0 compatibility on hardware.
- [ ] Add a service-discovery timeout and a cautious scan strategy after observing real advertisement behavior.

## Milestone 2 — historical data pipeline
- [ ] Implement schema-driven type/sequence-specific record decoder.
- [ ] Decode one record family at a time and add fixture tests for every supported version.
- [ ] Add crash-safe offload cursors and duplicate protection using `device_sync_state`.
- [x] Store raw standard HR notifications and decoded HR/RR samples separately.
- [ ] Extend raw-frame capture to validated WHOOP custom-service notifications after subscription behavior is verified.
- [ ] Define retention, export and backup policies for raw captures.

## Milestone 3 — validated analytics
- [ ] HRV quality and ectopic-beat handling; compare independent implementations.
- [ ] Personal baselines with minimum sample thresholds and confidence.
- [ ] HRV analysis windows from contiguous validated RR series.
- [ ] Sleep-window detection and sleep staging only after required accelerometer/HR features are validated.
- [ ] RHR, respiratory rate and stress calculations with method citations and quality flags.
- [ ] Exercise load/TRIMP and fitness trends; only calculate VO2max when inputs support it.
- [ ] Compare VITAL outputs with external exports and known reference implementations.

## Milestone 4 — product polish
- [ ] Persist and migrate user settings and data safely.
- [ ] Import Apple Health/CSV where technically and legally appropriate.
- [ ] Export user data in documented formats.
- [ ] Accessibility, localization, battery use and background BLE investigation.
- [ ] Prepare repeatable signed IPA release instructions for AltStore/SideStore.

## Release gate

VITAL must not display a metric as real unless it is derived from real input data with an identifiable method. A metric without adequate signal quality or baseline must display “insufficient data” instead of a score. The app is for personal wellness exploration, not medical diagnosis.
