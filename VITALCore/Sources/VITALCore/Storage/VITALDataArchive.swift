import Foundation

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

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> VITALDataArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(VITALDataArchive.self, from: data)
    }
}
