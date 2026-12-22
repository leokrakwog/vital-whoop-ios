# Changelog

## 0.3.0 (build 5)

- Replaces JSON snapshot persistence with a versioned SQLite database (`vital.sqlite`).
- Adds schema migrations for daily snapshots, physiological samples, raw BLE frames and device sync state.
- Automatically imports the previous `daily-snapshots.json` file once and keeps a `.migrated` backup.
- Stores HR and RR observations as timestamped samples, preserving origin, quality, device ID, sequence and source-frame linkage.
- Stores original standard Heart Rate Measurement BLE payloads as raw frames, with sample/frame commits grouped in one SQLite transaction.
- Adds bounded read APIs for historical samples and raw frames.
- Adds an isolated deterministic HR/RR simulator in the Device screen; simulated values are explicitly marked and rejected by the real-data repository.
- Adds BLE notification event handoff from CoreBluetooth to the local ingestion pipeline.
- Adds database migration, raw-frame round-trip and simulator-isolation tests.

## 0.2.2 (build 4)

- Coalesces frequent BLE heart-rate updates into a bounded local-save batch (up to one snapshot write every 5 seconds while streaming).
- Flushes any pending snapshot when the app leaves the active scene state.
- Adds a 20-second BLE scan timeout and a 15-second connection timeout with explicit status messages.
- Pins the expected XcodeGen version in GitHub Actions to make project generation reproducible.
- Updates project metadata and documentation to version 0.2.2.

## 0.2.1 (build 3)

- Live readings no longer write HRV; RMSSD no longer pairs non-adjacent beats.
- With stored history and no record today, demo values are no longer shown beside real data.
- Serialized snapshot writes; readings without sensor contact are ignored.
- BLE scanner owned by the app, not the Device tab.
- Reassembler validates the header CRC before trusting the length.
- Missing sleep shows a dash instead of 0%. Portrait only.

## 0.2.0 (build 2)

- Added the generated `UILaunchScreen` Info.plist entry to remove legacy letterboxed rendering on modern iPhones.
- Updated the GitHub Actions iOS build runner to `xcode-27`, matching the iOS 27.3 device environment.
- Made the Today readiness panel more resilient to narrow phone widths.
- Prevented long metric labels such as “Respirazione” from wrapping awkwardly in the metric grid.
- Added a separate latest-heart-rate field so live BLE readings are not mislabeled as daily averages.
- Connected received HR/RR notifications to the local daily snapshot repository; demo fixtures are excluded from real-data storage.

The WHOOP BLE implementation remains read-only and requires validation with the physical WHOOP 5.0.
