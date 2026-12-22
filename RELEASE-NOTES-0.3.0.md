# VITAL 0.3.0 — Storage and simulation milestone

## Included

- Versioned SQLite repository replaces JSON as the active local store.
- Existing `daily-snapshots.json` data is migrated once to SQLite and retained as `daily-snapshots.json.migrated`.
- Daily snapshots, scalar HR/RR samples and original BLE notification payloads are stored separately.
- Decoded samples reference the source raw frame. Snapshot/sample/frame batch persistence is transactional.
- Repository read APIs are available for historical samples and raw frame inspection.
- Device tab includes a clearly labelled local HR/RR simulator. It is not a BLE peripheral or WHOOP protocol emulator, and simulated data is excluded from all real-data storage and analytics.
- BLE notification event handoff captures standard HR/RR measurement notifications for local ingestion.

## Validation performed

- `swift test --package-path VITALCore` on Swift 6.2.1 / Linux: 25 tests passed.
- SQLite persistence and raw BLOB round-trip tested.
- Legacy JSON migration and backup tested.
- Simulator determinism and repository exclusion tested.
- Full Xcode / SwiftUI / CoreBluetooth build not executed in this environment. GitHub Actions Xcode 27 build remains the iOS compile gate.
- No physical WHOOP BLE test performed.
