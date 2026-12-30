# VITAL — source audit and implementation decisions

## RR-stream continuity from the full 2026-12-30 archive

The build-41 export contains 742 RR samples: 737 marked accepted and 5 rejected. Applying the same plausibility range as the five-minute PRV analyzer (300–2,000 ms), the most recent five-minute window contains 32 accepted intervals. Its longest continuous segment (maximum inter-observation gap 5 seconds) contains 28 intervals across 21 seconds. The longest continuous segment anywhere in the export contains 97 intervals across 72 seconds.

The current five-minute analyzer requires at least 100 accepted RR intervals, 80 successive accepted pairs, 240 seconds of observed span and at least 80% accepted observations. The physical export therefore cannot produce a five-minute PRV result, despite having hundreds of RR samples overall. Build 44 adds a UI diagnostic for this coverage gap; it does not lower the threshold or infer missing beats.

The same export contains 3,047 R18 records, all with coarse sleep-state bits equal to WAKE. The synchronized interval is 2026-12-30 09:35:29–12:22:36 UTC (10:35–13:22 local Italy). This archive does not support a sleep session or overnight HRV conclusion.

## R26 raw-code distribution diagnostics — 2026-12-30

The R26 Device panel now reports the range and median of all reconstructed integer codes, the counts of positive/negative/zero adjacent deltas, and the number of deltas equal to the signed Int16 limits (+32767/-32768). A complete R26 window must contain exactly 25 reconstructed codes to contribute to these aggregate summaries.

These are descriptive statistics of the decoded integer stream only. Saturation counts flag that a delta reached the representable boundary; they do not reconstruct clipped information or establish sensor quality. R26 has no validated intra-window sample interval in this project, so the UI deliberately avoids a time axis, frequency analysis, wavelength assignment, calibration or physiological interpretation.

## Updated full R26 archive — 2026-12-30

The VITAL 0.16.18 (build 41) export created at 2026-12-30 12:24:38 UTC contains 3,105 typed historical records: 3,047 R18 records at decoder version 5 and 58 R26 records at decoder version 2. The R26 decoder version 2 is intentional; decoder versions are layout-specific, so the different R18 and R26 values are not a migration mismatch.

All 58 R26 records have unique record IDs, the target characteristic, an 88-byte original frame and a typed `r26` payload. Their 25-value reconstructed windows total 1,450 raw codes. The two observed bursts contain 18 records (burst counter 39; indexes 5,301,876–5,301,893) and 40 records (burst counter 44; indexes 5,307,685–5,307,724). There are 56 consecutive index transitions among 57 adjacent ordered records; the single discontinuity separates the two bursts.

An independent recomputation from the exported payloads gives raw base-code minimum 125,936, median 154,827.5 (displayed by the UI as 154,828) and maximum 269,998. The 58 motion-summary words are distinct; 25 on-wrist summary bytes and 15 signal-acceptance bytes are nonzero; all 58 padding bytes are zero. These counters describe raw bytes only and do not assign physiological meaning to the flags.

The archive contains 1,683 physiological samples and 4,927 raw BLE frames at export time. The preceding Device screenshot displayed 1,674 samples and 4,922 frames; the export includes exactly nine later samples and five later raw frames. Recounting at 2026-12-30 12:23:31 UTC reproduces the screenshot counters exactly, so the difference is explained by live ingestion between screenshot and export rather than lost or duplicated rows. All 1,683 samples reference an existing raw-frame ID.

The archive and SQLite record model preserve all 58 original R26 frames separately from physiological samples. No R26-derived physiological samples are created, and no wavelength, calibration, SpO2, sleep, HRV, Readiness or Recovery interpretation is supported by this capture.

## WHOOP 5 R26 physical structural validation — 50.44.1.0 / WG50_r45

