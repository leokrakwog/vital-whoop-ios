# VITAL

## Latest milestone: 0.16.21 (build 44)

The physical WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0 profile has target-gated structural decoding for R18 and R26 history records. The latest full device archive contains 58 R26 records across two bursts (1,450 raw codes total), with the original 88-byte frames retained. Device diagnostics now summarize the complete reconstructed raw-code range and signed-delta distribution, including Int16 saturation counts. R26 remains uncalibrated: VITAL does not infer wavelengths, sample rate, SpO2, sleep, HRV or Readiness from these values. R20, R21 and other firmware profiles remain opaque until separately validated.


A personal, local-first iOS companion for the WHOOP 5.0. VITAL is an independent project with a transparent analytics layer. It is not affiliated with WHOOP.

## Core feature set

- Read-only GET_DATA_RANGE preflight on the validated firmware profile; reports unread ring-buffer pages and always falls back to the normal history request.

- WHOOP 5 R18 sensor diagnostics: decoded skin/auxiliary temperatures, motion/gravity and raw movement counters; byte 82 stays experimental and is never presented as SpO₂.

- Native SwiftUI shell with five tabs: Today, Sleep, Load, Trends and Device.
- Clearly labelled demo data; fixture values are never represented as sensor measurements.
- Platform-pure Swift core package with SQLite-backed local storage.
- Five-minute RR time-domain analysis: RMSSD, SDRR, pRR20, pRR50, mean/median RR and CVRR, with explicit sample, continuity and quality gates. A separate RR-stream continuity panel reports actual latest-window and longest-run coverage without synthesizing missing intervals. Poincaré SD2 and SD1/SD2 are calculated from the same accepted adjacent pairs; SD1 is retained internally but not shown separately because of its close relationship to RMSSD. All remain experimental PPG-derived PRV metrics, outside readiness.
- Assigns stable, monotonically increasing RR sample order per device across packets that share the same whole-second timestamp; restores its sequence high-water mark from SQLite without interpreting the unresolved subsecond field. A non-correcting local-median screen reports statistical RR outlier candidates; it never labels ectopic beats or arrhythmias, modifies source values, or feeds readiness. Validated ectopic-beat handling remains future work.
- Provisional personal-baseline readiness composite. It is not WHOOP Recovery and is not clinically validated.
- Rolling 28-day personal baseline builder, requiring at least seven valid daily observations per metric; Trends exposes per-metric coverage and conservative 7/14/21-day confidence tiers.
- Edwards-style zone-weighted training-load calculator. It is not mapped to WHOOP's 0–21 Strain scale.
- WHOOP 5.0/MG frame-envelope decoder with CRC16-Modbus and CRC32 validation, strict declared-length checks and BLE fragment reassembly.
- Per-notification-channel reassembly buffers, so fragments from different GATT channels cannot be mixed.
- Bluetooth SIG Heart Rate Measurement parser for HR and RR intervals;
- WHOOP 5 R18 raw band-state coverage diagnostics in the Sleep screen (wake/still/asleep/up only; never treated as REM/light/deep staging or a clinical sleep score). generic BLE follows the SIG 1/1024-second unit, while WHOOP 5 type-40/R18 and validated standard-characteristic profiles use observed millisecond wire values (50.44.1.0 / WG50_r45 and the previously observed 50.41.1.0 profile). Unknown WHOOP 5 profiles keep HR live but withhold RR from analytics until validated.
- Broad BLE discovery fallback; devices advertising the WHOOP service or containing WHOOP in their name are ranked first.
- Reads and displays standard Device Information Service manufacturer, model, hardware revision and firmware revision; serial number is not read or stored. Physical acquisition and history transfer have been exercised on WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0.
- Bounded automatic reconnect after the user explicitly selects a peripheral; explicit disconnect clears the saved target and stops retries.
- Subscribes to the four documented WHOOP 5.0 notification channels and uses the command characteristic for CLIENT_HELLO and the normal historical-read commands; when Device Information is readable, the handshake waits for firmware and hardware identity first.
- Device diagnostics show per-channel notification counts and most recent receive times, reset for each BLE session; channel labels use distinct characteristic IDs (FD4B0003, FD4B0004, FD4B0005, FD4B0007).
- Original custom-channel notification payloads are archived in SQLite before interpretation.
- Adds a dedicated protocol-capture JSON export reconstructed from saved BLE notification fragments. It includes complete CRC-valid type-47/49/56 frames with channel/timestamp and firmware metadata, while excluding type-40 HR/RR, decoded samples, Bluetooth device ID and serial number.
- WHOOP 5/MG realtime packet type 40 has a pure-Swift HR/RR decoder; valid samples enter SQLite with the original proprietary GATT channel, strap timestamp and separately recorded phone receive time.
- Offline/reference packet-47 structural parsers support R16/R17 ECG, R18, R20 optical, R21 inertial, R22 queued-channel and R26 optical layouts. Physical WHOOP 5.0 captures validate the 124-byte R18 and 88-byte R26 envelopes for firmware 50.44.1.0 / hardware WG50_r45; only that exact profile enables R18/R26 diagnostic decoding. Previously stored opaque R18/R26 frames are re-decoded in place while preserving original bytes and provenance. R20/R21, other layouts and unknown firmware remain opaque, and historical RR words are not promoted to PRV/HRV/Readiness.
- Extends atomic historical-chunk commits to include typed records, raw frames, scalar samples and the opaque cursor in one transaction. Passive type-47 reception stores records without changing any cursor.
- Uses JSON archive schema v3 with historical-record backup/restore and validated personal settings; schema-v1/2 archives remain importable.
- Implements the WHOOP 5 session and historical-read flow: CLIENT_HELLO, command 22 SEND_HISTORICAL_DATA, type-49 START/END/COMPLETE boundaries and command 23 per-chunk ACK.
- Extracts the exact eight-byte HISTORY_END token from raw frame bytes 21..<29 only when all bytes precede the verified CRC32 trailer.
- Serializes historical record/metadata events and commits each END-delimited chunk, the complete raw END frame and the opaque token atomically to SQLite before sending the ACK with GATT write-response confirmation.
- Holds ACKs on missing tokens, malformed boundaries, database errors or Bluetooth write failures; unacknowledged chunks remain on the device for replay. A watchdog and a manual resync control are included.
- Versioned SQLite database for daily snapshots, decoded HR/RR samples, original BLE payloads, typed historical records and device sync state.
- See `docs/WHOOP_HISTORICAL_SYNC.md` for the protocol flow, safety conditions and open-source research references. No trim, force-read-pointer or erase commands are included.
- Rolling short-term RMSSD analysis over accepted RR samples, with strict continuity and quality checks; it is not treated as nightly HRV.
- Five-minute time-domain PRV analysis over one device's accepted RR stream; metrics are shown separately from readiness and clearly labelled as PPG-derived PRV rather than ECG-HRV. The metrics retain RR terminology until ectopic correction is implemented.
- Portable JSON archive export and restore for persistent snapshots, physiological samples and raw BLE payloads, with iOS share/save/file-import actions.
- Version-3 backups also include the validated personal maximum-heart-rate setting; schema-1/2 archives remain importable, and a valid local setting is never overwritten by an imported preference. Bluetooth pairing identifiers are intentionally excluded. Imports deduplicate by day key and record UUID, preserving existing local data.
- Edwards-style cardiovascular load calculated from real HR samples only when a minute has at least 45 seconds of accepted coverage and no gap longer than five seconds.
- User-configurable maximum heart rate; no age-based formula is assumed. The Edwards result is separate from WHOOP Strain.
- Five-second coalescing for local database writes.
- Isolated deterministic simulator for HR/RR interface testing. Simulated samples are not persisted and cannot enter real snapshots or readiness calculations.

