import Foundation
import VITALCore

/// Emitted for each complete CRC-validated type-49 history metadata frame.
struct WhoopHistoricalMetadataNotificationEvent: Sendable, Equatable {
    let deviceIdentifier: String
    let serviceUUID: String
    let characteristicUUID: String
    let receivedAt: Date
    let metadata: Whoop5HistoricalMetadata
}
