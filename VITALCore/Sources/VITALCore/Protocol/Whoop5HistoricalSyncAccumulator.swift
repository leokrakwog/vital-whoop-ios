import Foundation

/// A type-47 record together with the GATT channel and phone receive time
/// observed for that specific notification.
public struct Whoop5HistoricalRecordEnvelope: Sendable, Equatable {
    public let record: Whoop5HistoricalRecord
    public let receivedAt: Date
    public let serviceUUID: String
    public let characteristicUUID: String

    public init(record: Whoop5HistoricalRecord, receivedAt: Date, serviceUUID: String, characteristicUUID: String) {
        self.record = record
        self.receivedAt = receivedAt
        self.serviceUUID = serviceUUID
        self.characteristicUUID = characteristicUUID
    }
}

/// A chunk bounded by a validated HISTORY_END notification.
public struct Whoop5HistoricalChunk: Sendable, Equatable {
    public let records: [Whoop5HistoricalRecordEnvelope]
    public let endMetadataFrame: Data
    public init(records: [Whoop5HistoricalRecordEnvelope], endMetadataFrame: Data) {
        self.records = records
        self.endMetadataFrame = endMetadataFrame
    }
}

/// Bounded in-memory chunk staging. It never writes BLE commands or advances a cursor.
public struct Whoop5HistoricalSyncAccumulator: Sendable {
    public let maximumRecords: Int
    public let maximumRawBytes: Int
    public private(set) var isActive = false
    public private(set) var stagedRecordCount = 0
    private var stagedRecords: [Whoop5HistoricalRecordEnvelope] = []
    private var stagedRawBytes = 0

    public init(maximumRecords: Int = 10_000, maximumRawBytes: Int = 16 * 1_024 * 1_024) {
        self.maximumRecords = max(1, maximumRecords)
        self.maximumRawBytes = max(1, maximumRawBytes)
    }

    /// START opens a new session and discards any incomplete prior chunk.
    public mutating func begin() {
        stagedRecords.removeAll(keepingCapacity: true)
        stagedRawBytes = 0
        stagedRecordCount = 0
        isActive = true
    }

    /// Records outside a START/END session remain on the passive persistence path.
    /// Capacity overflow discards the incomplete chunk and closes the session.
    @discardableResult
    public mutating func append(_ record: Whoop5HistoricalRecordEnvelope) -> Bool {
        guard isActive else { return false }
        let nextBytes = stagedRawBytes + record.record.rawFrame.count
        guard stagedRecords.count < maximumRecords, nextBytes <= maximumRawBytes else {
            abort()
            return false
        }
        stagedRecords.append(record)
        stagedRawBytes = nextBytes
        stagedRecordCount = stagedRecords.count
        return true
    }

    /// END seals one chunk; the session remains active for later chunks.
    public mutating func end(metadataFrame: [UInt8]) -> Whoop5HistoricalChunk? {
        guard isActive else { return nil }
        let chunk = Whoop5HistoricalChunk(records: stagedRecords, endMetadataFrame: Data(metadataFrame))
        stagedRecords.removeAll(keepingCapacity: true)
        stagedRawBytes = 0
        stagedRecordCount = 0
        return chunk
    }

    /// COMPLETE discards any unterminated partial chunk and closes the session.
    public mutating func complete() { abort() }

    public mutating func abort() {
        stagedRecords.removeAll(keepingCapacity: false)
        stagedRawBytes = 0
        stagedRecordCount = 0
        isActive = false
    }
}