The VITAL export produced by app version 0.16.12 (build 35) contains 18 type-47/R26 records from the user's physical WHOOP 5.0. All 18 frames are 88 bytes, pass the format-1 header CRC16 and body CRC32 checks, carry marker 0x80, and have consecutive record indexes with header timestamps advancing by one second. Each frame has the documented fixed envelope, a u32 raw base code, 24 signed 16-bit deltas, a two-byte burst field, and raw footer values. The observed R26 burst windows are retained as one base plus 24 adjacent deltas (25 reconstructed codes); no attempt is made to recover information lost to delta clipping.

This capture provides target-firmware structural evidence for the 50.44.1.0 / WG50_r45 allowlist. It does not validate optical wavelength identity, calibration, sample-rate accuracy, clinical signal-quality vocabulary, SpO2, sleep staging or any derived physiological measure. The raw motion-summary bits, status word, on-wrist-related summary and signal-acceptance byte remain uninterpreted. R26 is therefore enabled only as a raw diagnostic record; it creates no HR/RR samples and feeds no sleep, HRV, Readiness or Recovery calculation. Other layouts and firmware profiles remain opaque.

The on-device policy checks exact hardware/firmware identity, 88-byte length, marker 0x80 and both frame CRCs. Existing opaque R26 rows are re-read from their original frames while preserving their record UUID, channel, device and phone receive timestamp. No user biometric frame bytes are committed to the repository.

Protocol reference: https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_SENSORS.md#r26-compact-optical-window (the published layout's common baseline is 50.42.1.0; this VITAL activation is separately backed by the user's 50.44.1.0 physical capture).


Audit date: 2026-12-21

## Repository comparison

### 1. `ryanbr/noop` — primary protocol and iOS reference

Repository: https://github.com/ryanbr/noop

Findings from the current README and technical documentation:

- It contains shared Swift packages for protocol decoding, storage, analytics, import and design, and has an explicit `NOOPiOS` target. The iOS installation guide describes unsigned IPA releases installed through AltStore or SideStore.
- Its protocol guide documents WHOOP 5.0/MG GATT service `fd4b0001-cce1-4033-93ce-002d5875f58a`, command characteristic `fd4b0002-...`, notification characteristics `...0003`, `...0004`, `...0005`, `...0007`, plus standard Heart Rate (`180D`) and Battery (`180F`) services.
- WHOOP 5.0 framing uses a CRC16-Modbus header check and CRC32 payload check; the frame layout differs from WHOOP 4.0.
- The guide identifies realtime packets, historical records, events and metadata as distinct packet types. This is the protocol seam VITAL should implement behind a pure Swift decoder, keeping CoreBluetooth out of the decoder package.
- Its README currently says iOS live BLE is newer and less battle-tested than the macOS/Android experience. We must validate on the actual iPhone/strap rather than assume that publishing an IPA means the full lifecycle is proven.

License:

- The repository's own original code and documentation are under PolyForm Noncommercial 1.0.0. Its license explicitly permits personal hobby/research use without anticipated commercial application, requires the license and required notice to accompany distributed copies, and states protocol facts (UUIDs, frame layouts, CRC parameters and byte offsets) may be reused as factual information.
- Required notice: `Copyright 2026 NoopApp`.
- If VITAL later copies or adapts NOOP source files, preserve this notice and the full license text in the distribution. This project is presently a clean implementation of the initial core; no NOOP source files have been copied into this milestone.

### 2. `mitchellfgibson/apollo-hacked` — Swift architecture and implementation reference

Repository: https://github.com/mitchellfgibson/apollo-hacked

- The README describes a native SwiftUI iOS/macOS app and pure Swift packages for `WhoopProtocol`, `WhoopStore`, `StrandAnalytics`, `StrandImport` and `StrandDesign`.
- It reports a tested HRV / recovery / strain / sleep stack and calls out a pipelined historical offload engine with separate acknowledged and durable cursors.
- The README credits prior WHOOP 4.0 work from `johnmiddleton12/my-whoop` and WHOOP 5.0 framing from `b-nnett/goose`.
- The technical analytics document itself says some engines are library-only and not yet wired into its app pipeline. A module existing in a repository is not proof that the user-facing app currently uses it.
- No top-level LICENSE file was visible in the repository file listing during this audit. Therefore VITAL will not copy Apollo's original source code unless its author supplies an applicable license. Its public technical documentation can still inform our independent design review.

