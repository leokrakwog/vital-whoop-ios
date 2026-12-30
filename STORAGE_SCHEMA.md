# VITAL SQLite storage schema

Database path on iOS: `Application Support/VITAL/vital.sqlite`. SQLite is accessed only through the actor-isolated `DailySnapshotRepository` in `VITALCore`. The package links the platform SQLite library through the small `CSQLite` system module; no SQLite source is vendored.

## Migrations

Migrations are recorded in `schema_migrations` and run transactionally during repository initialization.

- **Version 1 — initial storage:** `daily_snapshots`, `physiological_samples`, `raw_ble_frames` and indexes.
- **Version 2 — synchronization state:** `device_sync_state`, used by the actor-isolated durable checkpoint API.
- **Version 3 — historical records:** `historical_records`, storing decoded WHOOP type-47 metadata/payload, the complete validated frame, phone receive time, channel identity and decoder version. Exact duplicate frames are ignored per device and notification channel.

The old `daily-snapshots.json` file is decoded with ISO-8601 dates, imported only if the new snapshot table is empty, and then renamed to `daily-snapshots.json.migrated`. The backup is deliberately retained. Import filters out demo/simulated snapshots.

## Tables

### `daily_snapshots`

One compact Codable snapshot per local calendar day. `day_key` is the primary key. The encoded payload preserves the full current `DailySnapshot` model and can evolve with Codable-compatible defaults.

### `physiological_samples`

One scalar value per observation: UUID, timestamp, kind, value, unit, origin, quality, device ID, source frame ID and sequence index. Current sample kinds include HR in bpm, RR interval in milliseconds and battery percentage. The repository accepts only `.whoop` and `.imported` origins.

### `raw_ble_frames`

Original BLE characteristic notification bytes, timestamp, device identifier, service UUID, characteristic UUID and data origin. Live ingestion archives standard Heart Rate Measurement (`180D` / `2A37`) payloads and the original fragments received on the four WHOOP 5 custom notification channels.

### `historical_records`

One reassembled type-47 record per row: device ID, packet layout, optional header fields (record index and strap timestamp), phone receive timestamp, service/characteristic UUID, full validated frame bytes, decoded typed payload JSON and decoder version. Unknown or length-mismatched layouts are stored as opaque payloads while retaining their complete raw frame. Deduplication uses exact raw-frame bytes within a device/channel pair, not a guessed sequence-only identity.

### `device_sync_state`

One row per device for last-seen time, last-sync time and an opaque cursor. The public `DeviceSyncState` model exposes the cursor as `Data`; SQLite stores a reversible Base64 representation in the existing TEXT column. `DailySnapshotRepository.commitSyncBatch` writes a device's WHOOP samples, raw frames and next cursor in one `BEGIN IMMEDIATE` transaction. The new `commitHistoricalSyncBatch` additionally inserts typed historical records within that same transaction. A failed insert rolls back the cursor update as well. The caller validates the protocol's chunk-completion boundary before calling this API. The iOS WHOOP path now performs CLIENT_HELLO, command 22 history requests, validated type-49 chunk handling and command 23 acknowledgements only after the chunk records, raw END frame and opaque token are committed atomically. The stored cursor is a local audit checkpoint; the wearable's resume behavior remains governed by its own token acknowledgement.

### `schema_migrations`

Applied schema version, migration name and application timestamp.

## Provenance and simulator isolation

`DataOrigin` distinguishes `.demo`, `.whoop`, `.imported` and `.simulated`. Only `.whoop` and `.imported` are persistable. The repository enforces that rule even if a caller accidentally submits demo/simulated samples or raw frames. The in-app simulator only updates a separate UI state and does not enter the real snapshot, baseline or database pipeline.

## Atomic ingestion

`recordBatch(snapshot:samples:rawFrames:)` writes the compact daily snapshot, decoded scalar observations and their original payload frames inside one `BEGIN IMMEDIATE` transaction. `commitSyncBatch(deviceID:samples:rawFrames:cursor:committedAt:)` provides the equivalent durable boundary for one historical chunk and its opaque cursor. Both roll back on failure. UUID primary keys and `INSERT OR IGNORE` protect against duplicate sample/frame insertion.

## Known limitations

- Portable JSON archive export and validated non-destructive restore are implemented for snapshots, physiological samples, original BLE payloads, decoded historical records and supported user settings. Archive schema v3 remains backward-compatible with schema-v1/2 imports.
- No raw-frame retention policy yet; storage size should be monitored once live collection is tested.
- WHOOP 5 realtime packet type 40 is decoded into HR/RR samples. On the exact WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0 profile, physically validated R18 and R26 type-47 layouts are decoded diagnostically; R26 remains raw-only. Other type-47 layouts and firmware profiles remain opaque until independently validated. Type-49 history boundaries and the normal chunk/ACK state machine are implemented; synthetic CI coverage does not replace physical-device validation.
- Physical history ingestion and target-gated R18/R26 decoding have been exercised on WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0. Other firmware profiles, R20/R21 layouts and long-duration background reconnect behaviour remain unvalidated.


## Protocol-capture export (no database schema change)

VITAL reconstructs protocol captures on demand from the existing `raw_ble_frames` rows, grouped by the original GATT characteristic and replayed through the same bounded frame reassembler and CRC validation used during live reception. The dedicated JSON export contains only complete incoming packet types 47, 49 and 56 with their exact bytes, channel UUID and receive timestamp plus non-serial model/hardware/firmware metadata. It excludes realtime packet type 40, decoded physiological samples, the Bluetooth peripheral identifier and serial number. This export does not add a new SQLite table and does not change the main VITAL archive format.
