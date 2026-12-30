import Foundation

/// A decoded WHOOP type-47 record together with its complete CRC-validated frame
/// and the channel/time metadata needed to trace how it reached the phone.
public struct StoredWhoopHistoricalRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let deviceID: String
    public let layout: UInt8
    public let header: Whoop5HistoricalRecordHeader?
    public let payload: Whoop5HistoricalRecordPayload
    public let receivedAt: Date
    public let serviceUUID: String
    public let characteristicUUID: String
    public let rawFrame: Data
    public let decoderVersion: Int

    public var recordIndex: UInt32? { header?.recordIndex }
    public var timestampSeconds: UInt32? { header?.timestampSeconds }

    public init(
        id: UUID = UUID(),
        deviceID: String,
        layout: UInt8,
        header: Whoop5HistoricalRecordHeader?,
        payload: Whoop5HistoricalRecordPayload,
        receivedAt: Date,
        serviceUUID: String,
        characteristicUUID: String,
        rawFrame: Data,
        decoderVersion: Int = 1
    ) {
        self.id = id
        self.deviceID = deviceID
        self.layout = layout
        self.header = header
        self.payload = payload
        self.receivedAt = receivedAt
        self.serviceUUID = serviceUUID
        self.characteristicUUID = characteristicUUID
        self.rawFrame = rawFrame
        self.decoderVersion = decoderVersion
    }

    public init(
        id: UUID = UUID(),
        deviceID: String,
        receivedAt: Date,
        serviceUUID: String,
        characteristicUUID: String,
        record: Whoop5HistoricalRecord,
        decoderVersion: Int = 1
    ) {
        self.init(
            id: id,
            deviceID: deviceID,
            layout: record.layout,
            header: record.header,
            payload: record.payload,
            receivedAt: receivedAt,
            serviceUUID: serviceUUID,
            characteristicUUID: characteristicUUID,
            rawFrame: Data(record.rawFrame),
            decoderVersion: decoderVersion
        )
    }
}