### 3. `OpenStrap/analytics` — algorithm research reference

Repository: https://github.com/OpenStrap/analytics

- Its README describes a pure Dart analytics library, explicitly scoped around a 1 Hz WHOOP 4.0 substrate (RR, HR, accelerometer and relative ADC channels).
- Its algorithm index cites published methods for sleep-window detection, HRV time/frequency analysis, PRSA, CUSUM, readiness based on ln(RMSSD), Banister TRIMP, Baevsky stress index and other measures.
- The code is AGPL-3.0. VITAL will use the publications and documented method descriptions as research leads, not copy its Dart implementation into a differently licensed app. We must also verify which inputs are actually exposed by the WHOOP 5.0 records before porting any method.

### 4. `OpenStrap/edge` — product and integration reference

Repository: https://github.com/OpenStrap/edge

- Flutter app with a broad device/data product surface and a large active issue/PR history.
- AGPL-3.0. Use for behaviour comparisons and test cases; do not copy source into VITAL without an explicit decision to comply with the licence's distribution obligations.

## Initial VITAL decisions

1. Native SwiftUI application; a platform-pure Swift package owns models and calculations.
2. CoreBluetooth stays in the iOS app layer; raw bytes are passed to pure parsing code.
3. Start with a BLE discovery-only screen using the documented WHOOP 5.0/MG service UUID. Do not send commands to the strap until the packet/command map and safe handshake have been reviewed.
4. The prototype now includes a decoder for the documented standard Heart Rate Measurement (0x2A37) payload, including HR and RR interval conversion, and the iOS app attempts to subscribe to that standard service after connection. This has not yet been validated on the physical WHOOP.
5. Use transparent, testable methods. RMSSD and a provisional personal-baseline composite are implemented for the demo. They are explicitly not WHOOP's proprietary algorithms.
6. Do not calculate SpO2, temperature, sleep stages or VO2max unless the corresponding sensor streams are decoded, their units/quality are understood and the calculation is supported by evidence.
7. Store raw records separately from derived metrics; the prototype uses JSON only until the historical schema is verified, then migrate to versioned SQLite.
8. Validate specifically against WHOOP 5.0 firmware 50.41.1.0 on hardware. Repository support claims alone are insufficient.

## Sources reviewed

- NOOP README and iOS instructions: https://github.com/ryanbr/noop and https://github.com/ryanbr/noop/blob/main/docs/IOS.md
- NOOP license: https://raw.githubusercontent.com/ryanbr/noop/main/LICENSE
- Apollo README: https://github.com/mitchellfgibson/apollo-hacked/blob/main/README.md
- Apollo protocol docs: https://github.com/mitchellfgibson/apollo-hacked/blob/main/docs/PROTOCOL.md
- Apollo analytics docs: https://github.com/mitchellfgibson/apollo-hacked/blob/main/docs/ANALYTICS.md
- OpenStrap analytics algorithm index: https://github.com/OpenStrap/analytics/blob/main/ALGORITHMS.md
- OpenStrap Edge: https://github.com/OpenStrap/edge


## WHOOP 5.0 GATT receive-only implementation — 2026-12-22

The current WHOOP 5/MG profile reference lists custom service fd4b0001-cce1-4033-93ce-002d5875f58a, separate command-write characteristic fd4b0002, and four notification channels fd4b0003, fd4b0004, fd4b0005 and fd4b0007.

VITAL now performs broad BLE discovery, ranks service/name matches, subscribes only to exposed notify/indicate channels, keeps fragment buffers separate per channel, and archives original notification payloads in SQLite before attempting envelope parsing. It never writes to the command characteristic and does not send the client hello or other proprietary commands.

