import Foundation

/// Main-thread event emitted after a standard 2A37 or WHOOP packet-40 HR/RR record is parsed.
/// `timestamp` is the measurement time; `receivedAt` is the phone-side reception time.
struct HeartRateNotificationEvent: Equatable {
    let id: UUID
    let timestamp: Date
    let receivedAt: Date
    let deviceIdentifier: String
    let heartRateBPM: Int
    let rrIntervalsMilliseconds: [Double]
    let rawPayload: Data
    let serviceUUID: String
    let characteristicUUID: String

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        receivedAt: Date = .now,
        deviceIdentifier: String,
        heartRateBPM: Int,
        rrIntervalsMilliseconds: [Double],
        rawPayload: Data,
        serviceUUID: String = "180D",
        characteristicUUID: String = "2A37"
    ) {
        self.id = id
        self.timestamp = timestamp
        self.receivedAt = receivedAt
        self.deviceIdentifier = deviceIdentifier
        self.heartRateBPM = heartRateBPM
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
        self.rawPayload = rawPayload
        self.serviceUUID = serviceUUID
        self.characteristicUUID = characteristicUUID
    }
}

/// One raw WHOOP proprietary-channel GATT notification. The payload is retained
/// exactly as received; it may be a fragment rather than a complete protocol frame.
struct WhoopRawNotificationEvent: Equatable {
    let id: UUID
    let timestamp: Date
    let deviceIdentifier: String
    let serviceUUID: String
    let characteristicUUID: String
    let payload: Data

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        deviceIdentifier: String,
        serviceUUID: String,
        characteristicUUID: String,
        payload: Data
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceIdentifier = deviceIdentifier
        self.serviceUUID = serviceUUID
        self.characteristicUUID = characteristicUUID
        self.payload = payload
    }
}
