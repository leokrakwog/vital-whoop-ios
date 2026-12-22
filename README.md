# VITAL

A personal, local-first iOS companion for the WHOOP 5.0. VITAL is an independent project with a transparent analytics layer. It is not affiliated with WHOOP.

## Current milestone — 0.3.0

- Native SwiftUI shell with five tabs: Today, Sleep, Load, Trends and Device.
- Clearly labelled demo data; fixture values are not treated as sensor measurements.
- Platform-pure Swift core package with a small SQLite C system-library module.
- RMSSD calculation with basic physiological interval bounds. Ectopic-beat correction and signal-quality filtering are not implemented yet.
- Provisional personal-baseline readiness composite. It is explicitly not WHOOP Recovery and is not clinically validated.
- Rolling 28-day personal baseline builder, requiring at least seven valid daily observations per metric.
- Edwards-style zone-weighted training-load calculator. It is not mapped to WHOOP's 0–21 Strain scale.
- WHOOP 5.0/MG frame-envelope decoder with CRC16-Modbus and CRC32 validation, plus BLE notification fragment reassembly.
- Bluetooth SIG Heart Rate Measurement (0x2A37) parser for HR and RR intervals.
- CoreBluetooth discovery/connection attempt using the documented WHOOP 5.0/MG service UUID, read-only enumeration of its custom GATT characteristics, and subscription attempts for standard Heart Rate and Battery characteristics. Physical-device validation, proprietary-channel pairing and historical offload are not implemented.
- Versioned SQLite database with daily snapshots, decoded HR/RR samples, original BLE notification frames and a device sync-state table reserved for historical sync.
- Automatic one-time migration of the old `daily-snapshots.json` file to SQLite; the original is retained as `daily-snapshots.json.migrated`.
- Five-second coalescing for database writes; snapshots, scalar samples and raw frames from one ingestion batch are committed together.
- Isolated deterministic simulator for HR/RR interface testing. Simulated samples are not persisted and cannot enter real snapshots or readiness calculations.
- **26 Swift core tests pass** on Swift 6.2 / Linux in the current development environment.
- GitHub Actions workflow: Linux core tests and an Xcode 27 unsigned iOS build. The workflow expects XcodeGen 2.49.1 and fails explicitly if Homebrew provides a different version.

## Build and test the core on Windows, macOS or Linux

Install Swift 6 and SQLite development headers (Linux: `libsqlite3-dev`), then run:

```bash
swift test --package-path VITALCore
```

This validates the platform-independent models, calculations, protocol-envelope checks, SQLite repository, legacy JSON migration and simulator data generator. The SwiftUI app and CoreBluetooth target require Xcode on macOS.

## Publish to GitHub from Windows

See [`PUBLISH_WINDOWS.md`](PUBLISH_WINDOWS.md). When applying an update to an existing clone, preserve the `.git` directory. Do not commit real WHOOP data, raw captures or Apple signing credentials.

## Build the iOS app in macOS CI

After pushing an update:

1. GitHub Actions runs the core tests on Linux.
2. The Xcode 27 runner checks the XcodeGen version, generates `VITAL.xcodeproj`, builds the iOS target without code signing and packages an unsigned IPA.
3. Download the `VITAL-unsigned-IPA` artifact from the successful workflow run.

The CI artifact is **unsigned** and cannot be installed on the iPhone as-is. Signing with a free Apple ID through Sideloadly is a separate step; free signing normally expires after seven days. A green core test job does not replace the Xcode build, and a successful Xcode build does not prove BLE compatibility with the physical WHOOP.

## Release 0.3.0

Release 0.3.0 moves local persistence to SQLite. The repository stores day-level snapshots separately from timestamped HR/RR samples and original standard Heart Rate Measurement BLE payloads. Sample and frame IDs are linked for traceability. The previous JSON snapshot file is imported once, then retained as a `.migrated` backup.

The Device tab now includes a local deterministic HR/RR simulator for UI and ingestion-flow testing. The simulator is not a Bluetooth peripheral and does not emulate the WHOOP protocol. Its records use the `simulated` origin, are excluded from persistence and never affect real snapshots, history or readiness.

## Release history

- **0.3.0 (build 5):** versioned SQLite repository, JSON-to-SQLite migration, raw HR payload archive, decoded HR/RR samples, atomic batch writes, sample/frame history read APIs and isolated sample simulator.
- **0.2.2 (build 4):** bounded persistence batching, lifecycle flush, BLE scan/connection timeouts and XcodeGen version check.
- **0.2.1 (build 3):** data-origin safeguards, RMSSD adjacency correction, serialized persistence, sensor-contact validation and reassembler header validation.
- **0.2.0 (build 2):** launch-screen metadata, iOS 27 CI runner, responsive dashboard improvements and initial live-HR persistence.

## Architecture

```text
VITALiOS (SwiftUI + CoreBluetooth)
        |
        v
VITALCore (Swift + SQLite)
  - Physiological models and data provenance
  - WHOOP 5 frame envelope decoder + fragment reassembler
  - Standard HR/RR characteristic parser
  - HRV / baseline / readiness calculations
  - Zone-weighted training load
  - SQLite migrations and repository
  - Deterministic isolated HR/RR simulator
        |
        v
On-device SQLite database (`Application Support/VITAL/vital.sqlite`)
  - daily_snapshots: compact daily summaries
  - physiological_samples: timestamped scalar HR/RR values
  - raw_ble_frames: original BLE characteristic payloads
  - device_sync_state: reserved sync cursor/state table
  - schema_migrations: applied schema versions
```

See [`STORAGE_SCHEMA.md`](STORAGE_SCHEMA.md) for table details and migration behavior.

## Data integrity rules

- Demo and simulated values are never represented as sensor readings.
- The repository only accepts `.whoop` and `.imported` origins; `.demo` and `.simulated` records are rejected at the persistence boundary.
- Raw data and computed metrics are stored separately. Samples can reference the raw notification frame from which they were decoded.
- Every derived metric must identify its method, input coverage and confidence.
- Missing or low-quality inputs should produce `nil` / “insufficient data”, not a fabricated score.
- The VITAL Readiness score is a provisional transparent heuristic, not WHOOP's proprietary score and not clinically validated.
- The current Sleep and Load screens contain illustrative data, not a fully validated sleep stager or WHOOP Strain implementation.

## Device compatibility

The app targets iOS 16+ and the CI iOS build uses the Xcode 27 toolchain / iOS 27 SDK. The generated Info.plist includes `UILaunchScreen`. The WHOOP 5.0/MG service UUID and frame envelope are based on community protocol documentation. Actual discovery, pairing, characteristics, data availability and historical sync must be tested with the user's physical device and firmware 50.41.1.0. No claim of end-to-end strap compatibility is made at this milestone.

## Privacy

The application is designed local-first. No health data or device identifiers are sent to a VITAL server. The first implementation has no backend. Only source code, documentation and synthetic data belong in the public GitHub repository. Raw BLE captures can contain device-related information; do not commit database files or real captures to GitHub.

## Third-party research references

See [`RESEARCH_NOTES.md`](RESEARCH_NOTES.md) and [`ATTRIBUTION.md`](ATTRIBUTION.md). VITAL currently contains no copied source files from the referenced projects. Their licenses must be reviewed before any future code reuse. SQLite is linked as a system library; no third-party SQLite source is vendored.

## Disclaimer

VITAL is an independent hobby project, not affiliated with WHOOP. It is not a medical device and does not diagnose, treat or prevent disease. Do not use its experimental scores for medical decisions.
