import Foundation

/// Actor-isolated local SQLite repository. Existing JSON snapshots are imported once
/// during initialization and retained as a `.migrated` backup.
public actor DailySnapshotRepository {
    private let database: SQLiteDatabase
    private let calendar: Calendar

    public init(directoryURL: URL? = nil, calendar: Calendar = .current) throws {
        let resolvedDirectory: URL
        if let directoryURL {
            resolvedDirectory = directoryURL
        } else {
            let base = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            resolvedDirectory = base.appendingPathComponent("VITAL", isDirectory: true)
        }
        self.calendar = calendar
        self.database = try SQLiteDatabase(directoryURL: resolvedDirectory)
    }

    public func allSnapshots() async throws -> [DailySnapshot] {
        try database.allSnapshots()
    }

    /// Replaces the existing record for the same calendar day, otherwise inserts it.
    public func upsert(_ snapshot: DailySnapshot, calendar overrideCalendar: Calendar? = nil) async throws {
        guard snapshot.origin.isPersistableUserData else { return }
        let key = SQLiteDatabase.dayKey(for: snapshot.date, calendar: overrideCalendar ?? calendar)
        try database.upsert(snapshot, dayKey: key)
    }

    /// Atomically stores one ingested batch. The snapshot, decoded samples and original
    /// BLE notification frames either commit together or are all rolled back.
    public func recordBatch(
        snapshot: DailySnapshot?,
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame],
        historicalRecords: [StoredWhoopHistoricalRecord] = [],
        calendar overrideCalendar: Calendar? = nil
    ) async throws {
        let persistentSamples = samples.filter { $0.origin.isPersistableUserData && $0.value.isFinite }
        let persistentFrames = rawFrames.filter { $0.origin.isPersistableUserData }
        let persistentHistoricalRecords = historicalRecords
        let persistentSnapshot = snapshot.flatMap { $0.origin.isPersistableUserData ? $0 : nil }
        let dayKey = persistentSnapshot.map {
            SQLiteDatabase.dayKey(for: $0.date, calendar: overrideCalendar ?? calendar)
        }
        try database.recordBatch(
            snapshot: persistentSnapshot,
            dayKey: dayKey,
            samples: persistentSamples,
            rawFrames: persistentFrames,
            historicalRecords: persistentHistoricalRecords
        )
    }

    /// Atomically stores one WHOOP device's accepted samples, original frames and
    /// opaque next cursor. Only records explicitly tagged with this device ID are kept.
    /// The caller owns protocol validation and must call this only at a durable chunk boundary.
    public func commitSyncBatch(
        deviceID: String,
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame],
        cursor: Data,
        committedAt: Date = .now
    ) async throws {
        guard !deviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VITALStorageError.invalidValue("ID dispositivo vuoto")
        }
        try database.commitSyncBatch(
            deviceID: deviceID,
            samples: samples,
            rawFrames: rawFrames,
            cursor: cursor,
            committedAt: committedAt
        )
    }

    /// Commits decoded historical records, raw frames, optional scalar samples and the
    /// next opaque cursor in one transaction. Records from other devices are ignored.
    public func commitHistoricalSyncBatch(
        deviceID: String,
        historicalRecords: [StoredWhoopHistoricalRecord],
        samples: [PhysiologicalSample] = [],
        rawFrames: [RawBLEFrame] = [],
        cursor: Data,
        committedAt: Date = .now
    ) async throws {
        guard !deviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VITALStorageError.invalidValue("ID dispositivo vuoto")
        }
        try database.commitSyncBatch(
            deviceID: deviceID, samples: samples, rawFrames: rawFrames,
            historicalRecords: historicalRecords, cursor: cursor, committedAt: committedAt
        )
    }

    /// Persists parsed type-47 records without advancing a sync cursor (passive receive path).
    public func save(historicalRecords: [StoredWhoopHistoricalRecord]) async throws {
        try database.save(historicalRecords: historicalRecords)
    }

    /// Replaces parsed fields for existing records while retaining the original raw frame and provenance.
    public func updateDecodedHistoricalRecords(_ records: [StoredWhoopHistoricalRecord]) async throws {
        try database.updateDecodedHistoricalRecords(records)
    }

    public func historicalRecordCount(deviceID: String? = nil) async throws -> Int {
        try database.historicalRecordCount(deviceID: deviceID)
    }

    public func historicalRecords(
        deviceID: String? = nil,
        from start: Date? = nil,
        to end: Date? = nil,
        limit: Int = 1_000
    ) async throws -> [StoredWhoopHistoricalRecord] {
        try database.historicalRecords(deviceID: deviceID, from: start, to: end, limit: limit)
    }

    /// Returns the last durable checkpoint for a device, if one exists.
    public func syncState(for deviceID: String) async throws -> DeviceSyncState? {
        try database.deviceSyncState(deviceID: deviceID)
    }

    /// Imports an archive atomically. Existing day records and duplicate IDs are
    /// preserved, so restoring a backup cannot overwrite newer local information.
    public func importArchive(_ archive: VITALDataArchive) async throws -> VITALArchiveImportSummary {
        try archive.validateForImport()
        return try database.importArchive(archive, calendar: calendar)
    }

    /// Persists decoded scalar samples. Simulated/demo samples are rejected at this boundary.
    @discardableResult
    public func save(samples: [PhysiologicalSample]) async throws -> Int {
        let persistent = samples.filter { $0.origin.isPersistableUserData && $0.value.isFinite }
        try database.save(samples: persistent)
        return persistent.count
    }

    /// Persists original BLE notification bytes, never simulated frames.
    @discardableResult
    public func save(rawFrames: [RawBLEFrame]) async throws -> Int {
        let persistent = rawFrames.filter { $0.origin.isPersistableUserData }
        try database.save(rawFrames: persistent)
        return persistent.count
    }

    public func sampleCount(origin: DataOrigin? = nil) async throws -> Int {
        try database.sampleCount(origin: origin)
    }

    public func rawFrameCount() async throws -> Int {
        try database.rawFrameCount()
    }

    public func rawFrames(
        from start: Date? = nil,
        to end: Date? = nil,
        limit: Int = 1_000,
        origin: DataOrigin? = nil,
        deviceID: String? = nil
    ) async throws -> [RawBLEFrame] {
        try database.rawFrames(from: start, to: end, limit: limit, origin: origin, deviceID: deviceID)
    }

    public func latestSamples(limit: Int = 100, origin: DataOrigin? = nil) async throws -> [PhysiologicalSample] {
        try database.latestSamples(limit: limit, origin: origin)
    }

    public func samples(
        kind: PhysiologicalSampleKind,
        from start: Date,
        to end: Date,
        origin: DataOrigin? = nil
    ) async throws -> [PhysiologicalSample] {
        try database.samples(kind: kind, from: start, to: end, origin: origin)
    }

    public func deleteAll() async throws {
        try database.deleteAll()
    }
}
