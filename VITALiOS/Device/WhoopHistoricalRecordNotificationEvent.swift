import Foundation
import VITALCore

/// Emitted for each complete CRC-validated type-47 record received from a WHOOP channel.
struct WhoopHistoricalRecordNotificationEvent: Sendable, Equatable {
    let deviceIdentifier: String
    let serviceUUID: String
    let characteristicUUID: String
    let receivedAt: Date
    let record: Whoop5HistoricalRecord
}