Firmware boundary: the upstream profile page reviewed for this change identifies firmware 50.42.1.0 as its default evidence boundary. The target strap reported for VITAL is firmware 50.41.1.0. UUID discovery and envelope parsing are passive interoperability scaffolding, not proof that every channel, pairing requirement or record layout is compatible with 50.41.1.0. No type-47 historical field offsets or physiological interpretation are enabled by this change.

Reference: https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_WHOOP5.md


## WHOOP 5 R-R units on the standard HR service — 2026-12-22

WHOOP 5 firmware 50.41.1.0 has an observed non-Bluetooth-SIG convention on the standard Heart Rate Measurement characteristic (0x2A37): the raw 16-bit R-R words represent milliseconds directly, rather than 1/1024-second ticks. The NOOP protocol research records this from 71,464 CRC-verified frames across 19 captures and explicitly retains both `rrRawTicks` and the standard BLE conversion so callers with a known WHOOP 5 can use the raw words. VITAL keeps the generic SIG conversion as the parser default and opts into direct milliseconds only when the connected peripheral is identified as WHOOP 5 (advertised WHOOP candidate or discovered custom WHOOP 5 service). The original GATT bytes remain archived in SQLite.

References: https://github.com/ryanbr/noop/blob/main/Packages/WhoopProtocol/Sources/WhoopProtocol/Whoop5RR.swift and https://github.com/ryanbr/noop/blob/main/Strand/BLE/StandardHeartRate.swift. VITAL uses protocol observations only; no source code is copied.

## JSON archive restore

VITAL backup imports validate archive type and schema version. SQLite restores snapshots only for day keys not already present and uses `INSERT OR IGNORE` for UUID-keyed samples and raw BLE frames. Existing local snapshots are never overwritten by an imported backup. Demo and simulated records are filtered at the persistence boundary.


WHOOP unit-profile selection is restricted to devices that advertise or expose the `fd4b0001-...` WHOOP 5/MG service, or whose name explicitly identifies WHOOP 5/MG. A generic name containing only WHOOP is not enough to change RR interpretation.


## WHOOP 5 realtime packet type 40 — 2026-12-22

VITAL now has an independent pure-Swift parser for the documented packet-40 layout in reassembled format-1 frames. It reads the Unix-seconds timestamp at absolute offset 10, the adjacent u16 time field at 14 (retained uninterpreted), HR at 16, declared RR count at 17 and RR words from 18. The proprietary packet-40 RR words use 1/1024-second ticks and are converted with integer rounding `(ticks * 1000 + 512) / 1024`; zero words are retained as raw input but omitted from derived RR values. The parser is only called after the WHOOP envelope decoder has verified framing and CRCs.

Valid type-40 measurements now enter the normal local HR/RR sample ingestion path. The original complete frame is stored with its actual WHOOP service and notification-characteristic UUID. The sample timestamp comes from the strap; `receivedAt` records the phone-side reception time. The raw fragmented GATT notifications continue to be preserved independently. Unknown packet types remain opaque. No client hello, command write, session pairing or historical offload is enabled.

Firmware boundary: the packet-40 offsets and RR unit are taken from the community WHOOP 5/MG protocol reference. This parser has synthetic unit tests but has not yet been validated against the user's physical WHOOP 5.0 firmware 50.41.1.0. It is not evidence that packet 40 will be emitted without the proprietary session handshake.

Reference: https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_SENSORS.md#packet-40-live-hr-and-r-r


## Device Information Service identification — 2026-12-22

VITAL reads the standard BLE Device Information Service (0x180A) characteristics Manufacturer Name (0x2A29), Model Number (0x2A24), Firmware Revision (0x2A26) and Hardware Revision (0x2A27). These fields are displayed on-device to confirm the connected device and firmware. The serial-number characteristic (0x2A25) is intentionally not read or persisted. An explicit MG model string or WG50 hardware revision can also identify the WHOOP 5/MG RR profile; discovery of the custom fd4b service remains the primary protocol signal.