## Build and test the core on Windows, macOS or Linux

Install Swift 6 and SQLite development headers (Linux package: libsqlite3-dev), then run:

swift test --package-path VITALCore

This validates platform-independent models, calculations, protocol-envelope checks, per-channel fragment handling, SQLite persistence, legacy JSON migration and simulator data generation. The SwiftUI app and CoreBluetooth target require Xcode on macOS.

## Build the iOS app in GitHub Actions

GitHub Actions runs core tests on Ubuntu and builds an unsigned iOS IPA on a macOS 15 Intel runner (the successful CI build used Xcode 16.4). XcodeGen is installed by the workflow when missing. Obsolete runs for the same branch are cancelled to avoid a queue of redundant builds.

Download the VITAL-unsigned-IPA artifact from a successful workflow run. The artifact is unsigned and cannot be installed on the iPhone as-is. Signing with a free Apple ID through Sideloadly is a separate step; free signing normally expires after seven days. A green core test job does not replace the Xcode build, and a successful Xcode build does not prove BLE compatibility with the physical WHOOP.

## Release 0.15.3

This maintenance milestone adds a dedicated protocol-capture export. It reconstructs complete CRC-valid incoming type-47/49/56 frames from the raw notification archive, preserves channel and receive-time provenance, and includes only non-serial device firmware metadata. Realtime type-40 HR/RR frames and decoded samples are excluded. It sends no commands or acknowledgements.

