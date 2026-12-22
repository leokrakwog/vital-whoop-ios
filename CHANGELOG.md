# Changelog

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