## OpenStrap algorithm portfolio and VITAL integration policy — 2026-12-22

OpenStrap/analytics is an important algorithmic reference, not a WHOOP 5.0 protocol specification. Its current catalog describes a WHOOP 4.0-oriented 1 Hz input substrate and broad families: RR artifact correction and baselines; HRV time/frequency analysis, PRSA, nocturnal RHR, CUSUM, ln-RMSSD readiness, Baevsky stress and Banister/Edwards load; sleep-window detection/staging/hypnogram/circadian indices; respiration; motion; workout detection/energy; wellness anomaly detection; and human-facing sleep regularity/coaching.

The repository is licensed AGPL-3.0. VITAL remains MIT for now. No OpenStrap implementation source is copied into VITAL by this milestone. The algorithm catalog and papers are used as a research index; each VITAL implementation is written independently from the cited scientific method. Any future direct code reuse or linking requires a separate licence decision and appropriate notices/source obligations.

WHOOP 4.0's 1 Hz signal assumptions cannot be presumed for WHOOP 5.0. Every algorithm is gated on the actual WHOOP 5.0 record families, units, timestamps, sampling rate and signal quality available in VITAL. In particular, sleep staging, respiration, motion, absolute SpO2/temperature and frequency-domain HRV remain disabled until their required sensor channels are decoded and validated.

### First independent time-domain implementation

VITAL 0.11.0 adds a five-minute time-domain analyzer over accepted pulse-to-pulse RR observations. It computes RMSSD, SDRR, pRR20, pRR50, mean/median RR and coefficient of variation, using a single-device window and explicit minimum count, observed-span, adjacency and accepted-fraction gates. These are wrist-PPG PRV estimates, not ECG-derived HRV. This first version does not implement Lipponen–Tarvainen ectopic correction, uses RR rather than NN nomenclature for its outputs, and does not claim an NN-cleaned series and does not feed nightly HRV, Recovery or Readiness.

Metric definitions are based on the Task Force report (1996). Minimum duration/count/coverage thresholds are VITAL engineering safeguards and are not clinical cut-offs. The next analytics foundations are RR artifact classification/correction, Lomb–Scargle over validated beat timestamps, PRSA and personal-baseline normalization, all independently implemented and tested.

References:
- OpenStrap analytics algorithm catalog: https://github.com/OpenStrap/analytics/blob/main/ALGORITHMS.md
- OpenStrap analytics licence: https://github.com/OpenStrap/analytics/blob/main/LICENSE
- Task Force of the European Society of Cardiology and the North American Society of Pacing and Electrophysiology (1996), Heart rate variability: standards of measurement, physiological interpretation and clinical use, *Circulation* 93(5):1043–1065.


## Device Information Service asynchronous read handling — 2026-12-22

CoreBluetooth characteristic discovery does not guarantee that `characteristic.value` is populated in the discovery callback. VITAL now schedules reads in `peripheral(_:didDiscoverCharacteristicsFor:error:)` and parses manufacturer, model, hardware and firmware UTF-8 values only in `peripheral(_:didUpdateValueFor:error:)`, after the read completes. The serial-number characteristic is not requested.


## Historical packet-47 structural parser — 2026-12-22

The current NOOP protocol reference identifies packet type 47 as historical data and byte 9 as the record-layout selector. For layouts R18/R20/R21/R26, the common header has a u32 record index at complete-frame byte 11 and Unix seconds at byte 15. The documented frame shapes are R18 124 bytes, R20 2,140 bytes, R21 1,244 bytes and R26 88 bytes. R20 has five fixed optical blocks with a per-slot valid count; R21 has independently bounded accelerometer and gyroscope counts; R26 carries one raw optical base plus 24 signed deltas. Unmapped optical/IMU metadata and scale values remain raw.

