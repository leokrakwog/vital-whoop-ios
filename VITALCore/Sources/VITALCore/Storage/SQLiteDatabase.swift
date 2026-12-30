import Foundation
import CSQLite

public enum VITALStorageError: Error, LocalizedError, Equatable {
    case openFailed(String)
    case statementPreparationFailed(String)
    case executionFailed(String)
    case decodingFailed(String)
    case invalidValue(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "Impossibile aprire il database: \(message)"
        case .statementPreparationFailed(let message): return "Impossibile preparare la query SQLite: \(message)"
        case .executionFailed(let message): return "Errore SQLite: \(message)"
        case .decodingFailed(let message): return "Impossibile decodificare il record: \(message)"
        case .invalidValue(let message): return "Valore non valido: \(message)"
        }
    }
}

private enum SQLiteValue {
    case text(String?)
    case integer(Int64)
    case real(Double)
    case blob(Data?)
    case null
}

/// Small SQLite wrapper. It is intentionally internal and is only accessed through
/// the actor-isolated DailySnapshotRepository.
final class SQLiteDatabase {
    private var handle: OpaquePointer?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directoryURL: URL) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let databaseURL = directoryURL.appendingPathComponent("vital.sqlite", isDirectory: false)
        let result = sqlite3_open_v2(
            databaseURL.path,
            &handle,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard result == SQLITE_OK, handle != nil else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "codice \(result)"
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw VITALStorageError.openFailed(message)
        }

        sqlite3_busy_timeout(handle, 5_000)
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        try execute("PRAGMA foreign_keys = ON")
        try execute("PRAGMA journal_mode = WAL")
        try execute("PRAGMA synchronous = NORMAL")
        try migrateSchema()
        try migrateLegacyJSONIfPresent(in: directoryURL)
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    // MARK: - Public operations used by repository

    func upsert(_ snapshot: DailySnapshot, dayKey: String) throws {
        let payload = try encoder.encode(snapshot)
        guard let json = String(data: payload, encoding: .utf8) else {
            throw VITALStorageError.invalidValue("JSON snapshot non UTF-8")
        }
        try execute(
            """
            INSERT INTO daily_snapshots(day_key, timestamp, payload, origin, updated_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(day_key) DO UPDATE SET
                timestamp = excluded.timestamp,
                payload = excluded.payload,
                origin = excluded.origin,
                updated_at = excluded.updated_at
            """,
            bindings: [
                .text(dayKey), .real(snapshot.date.timeIntervalSince1970), .text(json),
                .text(snapshot.origin.rawValue), .real(Date().timeIntervalSince1970)
            ]
        )
    }

    func allSnapshots() throws -> [DailySnapshot] {
        try query("SELECT payload FROM daily_snapshots ORDER BY timestamp ASC") { statement in
            guard let text = sqlite3_column_text(statement, 0) else {
                throw VITALStorageError.decodingFailed("payload snapshot mancante")
            }
            let data = Data(String(cString: text).utf8)
            return try decoder.decode(DailySnapshot.self, from: data)
        }
    }

    func save(samples: [PhysiologicalSample]) throws {
        guard !samples.isEmpty else { return }
        try transaction { try insert(samples: samples) }
    }

    func save(rawFrames: [RawBLEFrame]) throws {
        guard !rawFrames.isEmpty else { return }
        try transaction { try insert(rawFrames: rawFrames) }
    }

    /// Commits a snapshot, decoded scalar observations and their original BLE frames
    /// in one SQLite transaction so a crash cannot leave a partially ingested batch.
    func recordBatch(
        snapshot: DailySnapshot?,
        dayKey: String?,
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame],
        historicalRecords: [StoredWhoopHistoricalRecord] = []
    ) throws {
        guard snapshot != nil || !samples.isEmpty || !rawFrames.isEmpty || !historicalRecords.isEmpty else { return }
        try transaction {
            if let snapshot, let dayKey { try upsert(snapshot, dayKey: dayKey) }
            try insert(samples: samples)
            try insert(rawFrames: rawFrames)
            try insert(historicalRecords: historicalRecords)
        }
    }

    /// Stores one historical chunk and advances its opaque checkpoint in the same
    /// transaction. The caller must only invoke this after validating the protocol's
    /// chunk-completion boundary; a failed insert leaves the previous cursor untouched.
    func commitSyncBatch(
        deviceID: String,
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame],
        historicalRecords: [StoredWhoopHistoricalRecord] = [],
        cursor: Data,
        committedAt: Date
    ) throws {
        let normalizedDeviceID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedDeviceID.isEmpty else {
            throw VITALStorageError.invalidValue("ID dispositivo vuoto")
        }

        let deviceSamples = samples.filter {
            $0.origin == .whoop && $0.value.isFinite && $0.deviceID == normalizedDeviceID
        }
        let deviceFrames = rawFrames.filter {
            $0.origin == .whoop && $0.deviceID == normalizedDeviceID
        }
        let deviceHistoricalRecords = historicalRecords.filter { $0.deviceID == normalizedDeviceID }
        let encodedCursor = cursor.base64EncodedString()

        try transaction {
            try insert(samples: deviceSamples)
            try insert(rawFrames: deviceFrames)
            try insert(historicalRecords: deviceHistoricalRecords)
            try execute(
                """
                INSERT INTO device_sync_state(device_id, last_seen_at, last_sync_at, cursor, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(device_id) DO UPDATE SET
                    last_seen_at = excluded.last_seen_at,
                    last_sync_at = excluded.last_sync_at,
                    cursor = excluded.cursor,
                    updated_at = excluded.updated_at
                """,
                bindings: [
                    .text(normalizedDeviceID),
                    .real(committedAt.timeIntervalSince1970),
                    .real(committedAt.timeIntervalSince1970),
                    .text(encodedCursor),
                    .real(committedAt.timeIntervalSince1970)
                ]
            )
        }
    }

    func deviceSyncState(deviceID: String) throws -> DeviceSyncState? {
        let rows: [DeviceSyncState] = try query(
            """
            SELECT device_id, last_seen_at, last_sync_at, cursor, updated_at
            FROM device_sync_state WHERE device_id = ?
            LIMIT 1
            """,
            bindings: [.text(deviceID)]
        ) { statement in
            guard let storedDeviceID = sqliteText(statement, 0) else {
                throw VITALStorageError.decodingFailed("ID dispositivo sync mancante")
            }
            let lastSeen = sqlite3_column_type(statement, 1) == SQLITE_NULL
                ? nil : Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
            let lastSync = sqlite3_column_type(statement, 2) == SQLITE_NULL
                ? nil : Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
            let encodedCursor = sqliteText(statement, 3)
            let cursor = encodedCursor.flatMap { Data(base64Encoded: $0) }
            guard encodedCursor == nil || cursor != nil else {
                throw VITALStorageError.decodingFailed("cursor dispositivo non valido")
            }
            return DeviceSyncState(
                deviceID: storedDeviceID,
                lastSeenAt: lastSeen,
                lastSyncAt: lastSync,
                cursor: cursor,
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4))
            )
        }
        return rows.first
    }

    private func insert(samples: [PhysiologicalSample]) throws {
        for sample in samples where sample.origin.isPersistableUserData && sample.value.isFinite {
            try execute(
                """
                INSERT OR IGNORE INTO physiological_samples(
                    id, timestamp, kind, value, unit, origin, quality,
                    device_id, source_frame_id, sequence_index
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                bindings: [
                    .text(sample.id.uuidString),
                    .real(sample.timestamp.timeIntervalSince1970),
                    .text(sample.kind.rawValue),
                    .real(sample.value),
                    .text(sample.unit),
                    .text(sample.origin.rawValue),
                    .text(sample.quality.rawValue),
                    .text(sample.deviceID),
                    .text(sample.sourceFrameID?.uuidString),
                    sample.sequenceIndex.map { .integer(Int64($0)) } ?? .null
                ]
            )
        }
    }

    private func insert(rawFrames: [RawBLEFrame]) throws {
        for frame in rawFrames where frame.origin.isPersistableUserData {
            try execute(
                """
                INSERT OR IGNORE INTO raw_ble_frames(
                    id, received_at, device_id, service_uuid, characteristic_uuid, payload, origin
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                bindings: [
                    .text(frame.id.uuidString),
                    .real(frame.receivedAt.timeIntervalSince1970),
                    .text(frame.deviceID),
                    .text(frame.serviceUUID),
                    .text(frame.characteristicUUID),
                    .blob(frame.payload),
                    .text(frame.origin.rawValue)
                ]
            )
        }
    }

    private func insert(historicalRecords: [StoredWhoopHistoricalRecord]) throws {
        for record in historicalRecords {
            let normalizedDeviceID = record.deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedDeviceID.isEmpty else {
                throw VITALStorageError.invalidValue("ID dispositivo storico vuoto")
            }
            guard !record.rawFrame.isEmpty else {
                throw VITALStorageError.invalidValue("frame storico vuoto")
            }
            let payloadData = try encoder.encode(record.payload)
            guard let payloadJSON = String(data: payloadData, encoding: .utf8) else {
                throw VITALStorageError.invalidValue("payload storico non UTF-8")
            }
            try execute(
                """
                INSERT OR IGNORE INTO historical_records(
                    id, device_id, layout, marker, record_index, timestamp_seconds,
                    received_at, service_uuid, characteristic_uuid, raw_frame,
                    decoded_payload, decoder_version
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                bindings: [
                    .text(record.id.uuidString), .text(normalizedDeviceID),
                    .integer(Int64(record.layout)),
                    record.header.map { .integer(Int64($0.marker)) } ?? .null,
                    record.recordIndex.map { .integer(Int64($0)) } ?? .null,
                    record.timestampSeconds.map { .integer(Int64($0)) } ?? .null,
                    .real(record.receivedAt.timeIntervalSince1970),
                    .text(record.serviceUUID), .text(record.characteristicUUID),
                    .blob(record.rawFrame), .text(payloadJSON),
                    .integer(Int64(record.decoderVersion))
                ]
            )
        }
    }

    func save(historicalRecords: [StoredWhoopHistoricalRecord]) throws {
        guard !historicalRecords.isEmpty else { return }
        try transaction { try insert(historicalRecords: historicalRecords) }
    }

    /// Updates only the decoded interpretation of already-stored frames.
    /// The original frame bytes, record ID, device, channel and receive timestamp are immutable.
    func updateDecodedHistoricalRecords(_ records: [StoredWhoopHistoricalRecord]) throws {
        guard !records.isEmpty else { return }
        try transaction {
            for record in records {
                guard !record.rawFrame.isEmpty else {
                    throw VITALStorageError.invalidValue("frame storico vuoto")
                }
                let payloadData = try encoder.encode(record.payload)
                guard let payloadJSON = String(data: payloadData, encoding: .utf8) else {
                    throw VITALStorageError.invalidValue("payload storico non UTF-8")
                }
                try execute(
                    """
                    UPDATE historical_records
                    SET layout = ?, marker = ?, record_index = ?, timestamp_seconds = ?,
                        decoded_payload = ?, decoder_version = ?
                    WHERE id = ? AND device_id = ? AND characteristic_uuid = ? AND raw_frame = ?
                    """,
                    bindings: [
                        .integer(Int64(record.layout)),
                        record.header.map { .integer(Int64($0.marker)) } ?? .null,
                        record.recordIndex.map { .integer(Int64($0)) } ?? .null,
                        record.timestampSeconds.map { .integer(Int64($0)) } ?? .null,
                        .text(payloadJSON),
                        .integer(Int64(record.decoderVersion)),
                        .text(record.id.uuidString),
                        .text(record.deviceID),
                        .text(record.characteristicUUID),
                        .blob(record.rawFrame)
                    ]
                )
            }
        }
    }

    func historicalRecordCount(deviceID: String? = nil) throws -> Int {
        let rows: [Int] = try query(
            deviceID == nil
                ? "SELECT COUNT(*) FROM historical_records"
                : "SELECT COUNT(*) FROM historical_records WHERE device_id = ?",
            bindings: deviceID.map { [.text($0)] } ?? []
        ) { Int(sqlite3_column_int64($0, 0)) }
        return rows.first ?? 0
    }

    func historicalRecords(deviceID: String?, from start: Date?, to end: Date?, limit: Int) throws -> [StoredWhoopHistoricalRecord] {
        let safeLimit = max(1, min(limit, 50_000))
        var clauses: [String] = []
        var bindings: [SQLiteValue] = []
        if let deviceID {
            clauses.append("device_id = ?")
            bindings.append(.text(deviceID))
        }
        if let start {
            clauses.append("COALESCE(timestamp_seconds, received_at) >= ?")
            bindings.append(.real(start.timeIntervalSince1970))
        }
        if let end {
            clauses.append("COALESCE(timestamp_seconds, received_at) <= ?")
            bindings.append(.real(end.timeIntervalSince1970))
        }
        bindings.append(.integer(Int64(safeLimit)))
        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        return try query(
            """
            SELECT id, device_id, layout, marker, record_index, timestamp_seconds,
                   received_at, service_uuid, characteristic_uuid, raw_frame,
                   decoded_payload, decoder_version
            FROM historical_records \(whereClause)
            ORDER BY COALESCE(timestamp_seconds, received_at) ASC, received_at ASC, rowid ASC
            LIMIT ?
            """,
            bindings: bindings,
            mapHistoricalRecord
        )
    }

    private func mapHistoricalRecord(_ statement: OpaquePointer) throws -> StoredWhoopHistoricalRecord {
        guard
            let idText = sqliteText(statement, 0), let id = UUID(uuidString: idText),
            let deviceID = sqliteText(statement, 1),
            let serviceUUID = sqliteText(statement, 7),
            let characteristicUUID = sqliteText(statement, 8),
            let payloadJSON = sqliteText(statement, 10)
        else {
            throw VITALStorageError.decodingFailed("record storico SQLite non valido")
        }
        let layoutValue = sqlite3_column_int64(statement, 2)
        guard (0...255).contains(layoutValue) else {
            throw VITALStorageError.decodingFailed("layout storico fuori range")
        }
        let marker = sqlite3_column_type(statement, 3) == SQLITE_NULL
            ? nil : UInt8(sqlite3_column_int64(statement, 3))
        let recordIndex = sqlite3_column_type(statement, 4) == SQLITE_NULL
            ? nil : UInt32(sqlite3_column_int64(statement, 4))
        let timestampSeconds = sqlite3_column_type(statement, 5) == SQLITE_NULL
            ? nil : UInt32(sqlite3_column_int64(statement, 5))
        let header: Whoop5HistoricalRecordHeader?
        if let marker, let recordIndex, let timestampSeconds {
            header = Whoop5HistoricalRecordHeader(
                layout: UInt8(layoutValue), marker: marker,
                recordIndex: recordIndex, timestampSeconds: timestampSeconds
            )
        } else {
            header = nil
        }
        let payload = try decoder.decode(Whoop5HistoricalRecordPayload.self, from: Data(payloadJSON.utf8))
        let byteCount = Int(sqlite3_column_bytes(statement, 9))
        let rawFrame: Data
        if byteCount > 0, let blob = sqlite3_column_blob(statement, 9) {
            rawFrame = Data(bytes: blob, count: byteCount)
        } else {
            rawFrame = Data()
        }
        return StoredWhoopHistoricalRecord(
            id: id, deviceID: deviceID, layout: UInt8(layoutValue),
            header: header, payload: payload,
            receivedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 6)),
            serviceUUID: serviceUUID, characteristicUUID: characteristicUUID,
            rawFrame: rawFrame, decoderVersion: Int(sqlite3_column_int64(statement, 11))
        )
    }

    /// Imports a portable archive in one transaction. Existing day keys and UUID-backed
    /// sample/frame rows are never overwritten; duplicate rows are ignored.
    func importArchive(
        _ archive: VITALDataArchive,
        calendar: Calendar
    ) throws -> VITALArchiveImportSummary {
        try archive.validateForImport()
        let snapshots = archive.snapshots.filter { $0.origin.isPersistableUserData }
        let samples = archive.samples.filter { $0.origin.isPersistableUserData && $0.value.isFinite }
        let frames = archive.rawFrames.filter { $0.origin.isPersistableUserData }

        var snapshotsAdded = 0
        var samplesAdded = 0
        var framesAdded = 0
        var historicalRecordsAdded = 0

        try transaction {
            let existingSnapshotCount = try query("SELECT COUNT(*) FROM daily_snapshots") {
                Int(sqlite3_column_int64($0, 0))
            }.first ?? 0
            let existingSampleCount = try sampleCount()
            let existingFrameCount = try rawFrameCount()
            let existingHistoricalRecordCount = try historicalRecordCount()

            for snapshot in snapshots {
                let payload = try encoder.encode(snapshot)
                guard let json = String(data: payload, encoding: .utf8) else {
                    throw VITALStorageError.invalidValue("JSON archivio non UTF-8")
                }
                let dayKey = Self.dayKey(for: snapshot.date, calendar: calendar)
                try execute(
                    """
                    INSERT OR IGNORE INTO daily_snapshots(day_key, timestamp, payload, origin, updated_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    bindings: [
                        .text(dayKey),
                        .real(snapshot.date.timeIntervalSince1970),
                        .text(json),
                        .text(snapshot.origin.rawValue),
                        .real(Date().timeIntervalSince1970)
                    ]
                )
            }

            try insert(samples: samples)
            try insert(rawFrames: frames)
            try insert(historicalRecords: archive.historicalRecords)

            let newSnapshotCount = try query("SELECT COUNT(*) FROM daily_snapshots") {
                Int(sqlite3_column_int64($0, 0))
            }.first ?? existingSnapshotCount
            let newSampleCount = try sampleCount()
            let newFrameCount = try rawFrameCount()
            let newHistoricalRecordCount = try historicalRecordCount()

            snapshotsAdded = max(0, newSnapshotCount - existingSnapshotCount)
            samplesAdded = max(0, newSampleCount - existingSampleCount)
            framesAdded = max(0, newFrameCount - existingFrameCount)
            historicalRecordsAdded = max(0, newHistoricalRecordCount - existingHistoricalRecordCount)
        }

        return VITALArchiveImportSummary(
            snapshotsAdded: snapshotsAdded,
            samplesAdded: samplesAdded,
            rawFramesAdded: framesAdded,
            historicalRecordsAdded: historicalRecordsAdded
        )
    }

    func sampleCount(origin: DataOrigin? = nil) throws -> Int {
        let rows: [Int] = try query(
            origin == nil
                ? "SELECT COUNT(*) FROM physiological_samples"
                : "SELECT COUNT(*) FROM physiological_samples WHERE origin = ?",
            bindings: origin.map { [.text($0.rawValue)] } ?? []
        ) { Int(sqlite3_column_int64($0, 0)) }
        return rows.first ?? 0
    }

    func rawFrameCount() throws -> Int {
        let rows: [Int] = try query("SELECT COUNT(*) FROM raw_ble_frames") {
            Int(sqlite3_column_int64($0, 0))
        }
        return rows.first ?? 0
    }

    func rawFrames(from start: Date?, to end: Date?, limit: Int, origin: DataOrigin?, deviceID: String? = nil) throws -> [RawBLEFrame] {
        let safeLimit = max(1, min(limit, 50_000))
        var clauses: [String] = []
        var bindings: [SQLiteValue] = []
        if let start {
            clauses.append("received_at >= ?")
            bindings.append(.real(start.timeIntervalSince1970))
        }
        if let end {
            clauses.append("received_at <= ?")
            bindings.append(.real(end.timeIntervalSince1970))
        }
        if let origin {
            clauses.append("origin = ?")
            bindings.append(.text(origin.rawValue))
        }
        if let deviceID {
            clauses.append("device_id = ?")
            bindings.append(.text(deviceID))
        }
        bindings.append(.integer(Int64(safeLimit)))
        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let sql = """
            SELECT id, received_at, device_id, service_uuid, characteristic_uuid, payload, origin
            FROM raw_ble_frames \(whereClause)
            ORDER BY received_at ASC, rowid ASC LIMIT ?
            """
        return try query(sql, bindings: bindings) { statement in
            guard
                let idString = sqliteText(statement, 0), let id = UUID(uuidString: idString),
                let serviceUUID = sqliteText(statement, 3),
                let characteristicUUID = sqliteText(statement, 4),
                let originString = sqliteText(statement, 6), let origin = DataOrigin(rawValue: originString)
            else {
                throw VITALStorageError.decodingFailed("frame BLE SQLite non valido")
            }
            let byteCount = Int(sqlite3_column_bytes(statement, 5))
            let payload: Data
            if byteCount > 0, let blob = sqlite3_column_blob(statement, 5) {
                payload = Data(bytes: blob, count: byteCount)
            } else {
                payload = Data()
            }
            return RawBLEFrame(
                id: id,
                receivedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                deviceID: sqliteText(statement, 2),
                serviceUUID: serviceUUID,
                characteristicUUID: characteristicUUID,
                payload: payload,
                origin: origin
            )
        }
    }

    func latestSamples(limit: Int, origin: DataOrigin? = nil) throws -> [PhysiologicalSample] {
        let safeLimit = max(1, min(limit, 10_000))
        let sql: String
        let bindings: [SQLiteValue]
        if let origin {
            sql = """
                SELECT id, timestamp, kind, value, unit, origin, quality, device_id,
                       source_frame_id, sequence_index
                FROM physiological_samples WHERE origin = ?
                ORDER BY timestamp DESC, rowid DESC LIMIT ?
                """
            bindings = [.text(origin.rawValue), .integer(Int64(safeLimit))]
        } else {
            sql = """
                SELECT id, timestamp, kind, value, unit, origin, quality, device_id,
                       source_frame_id, sequence_index
                FROM physiological_samples ORDER BY timestamp DESC, rowid DESC LIMIT ?
                """
            bindings = [.integer(Int64(safeLimit))]
        }
        return try query(sql, bindings: bindings, mapSample)
    }

    func samples(
        kind: PhysiologicalSampleKind,
        from start: Date,
        to end: Date,
        origin: DataOrigin? = nil
    ) throws -> [PhysiologicalSample] {
        let sql: String
        let bindings: [SQLiteValue]
        if let origin {
            sql = """
                SELECT id, timestamp, kind, value, unit, origin, quality, device_id,
                       source_frame_id, sequence_index
                FROM physiological_samples
                WHERE kind = ? AND timestamp >= ? AND timestamp <= ? AND origin = ?
                ORDER BY timestamp ASC, sequence_index ASC
                """
            bindings = [.text(kind.rawValue), .real(start.timeIntervalSince1970), .real(end.timeIntervalSince1970), .text(origin.rawValue)]
        } else {
            sql = """
                SELECT id, timestamp, kind, value, unit, origin, quality, device_id,
                       source_frame_id, sequence_index
                FROM physiological_samples
                WHERE kind = ? AND timestamp >= ? AND timestamp <= ?
                ORDER BY timestamp ASC, sequence_index ASC
                """
            bindings = [.text(kind.rawValue), .real(start.timeIntervalSince1970), .real(end.timeIntervalSince1970)]
        }
        return try query(sql, bindings: bindings, mapSample)
    }

    func deleteAll() throws {
        try transaction {
            try execute("DELETE FROM daily_snapshots")
            try execute("DELETE FROM physiological_samples")
            try execute("DELETE FROM raw_ble_frames")
            try execute("DELETE FROM historical_records")
            try execute("DELETE FROM device_sync_state")
        }
    }

    // MARK: - Schema migrations

    private func migrateSchema() throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY NOT NULL,
                name TEXT NOT NULL,
                applied_at REAL NOT NULL
            )
            """)
        let currentRows: [Int] = try query("SELECT COALESCE(MAX(version), 0) FROM schema_migrations") {
            Int(sqlite3_column_int64($0, 0))
        }
        var version = currentRows.first ?? 0

        if version < 1 {
            try transaction {
                try execute("""
                    CREATE TABLE daily_snapshots (
                        day_key TEXT PRIMARY KEY NOT NULL,
                        timestamp REAL NOT NULL,
                        payload TEXT NOT NULL,
                        origin TEXT NOT NULL,
                        updated_at REAL NOT NULL
                    )
                    """)
                try execute("""
                    CREATE TABLE physiological_samples (
                        id TEXT PRIMARY KEY NOT NULL,
                        timestamp REAL NOT NULL,
                        kind TEXT NOT NULL,
                        value REAL NOT NULL,
                        unit TEXT NOT NULL,
                        origin TEXT NOT NULL,
                        quality TEXT NOT NULL,
                        device_id TEXT,
                        source_frame_id TEXT,
                        sequence_index INTEGER
                    )
                    """)
                try execute("""
                    CREATE TABLE raw_ble_frames (
                        id TEXT PRIMARY KEY NOT NULL,
                        received_at REAL NOT NULL,
                        device_id TEXT,
                        service_uuid TEXT NOT NULL,
                        characteristic_uuid TEXT NOT NULL,
                        payload BLOB NOT NULL,
                        origin TEXT NOT NULL
                    )
                    """)
                try execute("CREATE INDEX idx_samples_kind_timestamp ON physiological_samples(kind, timestamp)")
                try execute("CREATE INDEX idx_samples_origin_timestamp ON physiological_samples(origin, timestamp)")
                try execute("CREATE INDEX idx_raw_frames_received_at ON raw_ble_frames(received_at)")
                try recordMigration(version: 1, name: "initial_samples_and_snapshots")
            }
            version = 1
        }

        if version < 2 {
            try transaction {
                try execute("""
                    CREATE TABLE device_sync_state (
                        device_id TEXT PRIMARY KEY NOT NULL,
                        last_seen_at REAL,
                        last_sync_at REAL,
                        cursor TEXT,
                        updated_at REAL NOT NULL
                    )
                    """)
                try recordMigration(version: 2, name: "device_sync_state")
            }
            version = 2
        }

        if version < 3 {
            try transaction {
                try execute("""
                    CREATE TABLE historical_records (
                        id TEXT PRIMARY KEY NOT NULL,
                        device_id TEXT NOT NULL,
                        layout INTEGER NOT NULL,
                        marker INTEGER,
                        record_index INTEGER,
                        timestamp_seconds INTEGER,
                        received_at REAL NOT NULL,
                        service_uuid TEXT NOT NULL,
                        characteristic_uuid TEXT NOT NULL,
                        raw_frame BLOB NOT NULL,
                        decoded_payload TEXT NOT NULL,
                        decoder_version INTEGER NOT NULL,
                        UNIQUE(device_id, characteristic_uuid, raw_frame)
                    )
                    """)
                try execute("CREATE INDEX idx_historical_records_device_time ON historical_records(device_id, timestamp_seconds)")
                try execute("CREATE INDEX idx_historical_records_received_at ON historical_records(received_at)")
                try recordMigration(version: 3, name: "whoop_historical_records")
            }
            version = 3
        }
    }

    private func recordMigration(version: Int, name: String) throws {
        try execute(
            "INSERT INTO schema_migrations(version, name, applied_at) VALUES (?, ?, ?)",
            bindings: [.integer(Int64(version)), .text(name), .real(Date().timeIntervalSince1970)]
        )
    }

    private func migrateLegacyJSONIfPresent(in directoryURL: URL) throws {
        let legacyURL = directoryURL.appendingPathComponent("daily-snapshots.json")
        let migratedURL = directoryURL.appendingPathComponent("daily-snapshots.json.migrated")
        guard FileManager.default.fileExists(atPath: legacyURL.path) else { return }

        let existing: [Int] = try query("SELECT COUNT(*) FROM daily_snapshots") {
            Int(sqlite3_column_int64($0, 0))
        }
        if (existing.first ?? 0) == 0 {
            let data = try Data(contentsOf: legacyURL)
            let legacyDecoder = JSONDecoder()
            legacyDecoder.dateDecodingStrategy = .iso8601
            let snapshots = try legacyDecoder.decode([DailySnapshot].self, from: data)
            try transaction {
                for snapshot in snapshots where snapshot.origin.isPersistableUserData {
                    try upsert(snapshot, dayKey: Self.dayKey(for: snapshot.date, calendar: .current))
                }
            }
        }

        if !FileManager.default.fileExists(atPath: migratedURL.path) {
            try FileManager.default.moveItem(at: legacyURL, to: migratedURL)
        }
    }

    // MARK: - SQLite primitives

    private func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        try withStatement(sql) { statement in
            try bind(bindings, to: statement)
            var result = sqlite3_step(statement)
            // Some pragmas (for example journal_mode) yield a row before SQLITE_DONE.
            while result == SQLITE_ROW { result = sqlite3_step(statement) }
            guard result == SQLITE_DONE else { throw makeExecutionError(result) }
        }
    }

    private func query<T>(
        _ sql: String,
        bindings: [SQLiteValue] = [],
        _ transform: (OpaquePointer) throws -> T
    ) throws -> [T] {
        try withStatement(sql) { statement in
            try bind(bindings, to: statement)
            var values: [T] = []
            while true {
                let result = sqlite3_step(statement)
                if result == SQLITE_DONE { break }
                guard result == SQLITE_ROW else { throw makeExecutionError(result) }
                values.append(try transform(statement))
            }
            return values
        }
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        guard let handle else { throw VITALStorageError.openFailed("database chiuso") }
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard result == SQLITE_OK, let statement else {
            throw VITALStorageError.statementPreparationFailed(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private func bind(_ values: [SQLiteValue], to statement: OpaquePointer) throws {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch value {
            case .text(let string):
                if let string {
                    result = string.withCString { sqlite3_bind_text(statement, index, $0, -1, Self.sqliteTransient) }
                } else {
                    result = sqlite3_bind_null(statement, index)
                }
            case .integer(let integer):
                result = sqlite3_bind_int64(statement, index, integer)
            case .real(let double):
                result = sqlite3_bind_double(statement, index, double)
            case .blob(let data):
                if let data {
                    result = data.withUnsafeBytes { bytes in
                        sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), Self.sqliteTransient)
                    }
                } else {
                    result = sqlite3_bind_null(statement, index)
                }
            case .null:
                result = sqlite3_bind_null(statement, index)
            }
            guard result == SQLITE_OK else { throw makeExecutionError(result) }
        }
    }

    private func transaction(_ work: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try work()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func makeExecutionError(_ code: Int32) -> VITALStorageError {
        let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "codice \(code)"
        return .executionFailed(message)
    }

    private func mapSample(_ statement: OpaquePointer) throws -> PhysiologicalSample {
        guard
            let idString = sqliteText(statement, 0), let id = UUID(uuidString: idString),
            let kindString = sqliteText(statement, 2), let kind = PhysiologicalSampleKind(rawValue: kindString),
            let unit = sqliteText(statement, 4),
            let originString = sqliteText(statement, 5), let origin = DataOrigin(rawValue: originString),
            let qualityString = sqliteText(statement, 6), let quality = SampleQuality(rawValue: qualityString)
        else {
            throw VITALStorageError.decodingFailed("campione SQLite non valido")
        }
        let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
        let value = sqlite3_column_double(statement, 3)
        let deviceID = sqliteText(statement, 7)
        let sourceFrameID = sqliteText(statement, 8).flatMap(UUID.init(uuidString:))
        let sequence = sqlite3_column_type(statement, 9) == SQLITE_NULL
            ? nil : Int(sqlite3_column_int64(statement, 9))
        return PhysiologicalSample(
            id: id, timestamp: timestamp, kind: kind, value: value, unit: unit,
            origin: origin, quality: quality, deviceID: deviceID,
            sourceFrameID: sourceFrameID, sequenceIndex: sequence
        )
    }

    private func sqliteText(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: value)
    }

    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    static func dayKey(for date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
