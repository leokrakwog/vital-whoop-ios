# VITAL SQLite storage schema

Database path on iOS: `Application Support/VITAL/vital.sqlite`. SQLite is accessed only through the actor-isolated `DailySnapshotRepository` in `VITALCore`. The package links the platform SQLite library through the small `CSQLite` system module; no SQLite source is vendored.

## Migrations

Migrations are recorded in `schema_migrations` and run transactionally during repository initialization.

- **Version 1 — initial storage:** `daily_snapshots`, `physiological_samples`, `raw_ble_frames` and indexes.
- **Version 2 — synchronization state:** `device_sync_state`, now used by the actor-isolated durable checkpoint API. No schema migration is required for this feature.

The old `daily-snapshots.json` file is decoded with ISO-8601 dates, imported only if the new snapshot table is empty, and then renamed to `daily-snapshots.json.migrated`. The backup is deliberately retained. Import filters out demo/simulated snapshots.

## Tables

### `daily_snapshots`

One compact Codable snapshot per local calendar day. `day_key` is the primary key. The encoded payload preserves the full current `DailySnapshot` model and can evolve with Codable-compatible defaults.

### `physiological_samples`

One scalar value per observation: UUID, timestamp, kind, value, unit, origin, quality, device ID, source frame ID and sequence index. Current sample kinds include HR in bpm, RR interval in milliseconds and battery percentage. The repository accepts only `.whoop` and `.imported` origins.

### `raw_ble_frames`

Original BLE characteristic notification bytes, timestamp, device identifier, service UUID, characteristic UUID and data origin. Live ingestion archives standard Heart Rate Measurement (`180D` / `2A37`) payloads and the original fragments received on the four WHOOP 5 custom notification channels.

### `device_sync_state`

One row per device for last-seen time, last-sync time and an opaque cursor. The public `DeviceSyncState` model exposes the cursor as `Data`; SQLite stores a reversible Base64 representation in the existing TEXT column. `DailySnapshotRepository.commitSyncBatch` writes a device's WHOOP samples, raw frames and next cursor in one `BEGIN IMMEDIATE` transaction. A failed insert rolls back the cursor update as well. The caller must validate the protocol's chunk-completion boundary before calling this API; VITAL does not currently run a WHOOP history offload or send acknowledgements.

### `schema_migrations`

Applied schema version, migration name and application timestamp.

## Provenance and simulator isolation

`DataOrigin` distinguishes `.demo`, `.whoop`, `.imported` and `.simulated`. Only `.whoop` and `.imported` are persistable. The repository enforces that rule even if a caller accidentally submits demo/simulated samples or raw frames. The in-app simulator only updates a separate UI state and does not enter the real snapshot, baseline or database pipeline.

## Atomic ingestion

`recordBatch(snapshot:samples:rawFrames:)` writes the compact daily snapshot, decoded scalar observations and their original payload frames inside one `BEGIN IMMEDIATE` transaction. `commitSyncBatch(deviceID:samples:rawFrames:cursor:committedAt:)` provides the equivalent durable boundary for one historical chunk and its opaque cursor. Both roll back on failure. UUID primary keys and `INSERT OR IGNORE` protect against duplicate sample/frame insertion.

## Known limitations

- Portable JSON archive export and validated non-destructive restore are implemented for snapshots, physiological samples and original BLE payloads.
- No raw-frame retention policy yet; storage size should be monitored once live collection is tested.
- WHOOP 5 realtime packet type 40 is decoded into HR/RR samples; historical type-47 records, event families and the WHOOP-specific offload state machine remain unimplemented. The checkpoint API is storage groundwork only.
- The current iOS BLE path has not yet been validated against the physical WHOOP 5.0 firmware 50.41.1.0.
