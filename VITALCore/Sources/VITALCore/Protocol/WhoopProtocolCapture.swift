import Foundation

/// One complete, CRC-validated incoming WHOOP protocol frame for diagnostic export.
public struct WhoopProtocolCaptureFrame: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let receivedAt: Date
    public let characteristicUUID: String
    public let packetType: UInt8
    public let sequence: UInt8
    public let command: UInt8
    public let rawFrame: Data

    public init(
        id: UUID = UUID(),
        receivedAt: Date,
        characteristicUUID: String,
        packetType: UInt8,
        sequence: UInt8,
        command: UInt8,
        rawFrame: Data
    ) {
        self.id = id
        self.receivedAt = receivedAt
        self.characteristicUUID = characteristicUUID
        self.packetType = packetType
        self.sequence = sequence
        self.command = command
        self.rawFrame = rawFrame
    }
}

public struct WhoopProtocolCaptureSummary: Codable, Sendable, Equatable {
    public let notificationsExamined: Int
    public let validFramesDecoded: Int
    public let includedFrames: Int
    public let realtimeFramesExcluded: Int
    public let unrelatedFramesExcluded: Int
    public let invalidFrames: Int
    public let truncatedFrames: Int
}

/// A privacy-scoped export of incoming history/protocol frames, not a physiological data archive.
/// The Bluetooth peripheral identifier and realtime type-40 HR/RR measurements are intentionally absent.
public struct WhoopProtocolCaptureArchive: Codable, Sendable {
    public static let currentSchemaVersion = 1

    public let archiveType: String
    public let schemaVersion: Int
    public let appVersion: String
    public let exportedAt: Date
    public let deviceModel: String?
    public let hardwareRevision: String?
    public let firmwareRevision: String?
    public let serviceUUID: String
    public let includedPacketTypes: [UInt8]
    public let notificationChannels: [String]
    public let frames: [WhoopProtocolCaptureFrame]
    public let summary: WhoopProtocolCaptureSummary

    public init(
        appVersion: String,
        exportedAt: Date = .now,
        deviceModel: String?,
        hardwareRevision: String?,
        firmwareRevision: String?,
        frames: [WhoopProtocolCaptureFrame],
        summary: WhoopProtocolCaptureSummary
    ) {
        archiveType = "vital-whoop-protocol-capture"
        schemaVersion = Self.currentSchemaVersion
        self.appVersion = appVersion
        self.exportedAt = exportedAt
        self.deviceModel = deviceModel
        self.hardwareRevision = hardwareRevision
        self.firmwareRevision = firmwareRevision
        serviceUUID = Whoop5GATTProfile.serviceUUID
        includedPacketTypes = WhoopProtocolCaptureBuilder.includedPacketTypes.sorted()
        notificationChannels = Whoop5GATTProfile.notificationCharacteristicUUIDs
        self.frames = frames
        self.summary = summary
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public struct WhoopProtocolCaptureBuildResult: Sendable {
    public let archive: WhoopProtocolCaptureArchive
}

/// Replays saved BLE notifications through the same per-channel reassembler used live.
/// The caller must pass notifications in their persisted oldest-first order.
public enum WhoopProtocolCaptureBuilder {
    public static let includedPacketTypes: Set<UInt8> = [47, 49, 56]
    public static let maximumFramesPerCapture = 2_000

    public static func build(
        rawNotifications: [RawBLEFrame],
        deviceID: String,
        modelNumber: String?,
        hardwareRevision: String?,
        firmwareRevision: String?,
        appVersion: String,
        exportedAt: Date = .now,
        maximumFrames: Int = maximumFramesPerCapture
    ) -> WhoopProtocolCaptureBuildResult {
        let selected = rawNotifications.filter {
            $0.origin == .whoop &&
            $0.deviceID == deviceID &&
            $0.serviceUUID.lowercased() == Whoop5GATTProfile.serviceUUID &&
            Whoop5GATTProfile.isNotificationCharacteristic($0.characteristicUUID)
        }
        var pipeline = Whoop5NotificationPipeline()
        let capacity = max(1, min(maximumFrames, maximumFramesPerCapture))
        var frames: [WhoopProtocolCaptureFrame] = []
        var validFramesDecoded = 0
        var realtimeFramesExcluded = 0
        var unrelatedFramesExcluded = 0
        var invalidFrames = 0
        var truncatedFrames = 0

        for notification in selected {
            let results = pipeline.append(
                Array(notification.payload),
                characteristicUUID: notification.characteristicUUID
            )
            for result in results {
                switch result {
                case .success(let frame):
                    validFramesDecoded += 1
                    if frame.packetType == 40 {
                        realtimeFramesExcluded += 1
                    } else if includedPacketTypes.contains(frame.packetType) {
                        if frames.count < capacity {
                            frames.append(
                                WhoopProtocolCaptureFrame(
                                    receivedAt: notification.receivedAt,
                                    characteristicUUID: notification.characteristicUUID,
                                    packetType: frame.packetType,
                                    sequence: frame.sequence,
                                    command: frame.command,
                                    rawFrame: Data(frame.rawBytes)
                                )
                            )
                        } else {
                            truncatedFrames += 1
                        }
                    } else {
                        unrelatedFramesExcluded += 1
                    }
                case .failure:
                    invalidFrames += 1
                }
            }
        }

        let summary = WhoopProtocolCaptureSummary(
            notificationsExamined: selected.count,
            validFramesDecoded: validFramesDecoded,
            includedFrames: frames.count,
            realtimeFramesExcluded: realtimeFramesExcluded,
            unrelatedFramesExcluded: unrelatedFramesExcluded,
            invalidFrames: invalidFrames,
            truncatedFrames: truncatedFrames
        )
        return WhoopProtocolCaptureBuildResult(
            archive: WhoopProtocolCaptureArchive(
                appVersion: appVersion,
                exportedAt: exportedAt,
                deviceModel: modelNumber,
                hardwareRevision: hardwareRevision,
                firmwareRevision: firmwareRevision,
                frames: frames,
                summary: summary
            )
        )
    }
}
