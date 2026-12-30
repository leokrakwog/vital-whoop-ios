import Foundation
import SwiftUI
import VITALCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var today: DailySnapshot
    @Published private(set) var baseline: PersonalBaseline
    @Published private(set) var history: [DailySnapshot]
    @Published private(set) var storageStatus = "Preparazione database SQLite…"
    @Published private(set) var storedSampleCount = 0
    @Published private(set) var storedRawFrameCount = 0
    @Published private(set) var storedHistoricalRecordCount = 0
    @Published private(set) var whoopBandStateDiagnostics: Whoop5BandStateDiagnostics?
    @Published private(set) var whoopR18SensorDiagnostics: Whoop5R18SensorDiagnostics?
    @Published private(set) var whoopR26OpticalDiagnostics: Whoop5R26OpticalDiagnostics?
    @Published private(set) var shortTermHRV: HRVWindowResult?
    @Published private(set) var shortTermHRVStatus = "In attesa di almeno 30 intervalli RR validi."
    @Published private(set) var fiveMinuteHRV: HRVTimeDomainResult?
    @Published private(set) var fiveMinuteHRVStatus = "In attesa di una finestra RR di almeno 4 minuti."
    @Published private(set) var rrQualityAssessment: RRIntervalQualityAssessment?
    @Published private(set) var rrContinuityDiagnostics: RRIntervalContinuityDiagnostics?
    @Published private(set) var trainingLoadAnalysis: TrainingLoadAnalysis?
    @Published private(set) var trainingLoadStatus = "Imposta la FC massima per analizzare i dati HR reali."
    @Published private(set) var isPreparingExport = false
    @Published private(set) var exportStatus = "Nessun archivio esportato."
    @Published private(set) var dataExportURL: URL?
    @Published private(set) var isImportingArchive = false
    @Published private(set) var archiveImportStatus = "Nessun archivio importato."
    @Published private(set) var isPreparingProtocolCapture = false
    @Published private(set) var protocolCaptureExportURL: URL?
    @Published private(set) var protocolCaptureStatus = "Nessuna cattura protocollare esportata."

    // The simulator is deliberately isolated from today's snapshot, real history,
    // persistence and readiness calculations.
    @Published private(set) var simulatorIsRunning = false
    @Published private(set) var simulatedBatch: SimulatedMeasurementBatch?
    @Published private(set) var simulatorPacketCount = 0

    private let repository: DailySnapshotRepository?

    private static let persistenceIntervalNanoseconds: UInt64 = 5_000_000_000

    /// Read the actual target's version so exports cannot lag behind the shipped IPA.
    private static var archiveAppVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info["CFBundleVersion"] as? String ?? "unknown"
        return "\(version) (build \(build))"
    }
    private var pendingSnapshot: DailySnapshot?
    private var pendingSamples: [PhysiologicalSample] = []
    private var pendingRawFrames: [RawBLEFrame] = []
    private var pendingHistoricalRecords: [StoredWhoopHistoricalRecord] = []
    private var historicalSyncAccumulators: [String: Whoop5HistoricalSyncAccumulator] = [:]
    private var historicalIngestionTask: Task<Void, Never>?
    private var historicalRedecodeInFlightDeviceIDs = Set<String>()
    private var recentRRIntervals: [PhysiologicalSample] = []
    private var rrSequenceTracker = RRIntervalSequenceTracker()
    private var persistenceTask: Task<Void, Never>?
    private var simulatorTask: Task<Void, Never>?

    init() {
        let fixture = DemoFixtures.today()
        self.today = fixture.0
        self.baseline = fixture.1
        self.history = DemoFixtures.trailingSnapshots()

        do {
            self.repository = try DailySnapshotRepository()
        } catch {
            self.repository = nil
            self.storageStatus = "Database locale non disponibile: \(error.localizedDescription)"
        }

        Task { await restoreStoredData() }
    }

    var readiness: ReadinessResult {
        ReadinessEngine.evaluate(snapshot: today, baseline: baseline)
    }

    var isDemoMode: Bool {
        today.origin == .demo
    }

    var isHistoryDemo: Bool {
        history.allSatisfy { $0.origin == .demo }
    }

    // MARK: - Real WHOOP ingestion

    /// Records one accepted standard Heart Rate Measurement notification. The raw
    /// GATT payload, decoded HR and all RR values share a frame ID for traceability.
    func ingestLiveMeasurement(
        heartRateBPM: Int,
        rrIntervalsMilliseconds: [Double],
        payload: Data,
        deviceID: String,
        timestamp: Date = .now,
        receivedAt: Date = .now,
        serviceUUID: String = "180D",
        characteristicUUID: String = "2A37"
    ) {
        guard (25...240).contains(heartRateBPM) else { return }

        let frame = RawBLEFrame(
            receivedAt: receivedAt,
            deviceID: deviceID,
            serviceUUID: serviceUUID,
            characteristicUUID: characteristicUUID,
            payload: payload,
            origin: .whoop
        )

        var samples: [PhysiologicalSample] = [
            PhysiologicalSample(
                timestamp: timestamp,
                kind: .heartRateBPM,
                value: Double(heartRateBPM),
                unit: "bpm",
                origin: .whoop,
                quality: .accepted,
                deviceID: deviceID,
                sourceFrameID: frame.id
            )
        ]

        let rrSamples = rrSequenceTracker.makeSamples(
            intervalsMilliseconds: rrIntervalsMilliseconds,
            timestamp: timestamp,
            deviceID: deviceID,
            sourceFrameID: frame.id,
            origin: .whoop
        )
        samples.append(contentsOf: rrSamples)

        recentRRIntervals.append(contentsOf: samples.filter { $0.kind == .rrIntervalMilliseconds })
        if recentRRIntervals.count > 5_000 {
            recentRRIntervals.removeFirst(recentRRIntervals.count - 5_000)
        }
        updateShortTermHRV()

        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: timestamp)
        var snapshot: DailySnapshot
        if today.origin == .whoop, calendar.isDate(today.date, inSameDayAs: timestamp) {
            snapshot = today
        } else {
            snapshot = DailySnapshot(date: todayStart, origin: .whoop)
        }
        snapshot.latestHeartRateBPM = Double(heartRateBPM)
        // RR notifications are archived as individual samples. They are not promoted
        // to nightly HRV until a validated contiguous analysis window is available.

        commit(snapshot)
        queuePersistence(samples: samples, rawFrames: [frame])
    }

    /// Archives a raw notification from the WHOOP proprietary GATT channels.
    /// Payload bytes are saved unchanged, before any interpretation or reassembly.
    func ingestWhoopRawNotification(
        payload: Data,
        serviceUUID: String,
        characteristicUUID: String,
        deviceID: String,
        timestamp: Date = .now
    ) {
        guard !payload.isEmpty else { return }
        let frame = RawBLEFrame(
            receivedAt: timestamp,
            deviceID: deviceID,
            serviceUUID: serviceUUID,
            characteristicUUID: characteristicUUID,
            payload: payload,
            origin: .whoop
        )
        queuePersistence(rawFrames: [frame])
    }

    /// Serializes record and metadata handling in the exact order emitted by CoreBluetooth.
    /// The END callback does not return until the database commit is complete.
    func enqueueHistoricalRecord(_ event: WhoopHistoricalRecordNotificationEvent) {
        let previous = historicalIngestionTask
        historicalIngestionTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            self.ingestHistoricalRecord(
                event.record,
                deviceID: event.deviceIdentifier,
                serviceUUID: event.serviceUUID,
                characteristicUUID: event.characteristicUUID,
                receivedAt: event.receivedAt
            )
        }
    }

    /// Enqueues metadata behind all earlier type-47 records and invokes the supplied ACK
    /// callback only after the END chunk, raw boundary frame and opaque token are committed.
    func enqueueHistoricalMetadata(
        _ event: WhoopHistoricalMetadataNotificationEvent,
        acknowledge: @escaping (Data) -> Void
    ) {
        let previous = historicalIngestionTask
        historicalIngestionTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            if let token = await self.ingestHistoricalMetadata(
                event.metadata,
                deviceID: event.deviceIdentifier,
                serviceUUID: event.serviceUUID,
                characteristicUUID: event.characteristicUUID,
                receivedAt: event.receivedAt
            ) {
                acknowledge(token)
            }
        }
    }

    private func decoderVersion(for record: Whoop5HistoricalRecord) -> Int {
        if record.layout == 18, record.header != nil, case .r18 = record.payload {
            return 5
        }
        if record.layout == 26, record.header != nil, case .r26 = record.payload {
            return 2
        }
        return 1
    }

    /// Stores one parsed type-47 record and keeps its complete frame/channel provenance.
    /// This passive receive path deliberately does not advance the historical-sync cursor.
    func ingestHistoricalRecord(
        _ record: Whoop5HistoricalRecord,
        deviceID: String,
        serviceUUID: String,
        characteristicUUID: String,
        receivedAt: Date = .now
    ) {
        let envelope = Whoop5HistoricalRecordEnvelope(
            record: record, receivedAt: receivedAt,
            serviceUUID: serviceUUID, characteristicUUID: characteristicUUID
        )
        if var accumulator = historicalSyncAccumulators[deviceID], accumulator.isActive {
            let staged = accumulator.append(envelope)
            historicalSyncAccumulators[deviceID] = accumulator
            if staged {
                storageStatus = "Chunk storico in memoria · \(accumulator.stagedRecordCount) record · in attesa di HISTORY_END."
                return
            }
            storageStatus = "Chunk storico oltre il limite di sicurezza: chunk incompleto scartato."
            return
        }

        let stored = StoredWhoopHistoricalRecord(
            deviceID: deviceID, receivedAt: receivedAt,
            serviceUUID: serviceUUID, characteristicUUID: characteristicUUID,
            record: record, decoderVersion: decoderVersion(for: record)
        )
        queuePersistence(historicalRecords: [stored])
    }

    /// Re-decodes previously downloaded R18/R26 records for the exact physical firmware profile.
    /// Original frames and provenance remain unchanged; R26 stays raw-only and creates no physiological samples.
    func redecodeStoredWhoopHistory(
        deviceID: String,
        firmwareRevision: String?,
        hardwareRevision: String?
    ) async {
        guard firmwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines) == "50.44.1.0",
              hardwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines) == "WG50_r45",
              !deviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !historicalRedecodeInFlightDeviceIDs.contains(deviceID),
              let repository else { return }

        historicalRedecodeInFlightDeviceIDs.insert(deviceID)
        defer { historicalRedecodeInFlightDeviceIDs.remove(deviceID) }
        await historicalIngestionTask?.value
        await flushPendingSave()

        do {
            let stored = try await repository.historicalRecords(deviceID: deviceID, limit: 50_000)
            let channels = Set(Whoop5GATTProfile.notificationCharacteristicUUIDs.map { $0.lowercased() })
            var updates: [StoredWhoopHistoricalRecord] = []
            for existing in stored {
                let needsR18 = existing.layout == 18 && existing.decoderVersion < 5
                let needsR26 = existing.layout == 26 &&
                    (existing.decoderVersion < 2 || isOpaque(existing.payload))
                guard (needsR18 || needsR26),
                      existing.serviceUUID.lowercased() == Whoop5GATTProfile.serviceUUID.lowercased(),
                      channels.contains(existing.characteristicUUID.lowercased()) else { continue }
                let expectedLength = existing.layout == 18 ? 124 : 88
                guard existing.rawFrame.count == expectedLength else { continue }

                do {
                    let frame = try Whoop5FrameDecoder.decode(Array(existing.rawFrame))
                    let parsed = try Whoop5HistoricalRecordParser.parse(
                        frame, policy: .firmware504410R18R26
                    )
                    let version: Int
                    if parsed.layout == 18, case .r18 = parsed.payload {
                        version = 5
                    } else if parsed.layout == 26, case .r26 = parsed.payload {
                        version = 2
                    } else { continue }
                    guard parsed.header != nil else { continue }
                    updates.append(StoredWhoopHistoricalRecord(
                        id: existing.id, deviceID: existing.deviceID,
                        receivedAt: existing.receivedAt,
                        serviceUUID: existing.serviceUUID,
                        characteristicUUID: existing.characteristicUUID,
                        record: parsed, decoderVersion: version
                    ))
                } catch {
                    // Preserve any frame that fails CRC or exact-shape validation unchanged.
                    continue
                }
            }

            if !updates.isEmpty {
                try await repository.updateDecodedHistoricalRecords(updates)
                storedHistoricalRecordCount = try await repository.historicalRecordCount()
            }
            await refreshWhoopBandStateDiagnostics(deviceID: deviceID)
            if !updates.isEmpty {
                storageStatus = "Aggiornamento storico completato · \(updates.count) record R18/R26 riletti · frame raw e provenienza invariati. R26 resta solo diagnostico."
            }
        } catch {
            storageStatus = "Aggiornamento decodifica storico non riuscito: \(error.localizedDescription)"
        }
    }

    private func isOpaque(_ payload: Whoop5HistoricalRecordPayload) -> Bool {
        if case .opaque = payload { return true }
        return false
    }

    /// Processes a validated type-49 boundary and returns the original END token only
    /// after the matching chunk is durable in SQLite. A missing token or failed commit means no ACK.
    func ingestHistoricalMetadata(
        _ metadata: Whoop5HistoricalMetadata,
        deviceID: String,
        serviceUUID: String,
        characteristicUUID: String,
        receivedAt: Date = .now
    ) async -> Data? {
        let metadataFrame = RawBLEFrame(
            receivedAt: receivedAt, deviceID: deviceID,
            serviceUUID: serviceUUID, characteristicUUID: characteristicUUID,
            payload: Data(metadata.rawFrame), origin: .whoop
        )

        var accumulator = historicalSyncAccumulators[deviceID] ?? Whoop5HistoricalSyncAccumulator()
        switch metadata.kind {
        case .historyStart:
            accumulator.begin()
            historicalSyncAccumulators[deviceID] = accumulator
            queuePersistence(rawFrames: [metadataFrame])
            storageStatus = "Storico WHOOP iniziato · accumulo chunk attivo."
            return nil

        case .historyEnd:
            guard let chunk = accumulator.end(metadataFrame: metadata.rawFrame) else {
                queuePersistence(rawFrames: [metadataFrame])
                historicalSyncAccumulators[deviceID] = accumulator
                storageStatus = "HISTORY_END senza START valido: frame conservato, chunk non confermato."
                return nil
            }
            historicalSyncAccumulators[deviceID] = accumulator
            let records = chunk.records.map { staged in
                StoredWhoopHistoricalRecord(
                    deviceID: deviceID,
                    receivedAt: staged.receivedAt,
                    serviceUUID: staged.serviceUUID,
                    characteristicUUID: staged.characteristicUUID,
                    record: staged.record,
                    decoderVersion: decoderVersion(for: staged.record)
                )
            }

            guard let token = metadata.endAcknowledgementToken, token.count == 8 else {
                queuePersistence(rawFrames: [metadataFrame], historicalRecords: records)
                await flushPendingSave()
                storageStatus = "Chunk storico conservato senza ACK: HISTORY_END non contiene un token completo di 8 byte."
                return nil
            }

            // Drain earlier queued writes first. If anything remains queued after the flush,
            // do not advance the strap: its unacknowledged chunk is safe to replay.
            await flushPendingSave()
            guard pendingSnapshot == nil, pendingSamples.isEmpty,
                  pendingRawFrames.isEmpty, pendingHistoricalRecords.isEmpty else {
                queuePersistence(rawFrames: [metadataFrame], historicalRecords: records)
                await flushPendingSave()
                storageStatus = "ACK sospeso: una scrittura SQLite precedente non è stata finalizzata."
                return nil
            }
            guard let repository else {
                storageStatus = "ACK sospeso: database SQLite non disponibile."
                return nil
            }

            do {
                try await repository.commitHistoricalSyncBatch(
                    deviceID: deviceID,
                    historicalRecords: records,
                    rawFrames: [metadataFrame],
                    cursor: token
                )
                storedRawFrameCount = try await repository.rawFrameCount()
                storedHistoricalRecordCount = try await repository.historicalRecordCount()
                await refreshWhoopBandStateDiagnostics(deviceID: deviceID)
                storageStatus = "Chunk storico salvato atomicamente · \(records.count) record · token conservato · ACK autorizzato."
                return token
            } catch {
                // Keep the entire chunk and boundary locally, but do not acknowledge it.
                queuePersistence(rawFrames: [metadataFrame], historicalRecords: records)
                await flushPendingSave()
                storageStatus = "Commit del chunk fallito · nessun ACK inviato: \(error.localizedDescription)"
                return nil
            }

        case .historyComplete:
            accumulator.complete()
            historicalSyncAccumulators[deviceID] = accumulator
            queuePersistence(rawFrames: [metadataFrame])
            await flushPendingSave()
            storageStatus = "Trasferimento storico completato dal dispositivo."

        case .unknown:
            queuePersistence(rawFrames: [metadataFrame])
        }
        return nil
    }

    /// Compatibility entry point for callers that only have a spot HR value.
    /// A BPM-only value is deliberately not enough to create RR/HRV samples.
    func ingestLiveHeartRate(_ bpm: Int?) {
        guard let bpm, (25...240).contains(bpm) else { return }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        var snapshot: DailySnapshot
        if today.origin == .whoop, calendar.isDate(today.date, inSameDayAs: .now) {
            snapshot = today
        } else {
            snapshot = DailySnapshot(date: todayStart, origin: .whoop)
        }
        snapshot.latestHeartRateBPM = Double(bpm)
        commit(snapshot)
    }

    // MARK: - Local database

    private func restoreStoredData() async {
        guard let repository else {
            if storageStatus.hasPrefix("Preparazione") {
                storageStatus = "Database locale non disponibile."
            }
            return
        }

        do {
            let records = try await repository.allSnapshots().filter { $0.origin.isPersistableUserData }
            let sampleCount = try await repository.sampleCount(origin: .whoop)
            let rawCount = try await repository.rawFrameCount()
            let historicalCount = try await repository.historicalRecordCount()
            let historicalRecords = try await repository.historicalRecords(limit: 50_000)
            whoopBandStateDiagnostics = Whoop5BandStateAnalyzer.analyze(records: historicalRecords)
            whoopR18SensorDiagnostics = Whoop5R18SensorAnalyzer.analyze(records: historicalRecords)
            whoopR26OpticalDiagnostics = Whoop5R26OpticalAnalyzer.analyze(records: historicalRecords)
            let recentSamples = try await repository.latestSamples(limit: 5_000, origin: .whoop)
            recentRRIntervals = recentSamples.filter { $0.kind == .rrIntervalMilliseconds }
            rrSequenceTracker.restore(from: recentRRIntervals)
            updateShortTermHRV()
            storedSampleCount = sampleCount
            storedRawFrameCount = rawCount
            storedHistoricalRecordCount = historicalCount

            if !records.isEmpty {
                history = records
                if let todayRecord = records.last(where: { Calendar.current.isDate($0.date, inSameDayAs: .now) }) {
                    today = todayRecord
                } else if today.origin == .demo {
                    today = DailySnapshot(date: Calendar.current.startOfDay(for: .now), origin: .whoop)
                }
                baseline = BaselineCalculator.calculate(from: records, endingBefore: .now)
            }

            storageStatus = "SQLite pronto · \(records.count) giornate · \(sampleCount) campioni · \(rawCount) frame raw · \(historicalCount) record storici."
        } catch {
            storageStatus = "Errore lettura SQLite: \(error.localizedDescription)"
        }
    }

    private func refreshWhoopBandStateDiagnostics(deviceID: String? = nil) async {
        guard let repository else { return }
        do {
            let records = try await repository.historicalRecords(deviceID: deviceID, limit: 50_000)
            whoopBandStateDiagnostics = Whoop5BandStateAnalyzer.analyze(records: records)
            whoopR18SensorDiagnostics = Whoop5R18SensorAnalyzer.analyze(records: records)
            whoopR26OpticalDiagnostics = Whoop5R26OpticalAnalyzer.analyze(records: records)
        } catch {
            // Diagnostics must never interfere with a durable HISTORY_END commit or ACK.
            storageStatus = "Storico salvato; diagnostica band-state non aggiornata: \(error.localizedDescription)"
        }
    }

    private func commit(_ snapshot: DailySnapshot) {
        today = snapshot

        let calendar = Calendar.current
        let targetDay = calendar.startOfDay(for: snapshot.date)
        if snapshot.origin.isPersistableUserData {
            history.removeAll { !$0.origin.isPersistableUserData }
        }
        if let index = history.firstIndex(where: { calendar.startOfDay(for: $0.date) == targetDay }) {
            history[index] = snapshot
        } else {
            history.append(snapshot)
        }
        history.sort { $0.date < $1.date }
        baseline = BaselineCalculator.calculate(from: history, endingBefore: .now)

        guard snapshot.origin.isPersistableUserData else { return }
        queuePersistence(snapshot: snapshot)
    }

    private func queuePersistence(
        snapshot: DailySnapshot? = nil,
        samples: [PhysiologicalSample] = [],
        rawFrames: [RawBLEFrame] = [],
        historicalRecords: [StoredWhoopHistoricalRecord] = []
    ) {
        guard repository != nil else {
            storageStatus = "Dati acquisiti, ma database SQLite non disponibile."
            return
        }

        if let snapshot { pendingSnapshot = snapshot }
        pendingSamples.append(contentsOf: samples.filter { $0.origin.isPersistableUserData })
        pendingRawFrames.append(contentsOf: rawFrames.filter { $0.origin.isPersistableUserData })
        pendingHistoricalRecords.append(contentsOf: historicalRecords)
        // Keep the last durable SQLite result visible while new BLE events are coalesced.
        // The queue is flushed on a short timer; changing the status on every notification
        // made the UI flicker between "updated" and "queued" during normal live acquisition.
        guard persistenceTask == nil else { return }

        persistenceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.persistenceIntervalNanoseconds)
            } catch {
                return
            }
            guard let self else { return }
            self.persistenceTask = nil
            await self.flushPendingSave()
        }
    }

    /// Flushes the queued snapshot, decoded samples and original frames atomically.
    /// Called by the scene lifecycle and by the coalescing timer.
    func flushPendingSave() async {
        persistenceTask?.cancel()
        persistenceTask = nil

        guard pendingSnapshot != nil || !pendingSamples.isEmpty || !pendingRawFrames.isEmpty || !pendingHistoricalRecords.isEmpty else { return }
        guard let repository else {
            storageStatus = "Dati in coda, ma database SQLite non disponibile."
            return
        }

        let snapshot = pendingSnapshot
        let samples = pendingSamples
        let frames = pendingRawFrames
        let historicalRecords = pendingHistoricalRecords
        pendingSnapshot = nil
        pendingSamples.removeAll(keepingCapacity: true)
        pendingRawFrames.removeAll(keepingCapacity: true)
        pendingHistoricalRecords.removeAll(keepingCapacity: true)

        do {
            try await repository.recordBatch(
                snapshot: snapshot, samples: samples, rawFrames: frames,
                historicalRecords: historicalRecords
            )
            storedSampleCount = try await repository.sampleCount(origin: .whoop)
            storedRawFrameCount = try await repository.rawFrameCount()
            storedHistoricalRecordCount = try await repository.historicalRecordCount()
            storageStatus = "SQLite aggiornato · \(history.filter { $0.origin.isPersistableUserData }.count) giornate · \(storedSampleCount) campioni · \(storedRawFrameCount) frame raw · \(storedHistoricalRecordCount) storici."
        } catch {
            // Preserve the unsaved batch and retry on the next flush; newer snapshots win.
            if pendingSnapshot == nil { pendingSnapshot = snapshot }
            pendingSamples.insert(contentsOf: samples, at: 0)
            pendingRawFrames.insert(contentsOf: frames, at: 0)
            pendingHistoricalRecords.insert(contentsOf: historicalRecords, at: 0)
            storageStatus = "Errore salvataggio SQLite: \(error.localizedDescription) · dati mantenuti in coda."
        }
    }

    func refreshTrainingLoad(maximumHeartRateBPM: Int) async {
        guard (100...240).contains(maximumHeartRateBPM) else {
            trainingLoadAnalysis = nil
            trainingLoadStatus = "Inserisci una FC massima personale compresa tra 100 e 240 bpm."
            return
        }
        guard let repository else {
            trainingLoadAnalysis = nil
            trainingLoadStatus = "Database locale non disponibile."
            return
        }

        do {
            let now = Date.now
            let start = Calendar.current.startOfDay(for: now)
            let samples = try await repository.samples(
                kind: .heartRateBPM,
                from: start,
                to: now,
                origin: .whoop
            )
            trainingLoadAnalysis = TrainingLoadAnalyzer.analyze(
                samples: samples,
                maximumHeartRateBPM: Double(maximumHeartRateBPM)
            )
            if let result = trainingLoadAnalysis {
                trainingLoadStatus = "\(result.observedMinutes) minuti completi · \(result.samplesUsed) campioni HR validi · metodo Edwards."
            } else {
                trainingLoadStatus = "Dati HR insufficienti: servono minuti con almeno 45 secondi di campionamento e nessuna interruzione superiore a 5 secondi."
            }
        } catch {
            trainingLoadAnalysis = nil
            trainingLoadStatus = "Errore durante l'analisi del carico: \(error.localizedDescription)"
        }
    }

    /// Restores a validated JSON archive without overwriting existing day keys or UUID records.
    func importDataArchive(from url: URL) async {
        guard !isImportingArchive else { return }
        guard let repository else {
            archiveImportStatus = "Database locale non disponibile."
            return
        }

        isImportingArchive = true
        defer { isImportingArchive = false }

        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        archiveImportStatus = "Validazione archivio e finalizzazione delle scritture…"
        await flushPendingSave()

        do {
            let data = try Data(contentsOf: url)
            let archive = try VITALDataArchive.decodeJSON(data)
            let summary = try await repository.importArchive(archive)
            // Restore a backed-up personal setting only when there is no valid local
            // value. An archive must never silently replace a user's current preference.
            let currentMaximumHeartRate = UserDefaults.standard.integer(
                forKey: VITALPreferenceKeys.maximumHeartRateBPM
            )
            let restoredMaximumHeartRate = archive.userSettings?.maximumHeartRateToRestore(
                existingValue: currentMaximumHeartRate
            )
            if let restoredMaximumHeartRate {
                UserDefaults.standard.set(
                    restoredMaximumHeartRate,
                    forKey: VITALPreferenceKeys.maximumHeartRateBPM
                )
            }

            await restoreStoredData()

            let settingsMessage: String
            if let restoredMaximumHeartRate {
                settingsMessage = "FC massima personale ripristinata: \(restoredMaximumHeartRate) bpm"
            } else if (100...240).contains(currentMaximumHeartRate) {
                settingsMessage = "FC massima locale conservata"
            } else {
                settingsMessage = "nessuna FC massima valida da ripristinare"
            }
            archiveImportStatus = "Ripristino completato · \(summary.snapshotsAdded) giornate · \(summary.samplesAdded) campioni · \(summary.rawFramesAdded) frame · \(summary.historicalRecordsAdded) record storici nuovi · \(settingsMessage). I record già presenti non sono stati sovrascritti."
        } catch {
            archiveImportStatus = "Importazione non riuscita: \(error.localizedDescription)"
        }
    }

    private func updateShortTermHRV() {
        rrContinuityDiagnostics = RRIntervalContinuityAnalyzer.analyze(samples: recentRRIntervals)
        rrQualityAssessment = RRIntervalQualityAnalyzer.assess(samples: recentRRIntervals)
        if let result = HRVWindowAnalyzer.analyze(samples: recentRRIntervals) {
            shortTermHRV = result
            shortTermHRVStatus = "RMSSD breve su \(result.intervalCount) intervalli RR accettati. Non è HRV notturna."
        } else {
            shortTermHRV = nil
            shortTermHRVStatus = "Servono almeno 30 intervalli RR accettati e una sequenza sufficientemente continua negli ultimi 120 secondi."
        }

        if let result = HRVTimeDomainAnalyzer.analyze(samples: recentRRIntervals) {
            fiveMinuteHRV = result
            fiveMinuteHRVStatus = "Finestra \(Int(result.windowDurationSeconds.rounded())) s · \(result.intervalCount) RR accettati · qualità \(Int((result.acceptedFraction * 100).rounded()))% · \(result.rejectedIntervalCount) scartati."
        } else {
            fiveMinuteHRV = nil
            fiveMinuteHRVStatus = "Servono ≥100 RR accettati, ≥80 coppie valide, ≥240 s di copertura, gap massimo 5 s e almeno 80% di RR accettati."
        }
    }

    /// Exports complete CRC-validated WHOOP history/protocol frames (types 47, 49 and 56).
    /// Type-40 live HR/RR frames and decoded physiological samples are excluded.
    func prepareWhoopProtocolCaptureExport(
        deviceID: String,
        modelNumber: String?,
        hardwareRevision: String?,
        firmwareRevision: String?
    ) async {
        guard !isPreparingProtocolCapture else { return }
        guard let repository else {
            protocolCaptureStatus = "Database locale non disponibile."
            return
        }
        let normalizedDeviceID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedDeviceID.isEmpty else {
            protocolCaptureStatus = "Dispositivo non valido: riconnetti il WHOOP."
            return
        }

        isPreparingProtocolCapture = true
        defer { isPreparingProtocolCapture = false }
        protocolCaptureStatus = "Finalizzazione delle notifiche e ricostruzione dei frame…"
        await flushPendingSave()

        do {
            let notifications = try await repository.rawFrames(
                limit: 50_000, origin: .whoop, deviceID: normalizedDeviceID
            )
            let result = WhoopProtocolCaptureBuilder.build(
                rawNotifications: notifications,
                deviceID: normalizedDeviceID,
                modelNumber: modelNumber,
                hardwareRevision: hardwareRevision,
                firmwareRevision: firmwareRevision,
                appVersion: Self.archiveAppVersion
            )
            guard !result.archive.frames.isEmpty else {
                protocolCaptureExportURL = nil
                protocolCaptureStatus = "Nessun frame storico/protocollare completo trovato. La cattura viene creata solo dopo aver ricevuto notifiche WHOOP valide."
                return
            }

            let data = try result.archive.jsonData()
            let filename = "VITAL-WHOOP-protocol-capture-\(Int(Date.now.timeIntervalSince1970)).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)
            protocolCaptureExportURL = url
            let summary = result.archive.summary
            protocolCaptureStatus = "Cattura pronta · \(summary.includedFrames) frame type 47/49/56 · \(summary.realtimeFramesExcluded) frame HR/RR type 40 esclusi · \(summary.invalidFrames) frame non validi · \(summary.truncatedFrames) oltre il limite esclusi."
        } catch {
            protocolCaptureExportURL = nil
            protocolCaptureStatus = "Esportazione diagnostica non riuscita: \(error.localizedDescription)"
        }
    }

    /// Flushes pending writes and creates a portable JSON archive in the temporary
    /// directory. The archive includes snapshots, decoded samples and original BLE
    /// payloads; sample/frame counts are capped at 50,000 per table for one export.
    func prepareDataExport() async {
        guard !isPreparingExport else { return }
        guard let repository else {
            exportStatus = "Database locale non disponibile."
            return
        }

        isPreparingExport = true
        defer { isPreparingExport = false }
        exportStatus = "Finalizzazione delle scritture e preparazione archivio…"
        await flushPendingSave()

        do {
            let snapshots = try await repository.allSnapshots()
                .filter { $0.origin.isPersistableUserData }
            let samples = try await repository.latestSamples(limit: 50_000)
                .filter { $0.origin.isPersistableUserData }
            let frames = try await repository.rawFrames(limit: 50_000)
                .filter { $0.origin.isPersistableUserData }
            let historicalRecords = try await repository.historicalRecords(limit: 50_000)

            let maximumHeartRate = UserDefaults.standard.integer(
                forKey: VITALPreferenceKeys.maximumHeartRateBPM
            )
            let userSettings = (100...240).contains(maximumHeartRate)
                ? VITALUserSettings(maximumHeartRateBPM: maximumHeartRate)
                : nil

            let archive = VITALDataArchive(
                appVersion: Self.archiveAppVersion,
                snapshots: snapshots,
                samples: samples,
                rawFrames: frames,
                historicalRecords: historicalRecords,
                userSettings: userSettings
            )
            let data = try archive.jsonData()
            let filename = "VITAL-export-\(Int(Date.now.timeIntervalSince1970)).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)

            dataExportURL = url
            exportStatus = "Archivio pronto · \(snapshots.count) giornate · \(samples.count) campioni · \(frames.count) frame raw · \(historicalRecords.count) record storici."
        } catch {
            dataExportURL = nil
            exportStatus = "Esportazione non riuscita: \(error.localizedDescription)"
        }
    }

    // MARK: - Isolated simulator

    func startSimulator() {
        guard simulatorTask == nil else { return }
        simulatorIsRunning = true
        simulatorPacketCount = 0
        simulatorTask = Task { [weak self] in
            var sequence = 0
            while !Task.isCancelled {
                guard let self else { break }
                self.simulatedBatch = PhysiologicalSampleSimulator.makeBatch(sequence: sequence)
                self.simulatorPacketCount += 1
                sequence += 1
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    break
                }
            }
            guard let self else { return }
            self.simulatorTask = nil
            self.simulatorIsRunning = false
        }
    }

    func stopSimulator() {
        simulatorTask?.cancel()
        simulatorTask = nil
        simulatorIsRunning = false
    }
}
