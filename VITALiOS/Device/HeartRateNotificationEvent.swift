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