## Release 0.15.0

This milestone adds a testable reference-baseline metadata classifier and history chunk accumulator, but the live device pipeline uses an explicit raw-only policy until sanitized target-firmware captures validate type-49 boundaries and packet-47 layouts. Complete validated frames are retained byte-for-byte. No proprietary command, history request, acknowledgement or cursor advancement is enabled.

## Release 0.14.0

This milestone adds durable local storage and backup/restore for structurally decoded WHOOP packet-47 records. Each record retains its typed layout payload, full validated frame, device, original notification channel and receive timestamp. Exact retransmissions are deduplicated per device/channel. The new historical sync commit API can include records and cursor advancement in one SQLite transaction, but no WHOOP offload commands or acknowledgements are sent.

## Release 0.13.0

This milestone adds a conservative structural decoder for documented WHOOP 5/MG historical packet-47 layouts R18, R20, R21 and R26. It validates exact frame lengths and declared sample counts, retains raw optical and inertial codes, and leaves unknown or differently-sized layouts opaque. The current public reference uses firmware 50.42.1.0 as its common layout baseline; this is not physical validation on target firmware 50.41.1.0 and does not enable historical offload commands.

## Release 0.12.0

This milestone adds the storage-side durability boundary for future historical sync: each device's raw frames, decoded samples and opaque cursor are committed atomically, and the checkpoint survives app restarts. It deliberately does not enable WHOOP commands or claim that historical records are decoded. Physical firmware validation and verified type-47 fixtures are still required.

## Release 0.11.0

This milestone adds a quality-gated five-minute RR time-domain analyzer (RMSSD, SDRR, pRR20, pRR50, mean/median RR and CVRR) and exposes it on Trends. It does not yet correct ectopic beats, calculate nightly HRV or feed Recovery/Readiness. Measurements are labelled as PPG-derived PRV and require physical WHOOP 5.0 validation.

## Release 0.10.1

This maintenance milestone fixes asynchronous Device Information Service reads: CoreBluetooth discovery schedules the reads, and manufacturer/model/hardware/firmware strings are parsed only when the value callback returns. The serial number remains unrequested.

## Release 0.10.0

This milestone reads the standard Device Information Service and displays manufacturer, model, hardware revision and firmware revision. The serial number is not collected. Model/hardware information helps identify the WHOOP 5/MG profile.

## Release 0.9.0

This milestone decodes WHOOP 5 realtime packet type 40 (HR/RR) and routes validated measurements into the local sample store. It keeps proprietary packet-40 RR ticks separate from the non-SIG millisecond convention observed on standard 0x2A37. Original custom-channel fragments and complete frames are preserved. No proprietary command or session handshake is sent.

## Release 0.8.0

This milestone adds a non-destructive JSON backup/restore flow, isolates derived analyses by device, and applies the documented WHOOP 5.0 RR millisecond convention only to identified WHOOP 5 devices on the standard 0x2A37 characteristic. Generic BLE devices continue to use Bluetooth SIG RR ticks.

## Release 0.6.0

This milestone wires the independent Edwards cardiovascular-load calculator to accepted HR observations. Only complete minutes with at least 45 seconds of coverage and no gap above five seconds are included. The user supplies a personal maximum HR; VITAL does not infer it from age. This metric is not WHOOP Strain.

## Release 0.5.0

This milestone adds short-term RR-based RMSSD analysis and a portable JSON archive export. Short-term RMSSD remains separate from nightly HRV and readiness. Exports contain snapshots, physiological samples and raw BLE payloads; simulated/demo values are excluded.

## Release 0.4.0

This milestone hardens BLE discovery/reconnection and begins passive WHOOP 5.0 custom-channel acquisition. VITAL subscribes to supported notification characteristics, reassembles frames independently per channel, and stores the original notifications locally. It deliberately does not write to the command characteristic or initiate the proprietary session handshake.

## Release history

