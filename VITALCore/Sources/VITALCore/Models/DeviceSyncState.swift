import Foundation

/// Durable local checkpoint for one physical device.
///
/// The cursor is intentionally opaque bytes. VITAL must not interpret or advance it
/// until a protocol-specific offload implementation has validated the device contract.
public struct DeviceSyncState: Codable, Sendable, Equatable {
    public let deviceID: String
    public let lastSeenAt: Date?
    public let lastSyncAt: Date?
    public let cursor: Data?
    public let updatedAt: Date

    public init(
        deviceID: String,
        lastSeenAt: Date?,
        lastSyncAt: Date?,
        cursor: Data?,
        updatedAt: Date
    ) {
        self.deviceID = deviceID
        self.lastSeenAt = lastSeenAt
        self.lastSyncAt = lastSyncAt
        self.cursor = cursor
        self.updatedAt = updatedAt
    }
}
