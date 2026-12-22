import Foundation

/// Main-thread event emitted after a standard BLE Heart Rate Measurement has been
/// parsed and passed the sensor-contact check.
struct HeartRateNotificationEvent: Equatable {
    let id: UUID
    let timestamp: Date
    let deviceIdentifier: String
    let heartRateBPM: Int
    let rrIntervalsMilliseconds: [Double]
    let rawPayload: Data

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        deviceIdentifier: String,
        heartRateBPM: Int,
        rrIntervalsMilliseconds: [Double],
        rawPayload: Data
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceIdentifier = deviceIdentifier
        self.heartRateBPM = heartRateBPM
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
        self.rawPayload = rawPayload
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
