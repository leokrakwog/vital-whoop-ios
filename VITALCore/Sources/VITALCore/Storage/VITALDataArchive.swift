import Foundation

public enum VITALDataArchiveError: Error, LocalizedError, Equatable {
    case unsupportedArchiveType(String)
    case unsupportedSchemaVersion(Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedArchiveType(let type):
            return "Tipo di archivio VITAL non riconosciuto: \(type)."
        case .unsupportedSchemaVersion(let version):
            return "Versione dello schema di archivio non supportata: \(version)."
        }
    }
}

/// Counts newly inserted records. Existing daily snapshots and duplicate record IDs
/// are intentionally preserved rather than overwritten during import.
public struct VITALArchiveImportSummary: Codable, Sendable, Equatable {
    public let snapshotsAdded: Int
    public let samplesAdded: Int
    public let rawFramesAdded: Int
    public let historicalRecordsAdded: Int

    public init(snapshotsAdded: Int, samplesAdded: Int, rawFramesAdded: Int, historicalRecordsAdded: Int = 0) {
        self.snapshotsAdded = snapshotsAdded
        self.samplesAdded = samplesAdded
        self.rawFramesAdded = rawFramesAdded
        self.historicalRecordsAdded = historicalRecordsAdded
    }
}

/// Versioned portable export of VITAL's locally stored user data.
/// Data payloads are encoded by JSONEncoder as base64 strings without modification.
public struct VITALDataArchive: Codable, Sendable {
    public static let currentSchemaVersion = 2

    public let archiveType: String
    public let schemaVersion: Int
    public let appVersion: String
    public let exportedAt: Date
    public let snapshots: [DailySnapshot]
    public let samples: [PhysiologicalSample]
    public let rawFrames: [RawBLEFrame]
    public let historicalRecords: [StoredWhoopHistoricalRecord]

    public init(
        appVersion: String,
        exportedAt: Date = .now,
        snapshots: [DailySnapshot],
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame],
        historicalRecords: [StoredWhoopHistoricalRecord] = []
    ) {
        self.archiveType = "vital-data-archive"
        self.schemaVersion = Self.currentSchemaVersion
        self.appVersion = appVersion
        self.exportedAt = exportedAt
        self.snapshots = snapshots.filter { $0.origin.isPersistableUserData }
        self.samples = samples.filter { $0.origin.isPersistableUserData }
        self.rawFrames = rawFrames.filter { $0.origin.isPersistableUserData }
        self.historicalRecords = historicalRecords
    }


    private enum CodingKeys: String, CodingKey {
        case archiveType, schemaVersion, appVersion, exportedAt
        case snapshots, samples, rawFrames, historicalRecords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        archiveType = try container.decode(String.self, forKey: .archiveType)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        appVersion = try container.decode(String.self, forKey: .appVersion)
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        snapshots = try container.decode([DailySnapshot].self, forKey: .snapshots)
        samples = try container.decode([PhysiologicalSample].self, forKey: .samples)
        rawFrames = try container.decode([RawBLEFrame].self, forKey: .rawFrames)
        historicalRecords = try container.decodeIfPresent([StoredWhoopHistoricalRecord].self, forKey: .historicalRecords) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(archiveType, forKey: .archiveType)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(appVersion, forKey: .appVersion)
        try container.encode(exportedAt, forKey: .exportedAt)
        try container.encode(snapshots, forKey: .snapshots)
        try container.encode(samples, forKey: .samples)
        try container.encode(rawFrames, forKey: .rawFrames)
        try container.encode(historicalRecords, forKey: .historicalRecords)
    }

    public func validateForImport() throws {
        guard archiveType == "vital-data-archive" else {
            throw VITALDataArchiveError.unsupportedArchiveType(archiveType)
        }
        guard (1...Self.currentSchemaVersion).contains(schemaVersion) else {
            throw VITALDataArchiveError.unsupportedSchemaVersion(schemaVersion)
        }
    }

    public func jsonData() throws -> Data {
        try validateForImport()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> VITALDataArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(VITALDataArchive.self, from: data)
        try archive.validateForImport()
        return archive
    }
}