VITAL now validates the complete packet-47 format-1 envelope and CRC again at the parser boundary, checks exact documented lengths before enabling typed layouts, and bounds-checks sample counts before reading arrays. Unknown layout IDs and known IDs with a different length remain opaque, preserving the full reassembled frame for future analysis. It does not infer wavelengths, optical calibration, SpO2, IMU physical scale, sleep stages or WHOOP scores. The Device diagnostics panel displays only structural metadata; these records do not yet feed analytics or the SQLite history store.

Firmware boundary is important: the NOOP reference uses 50.42.1.0 as its common WHOOP 5/MG baseline. The repository separately documents an earlier 50.41.1.0 observation for standard HR-service R-R units, but that does not prove that the complete R18/R20/R21/R26 schemas are identical on 50.41.1.0. VITAL's parser tests are synthetic conformance tests for the documented shape, not hardware captures. Target-firmware activation remains gated on sanitized fixtures from the actual strap.

Reference: https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_SENSORS.md and https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL.md.

License boundary: NOOP's LICENSE states that its original code and documentation are PolyForm Noncommercial 1.0.0, while protocol facts (IDs, framing and byte offsets) are factual wire observations that may be reused. VITAL has not copied NOOP source code; only the documented wire facts informed this independent Swift implementation.


## WHOOP 5.0 firmware image inspection — 50.41.1.0

The user supplied MAVERICK-50.41.1.0.zbin(2).zip. The ZIP contains one file, maverick-50.41.1.0.zbin, 1,152,584 bytes. Its SHA-256 is 1eddf82b2f97d28cad36baf494eae250130e2bd0fe54a538fca68593f8ff0c04. The image has a 512-byte outer header followed by a gzip stream; decompression yields 1,734,960 bytes. Embedded metadata includes version family 50.41.x.x and build timestamp 2026-07-29T18:10:29.

The decompressed image's printable firmware strings include Maverick BLE command handlers for Abort Historical Transmits, Send Historical Data, Historical Result and Enable/Disable High Frequency Historical Sync. It also contains BLE historical state-machine log labels for awaiting metadata start/end, historical data bursts, transfer termination, retry/backstop timeouts, and response/ACK handling. Flash-layer strings describe read/write/oldest/trim pointers and wrap counts. This confirms that the supplied 50.41.1.0 image contains a historical-transfer implementation; strings do not establish the exact type-49 field offsets, cursor byte order, or ACK payload contract.

The current VITAL implementation classifies type-49 START/END/COMPLETE boundaries from CRC-validated frames, extracts the original eight-byte END token only when it is fully inside the declared payload, persists each completed chunk and its raw END frame/token atomically, and sends command 23 only after that commit succeeds. It does not interpret trim fields or issue destructive maintenance commands. Physical validation against a sanitized capture from the exact installed 50.41.1.0 strap remains outstanding.


## RR quality screening — 2026-12-23

VITAL 0.16.2 adds a diagnostic-only local-median screen over accepted RR intervals. It uses a configurable deviation threshold (initial default 250 ms), requires a local neighborhood, and splits the sequence at rejected/implausible intervals and gaps. It reports candidate counts only. It does not modify, interpolate, delete or reclassify any source interval and it does not feed PRV, readiness or training-load calculations.

The 250 ms default is a starting screen, not a universal physiological limit. Kubios documents a 250 ms "medium" threshold at 60 bpm for its threshold-based artefact correction and states that thresholds are adjusted for mean heart rate and should be selected individually. VITAL does not copy Kubios' correction behavior or present this screen as equivalent to Kubios' automatic dRR algorithm.

The 2026 guidelines for rigor and reproducibility in HRV research emphasize that automated outlier flags are not necessarily artefacts, recommend careful review, and call for transparent reporting of removed/corrected intervals. They also note that excluding abnormal intervals can create selection bias. For that reason VITAL surfaces candidates without asserting ectopy or applying corrections. Actual ectopic-beat handling remains open pending independent reference comparisons and real device captures.