- 0.15.2: explicit raw-only live history policy pending target-firmware fixtures; no command writes or ACKs.
- 0.15.1: archive provenance fix and END/record persistence regression coverage.
- 0.14.0 (build 18): durable type-47 historical-record storage and archive schema v2.
- 0.13.0 (build 17): packet-47 structural decoder for R18/R20/R21/R26 with opaque unknown-layout handling.
- 0.12.0 (build 16): atomic per-device historical-chunk persistence and durable opaque sync cursor API; no protocol offload enabled.
- 0.11.0 (build 15): five-minute PPG-derived PRV time-domain metrics and Trends panel.
- 0.10.1 (build 14): parse Device Information values in the asynchronous CoreBluetooth value callback.
- 0.11.0 (build 15): quality-gated five-minute RR time-domain metrics and Trends presentation; PPG-derived PRV kept separate from readiness.
- 0.10.0 (build 13): read-only Device Information Service model, hardware, manufacturer and firmware display; serial is not collected.
- 0.9.0 (build 12): realtime packet-40 HR/RR decoder and sample ingestion with distinct strap and receive timestamps.
- 0.8.1 (build 11): tightened WHOOP 5/MG identification for the RR unit profile and corrected RR parser test fixtures.
- 0.8.0 (build 10): WHOOP 5 RR unit correction, multi-device analytical isolation, validated JSON archive restore and non-destructive SQLite deduplication.
- 0.6.0 (build 8): quality-gated Edwards cardiovascular load from real HR minutes and a user-configured maximum HR.
- 0.5.0 (build 7): short-term RR-based RMSSD analysis, versioned JSON archive export and iOS share/save action.
- 0.4.0 (build 6): broad BLE discovery, bounded reconnect, GATT discovery timeout, passive custom-channel subscriptions, raw notification archive, per-channel frame reassembly, stricter frame validation and expanded protocol tests.
- 0.3.0 (build 5): versioned SQLite repository, JSON-to-SQLite migration, raw HR payload archive, decoded HR/RR samples, atomic batch writes and isolated sample simulator.
- 0.2.2 (build 4): bounded persistence batching, lifecycle flush and BLE scan/connection timeouts.
- 0.2.1 (build 3): data-origin safeguards, RMSSD adjacency correction, serialized persistence, sensor-contact validation and reassembler header validation.
- 0.2.0 (build 2): launch-screen metadata, responsive dashboard improvements and initial live-HR persistence.

## Architecture

VITALiOS (SwiftUI + CoreBluetooth) calls into VITALCore (Swift + SQLite). The core owns physiological models, the WHOOP 5 frame decoder, per-channel reassembly, GATT profile identifiers, standard HR/RR parsing, analytics and local persistence. The on-device database contains daily snapshots, timestamped physiological samples, raw BLE payloads, device sync state and schema migration history.

See STORAGE_SCHEMA.md for table details and migration behavior.

## Data integrity and device compatibility

- Demo and simulated values are never represented as sensor readings.
- Only WHOOP/imported data are accepted by the persistence boundary.
- Raw notifications and derived metrics are stored separately.
- Missing or low-quality inputs produce insufficient data, not a fabricated score.
- VITAL Readiness is a transparent experimental heuristic, not WHOOP's proprietary score and not clinically validated.
- Sleep and Load screens still contain illustrative values where real inputs are unavailable.
- The app targets iOS 16+. Physical discovery, notification delivery and history-record acquisition have been exercised with WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0; background and long-duration reconnect behaviour, plus other firmware profiles, still require separate testing.
- The upstream WHOOP 5 profile reference consulted for the GATT notification UUIDs currently identifies firmware 50.42.1.0 as its evidence boundary. This does not establish that all operations or record layouts work on 50.41.1.0.
- On WHOOP 5.0 / WG50_r45 / firmware 50.44.1.0, the live history path structurally decodes only the physically validated R18 and R26 packet-47 envelopes. R18 RR values remain diagnostic-only; R26 remains uncalibrated raw optical data. Neither is used for PRV, HRV or Readiness. R20/R21 and other packet-47 layouts remain raw until separately validated. Type-49 history transfer and chunk ACKs have been observed on this physical profile.

## Privacy

The application is local-first. No health data or device identifiers are sent to a VITAL server. Raw BLE payloads remain on-device in SQLite. Do not commit real WHOOP captures, database files or Apple signing credentials to GitHub.

## Third-party research references

See RESEARCH_NOTES.md and ATTRIBUTION.md. Protocol facts are used as factual interoperability information; no third-party implementation source is copied. Review source licences before any future code reuse.

## Disclaimer

VITAL is an independent hobby project, not affiliated with WHOOP. It is not a medical device and does not diagnose, treat or prevent disease. Do not use its experimental scores for medical decisions.
