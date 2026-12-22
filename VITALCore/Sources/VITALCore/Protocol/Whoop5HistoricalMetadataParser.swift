import Foundation

public enum Whoop5HistoricalMetadataKind: Sendable, Equatable {
    case historyStart
    case historyEnd
    case historyComplete
    case unknown(UInt8)
}

/// A CRC-validated type-49 metadata frame. Its payload remains byte-for-byte opaque.
public struct Whoop5HistoricalMetadata: Sendable, Equatable {
    public let kind: Whoop5HistoricalMetadataKind
    public let sequence: UInt8
    public let rawPayload: [UInt8]
    public let rawFrame: [UInt8]

    public init(kind: Whoop5HistoricalMetadataKind, sequence: UInt8, rawPayload: [UInt8], rawFrame: [UInt8]) {
        self.kind = kind
        self.sequence = sequence
        self.rawPayload = rawPayload
        self.rawFrame = rawFrame
    }
}

public enum Whoop5HistoricalMetadataError: Error, Equatable, Sendable {
    case malformedFrame
    case unsupportedPacketType(UInt8)
}

/// Type values 1/2/3 are START/END/COMPLETE in the published reference.
/// END fields are not interpreted until their offsets are verified on target firmware.
public enum Whoop5HistoricalMetadataParser {
    public static func parse(
        _ frame: Whoop5Frame,
        policy: Whoop5HistoricalDecodingPolicy = .referenceBaseline
    ) throws -> Whoop5HistoricalMetadata {
        let verified: Whoop5Frame
        do { verified = try Whoop5FrameDecoder.decode(frame.rawBytes) }
        catch { throw Whoop5HistoricalMetadataError.malformedFrame }

        guard verified.packetType == 49 else {
            throw Whoop5HistoricalMetadataError.unsupportedPacketType(verified.packetType)
        }

        let kind: Whoop5HistoricalMetadataKind
        guard policy == .referenceBaseline else {
            return Whoop5HistoricalMetadata(
                kind: .unknown(verified.command), sequence: verified.sequence,
                rawPayload: verified.payload, rawFrame: verified.rawBytes
            )
        }
        switch verified.command {
        case 1: kind = .historyStart
        case 2 where verified.payload.count >= 14: kind = .historyEnd
        case 3: kind = .historyComplete
        default: kind = .unknown(verified.command)
        }
        return Whoop5HistoricalMetadata(
            kind: kind, sequence: verified.sequence,
            rawPayload: verified.payload, rawFrame: verified.rawBytes
        )
    }
}