References:
- Kubios HRV User's Guide 3.2, section 3.2, Artefact correction algorithms: https://www.kubios.com/downloads/Kubios_HRV_Users_Guide_3_2_0.pdf
- Guidelines for rigor and reproducibility of heart rate variability within human cardiovascular research (2026): https://journals.physiology.org/doi/full/10.1152/ajpheart.00041.2026
- Task Force of the European Society of Cardiology and the North American Society of Pacing and Electrophysiology, Heart rate variability: standards of measurement, physiological interpretation and clinical use: https://www.ahajournals.org/doi/10.1161/01.CIR.93.5.1043


## RR sample ordering across packet boundaries — 2026-12-24

The live ingestion path previously assigned RR sequence indices from zero for every notification. Packet-40 samples share one packet timestamp, and the published WHOOP 5/MG layout documents the adjacent 16-bit time field as unresolved; it does not provide an independently validated timestamp for every RR interval. Consequently, multiple packets emitted within the same Unix second could have tied timestamps and repeated local indices, leaving sorting order ambiguous.

VITAL now assigns a monotonically increasing `sequenceIndex` per device across incoming packets and restores each device's high-water mark from persisted SQLite samples. Rejected/implausible intervals still consume a position so they remain explicit adjacency breaks. This preserves observed packet arrival order where packet timestamps tie; it does not create per-beat timestamps, interpret the unresolved subsecond field, infer missing beats, or identify/correct ectopic beats.

Protocol reference boundary: [NOOP WHOOP 5/MG sensor protocol](https://github.com/ryanbr/noop/blob/main/docs/PROTOCOL_SENSORS.md), whose packet-40 section explicitly leaves the additional time field's scale and epoch coupling unresolved.


## Portable personal settings — 2026-12-24

VITAL 0.16.5 upgrades its portable archive schema to version 3 and includes the personal maximum-heart-rate value used by the Edwards-style load analyzer, but only when the saved value is in the accepted 100–240 bpm range. Import validates this field and applies it only when the destination device has no valid local value; a valid destination preference takes precedence. Version-1 and version-2 backups remain importable without settings and do not clear local preferences.

Bluetooth peripheral identifiers and pairing preferences are intentionally excluded from portable backups. The archive is a portable data/settings backup, not a device-pairing clone.


## Poincaré PRV metrics — 2026-12-24

VITAL 0.16.6 adds the Poincaré ellipse axes to its five-minute RR analysis. For the accepted successive pairs only, define (RR_x=[RR_1,\ldots,RR_{N-1}]) and (RR_y=[RR_2,\ldots,RR_N]). The rotated coordinates are ((RR_x-RR_y)/\sqrt{2}) and ((RR_x+RR_y)/\sqrt{2}); SD1 and SD2 are the sample standard deviations of those two coordinate series. The SD1/SD2 ratio is reported only when SD2 is greater than zero.

The pair set is identical to that used by the existing RMSSD and pRR calculations: rejected/implausible intervals and gaps above the configured five-second limit break adjacency. The implementation uses the sample standard deviation (n−1), finite-value checks and no interpolation. SD1 is retained in the result model but is not displayed as a separate card because it is closely related to RMSSD; Trends displays SD2 and SD1/SD2.

These are still wrist-PPG pulse-rate-variability estimates, not ECG-derived NN HRV. No ectopic-beat correction is performed, and these metrics do not feed nightly HRV, Readiness or Recovery. Synthetic reference-formula tests validate the implementation shape, not the physical WHOOP 5.0 sensor or firmware.

References:
- “The effectiveness of time domain and nonlinear heart rate variability metrics in ultra-short time series,” *Physiological Reports* (2023): https://journals.physiology.org/doi/full/10.14814/phy2.15863
- NeuroKit2 HRV nonlinear documentation, including SD1/SD2 definitions and SD1's relationship to RMSSD: https://neuropsychology.github.io/NeuroKit/functions/hrv.html
- NeuroKit2 independent implementation reference, with the successive-pair filtering and sample-standard-deviation calculations: https://github.com/neuropsychology/NeuroKit/blob/master/neurokit2/hrv/hrv_nonlinear.py
