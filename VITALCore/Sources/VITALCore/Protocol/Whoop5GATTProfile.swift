import Foundation

/// Public identifiers for the documented WHOOP 5.0/MG GATT profile.
/// VITAL uses the command characteristic for CLIENT_HELLO and normal historical read/result commands.
public enum Whoop5GATTProfile {
    public static let serviceUUID = "fd4b0001-cce1-4033-93ce-002d5875f58a"
    public static let commandCharacteristicUUID = "fd4b0002-cce1-4033-93ce-002d5875f58a"

    public static let notificationCharacteristicUUIDs: [String] = [
        "fd4b0003-cce1-4033-93ce-002d5875f58a",
        "fd4b0004-cce1-4033-93ce-002d5875f58a",
        "fd4b0005-cce1-4033-93ce-002d5875f58a",
        "fd4b0007-cce1-4033-93ce-002d5875f58a"
    ]

    public static func isNotificationCharacteristic(_ uuid: String) -> Bool {
        let normalized = uuid.lowercased()
        return notificationCharacteristicUUIDs.contains { $0 == normalized }
    }
}

/// Keeps fragment buffers isolated by GATT notification channel.
/// A partial frame from one channel can never be joined to bytes from another.
public struct Whoop5NotificationPipeline: Sendable {
    private var reassemblers: [String: Whoop5FrameReassembler] = [:]
    public let maximumBufferedBytesPerChannel: Int

    public init(maximumBufferedBytesPerChannel: Int = 131_086) {
        self.maximumBufferedBytesPerChannel = max(1, maximumBufferedBytesPerChannel)
    }

    public mutating func append(
        _ fragment: [UInt8],
        characteristicUUID: String
    ) -> [Result<Whoop5Frame, Whoop5FrameError>] {
        let key = characteristicUUID.lowercased()
        guard !key.isEmpty else { return [] }

        var reassembler = reassemblers[key] ?? Whoop5FrameReassembler(
            maximumBufferedBytes: maximumBufferedBytesPerChannel
        )
        let results = reassembler.append(fragment)
        reassemblers[key] = reassembler
        return results
    }

    public mutating func reset(characteristicUUID: String? = nil) {
        guard let characteristicUUID else {
            reassemblers.removeAll(keepingCapacity: false)
            return
        }
        reassemblers.removeValue(forKey: characteristicUUID.lowercased())
    }
}
