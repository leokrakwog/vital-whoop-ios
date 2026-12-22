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

    public init(snapshotsAdded: Int, samplesAdded: Int, rawFramesAdded: Int) {
        self.snapshotsAdded = snapshotsAdded
        self.samplesAdded = samplesAdded
        self.rawFramesAdded = rawFramesAdded
    }
}

/// Versioned portable export of VITAL's locally stored user data.
/// Data payloads are encoded by JSONEncoder as base64 strings without modification.
public struct VITALDataArchive: Codable, Sendable {
    public static let currentSchemaVersion = 1

    public let archiveType: String
    public let schemaVersion: Int
    public let appVersion: String
    public let exportedAt: Date
    public let snapshots: [DailySnapshot]
    public let samples: [PhysiologicalSample]
    public let rawFrames: [RawBLEFrame]

    public init(
        appVersion: String,
        exportedAt: Date = .now,
        snapshots: [DailySnapshot],
        samples: [PhysiologicalSample],
        rawFrames: [RawBLEFrame]
    ) {
        self.archiveType = "vital-data-archive"
        self.schemaVersion = Self.currentSchemaVersion
        self.appVersion = appVersion
        self.exportedAt = exportedAt
        self.snapshots = snapshots.filter { $0.origin.isPersistableUserData }
        self.samples = samples.filter { $0.origin.isPersistableUserData }
        self.rawFrames = rawFrames.filter { $0.origin.isPersistableUserData }
    }

    public func validateForImport() throws {
        guard archiveType == "vital-data-archive" else {
            throw VITALDataArchiveError.unsupportedArchiveType(archiveType)
        }
        guard schemaVersion == Self.currentSchemaVersion else {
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
