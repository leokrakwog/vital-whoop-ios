# VITAL

A personal, local-first iOS companion for the WHOOP 5.0. VITAL is an independent project with a transparent analytics layer. It is not affiliated with WHOOP.

## Current milestone — foundation in progress

- Native SwiftUI shell with five tabs: Today, Sleep, Load, Trends and Device.
- Clearly labelled demo data; the prototype cannot mistake fixture values for real sensor measurements.
- Platform-pure Swift core package.
- RMSSD calculation with basic physiological interval bounds. Ectopic-beat correction and signal-quality filtering are not implemented yet.
- Provisional personal-baseline readiness composite. It is explicitly not WHOOP Recovery and is not clinically validated.
- Rolling 28-day personal baseline builder, independently requiring at least seven valid daily observations per metric.
- Edwards-style zone-weighted training-load calculator. It is not mapped to WHOOP's 0–21 Strain scale.
- WHOOP 5.0/MG frame-envelope decoder with CRC16-Modbus and CRC32 validation, plus BLE notification fragment reassembly.
- Bluetooth SIG Heart Rate Measurement (0x2A37) parser for HR and RR intervals.
- CoreBluetooth discovery/connection attempt using the documented WHOOP 5.0/MG service UUID, read-only enumeration of its custom GATT characteristics, and subscription attempts for standard Heart Rate and Battery characteristics. Physical-device validation, proprietary-channel pairing and historical offload are not implemented yet.
- Local JSON snapshot repository with day-level upsert. Live HR updates are coalesced in memory and persisted at most once every five seconds while streaming, with a flush when the app leaves the active scene state. Production storage will use a versioned database after the record schema is audited.
- **22 Swift core tests pass** on Swift 6.2 / Linux in the current development environment.
- GitHub Actions workflow: Linux core tests and a macOS Xcode build that packages an unsigned iOS IPA. The workflow expects XcodeGen 2.49.1 and fails explicitly if Homebrew provides a different version.

## Build the core on Windows, macOS or Linux

Install Swift 6, then run:

```bash
swift test --package-path VITALCore
```

This validates the platform-independent models, calculations, protocol-envelope checks and local snapshot repository. The SwiftUI app and CoreBluetooth target require Xcode on macOS.

## Publish to GitHub from Windows

See [`PUBLISH_WINDOWS.md`](PUBLISH_WINDOWS.md). Create an empty **public** repository, then initialize and push this folder with Git. Do not commit real WHOOP data, raw captures or Apple signing credentials.

## Build the iOS app in macOS CI

After pushing a release update:

1. GitHub Actions runs the core tests on Linux.
2. A macOS runner checks the XcodeGen version lock, generates `VITAL.xcodeproj`, builds the iOS target without code signing and packages an unsigned IPA.
3. Download the `VITAL-unsigned-IPA` artifact from the successful workflow run.

The CI artifact is **unsigned**: it cannot be installed on the iPhone as-is. Signing with a free Apple ID through AltStore or SideStore is a separate step; free signing normally expires after seven days. The iOS build has not yet been executed in this Linux development environment, so the first macOS CI run is the actual Xcode compile check.

## Release 0.2.2

Release 0.2.2 coalesces frequent live heart-rate updates into bounded persistence batches (maximum one daily-snapshot write every five seconds while streaming) and flushes pending data when the app leaves the active scene state. BLE scans now stop after 20 seconds and pending connections time out after 15 seconds. GitHub Actions checks the expected XcodeGen version (2.49.1) before generating the Xcode project.

The 0.2.0 launch-screen and iOS 27 build changes remain included. The app remains in demo mode until real data is received from the physical WHOOP.

## Release history

- **0.2.2 (build 4):** bounded persistence batching, lifecycle flush, BLE scan/connection timeouts, pinned XcodeGen expectation.
- **0.2.1 (build 3):** data-origin safeguards, RMSSD adjacency correction, serialized persistence, sensor-contact validation and reassembler header validation.
- **0.2.0 (build 2):** launch-screen metadata, iOS 27 CI runner, responsive dashboard improvements and initial live-HR persistence.

## Architecture

```text
VITALiOS (SwiftUI + CoreBluetooth)
        |
        v
VITALCore (platform-pure Swift)
  - Models and quality metadata
  - WHOOP 5 frame envelope decoder + fragment reassembler
  - Standard HR/RR characteristic parser
  - HRV / baseline / readiness calculations
  - Zone-weighted training load
  - Local daily-snapshot repository
        |
        v
On-device storage
  - prototype: atomic JSON files
  - planned: versioned SQLite tables for raw frames, decoded samples and metrics
```

## Data integrity rules

- Demo values are never represented as sensor readings.
- Raw data and computed metrics will be stored separately.
- Every derived metric must identify its method, input coverage and confidence.
- Missing or low-quality inputs should produce `nil` / “insufficient data”, not a fabricated score.
- The VITAL Readiness score is a provisional transparent heuristic, not WHOOP's proprietary score and not clinically validated.
- The current Sleep and Load screens contain illustrative data, not a fully validated sleep stager or WHOOP Strain implementation.

## Device compatibility

The app targets iOS 16+ and the CI iOS build uses the Xcode 27 toolchain / iOS 27 SDK. The generated Info.plist includes `UILaunchScreen` so modern iPhone displays use the full device canvas. The WHOOP 5.0/MG service UUID and frame envelope are based on community protocol documentation. Actual discovery, pairing, characteristics, data availability and historical sync must be tested with the user's physical device and firmware 50.41.1.0. No claim of end-to-end strap compatibility is made at this milestone.

## Privacy

The application is designed local-first. No health data or device identifiers are sent to a VITAL server. The first prototype contains no backend. Only source code, documentation and synthetic data belong in the public GitHub repository.

## Third-party research references

See [`RESEARCH_NOTES.md`](RESEARCH_NOTES.md) and [`ATTRIBUTION.md`](ATTRIBUTION.md). VITAL currently contains no copied source files from the referenced projects. Their licenses must be reviewed before any future code reuse.

## Disclaimer

VITAL is an independent hobby project, not affiliated with WHOOP. It is not a medical device and does not diagnose, treat or prevent disease. Do not use its experimental scores for medical decisions.
