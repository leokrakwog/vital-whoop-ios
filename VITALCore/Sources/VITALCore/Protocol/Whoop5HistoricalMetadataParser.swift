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
    /// Verbatim 8-byte HISTORY_END token, present only when all bytes precede the CRC32 trailer.
    public let endAcknowledgementToken: Data?

    public init(
        kind: Whoop5HistoricalMetadataKind,
        sequence: UInt8,
        rawPayload: [UInt8],
        rawFrame: [UInt8],
        endAcknowledgementToken: Data? = nil
    ) {
        self.kind = kind
        self.sequence = sequence
        self.rawPayload = rawPayload
        self.rawFrame = rawFrame
        self.endAcknowledgementToken = endAcknowledgementToken
    }
}

public enum Whoop5HistoricalMetadataError: Error, Equatable, Sendable {
    case malformedFrame
    case unsupportedPacketType(UInt8)
}

/// Type values 1/2/3 are START/END/COMPLETE in the WHOOP 5 puffin history stream.
/// HISTORY_END carries an eight-byte opaque acknowledgement token at absolute frame bytes 21..<29.
/// The token is exposed only when the complete slice is inside the declared payload, before CRC32.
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
        case 2 where verified.payload.count >= 18: kind = .historyEnd
        case 3: kind = .historyComplete
        default: kind = .unknown(verified.command)
        }
        let token = kind == .historyEnd ? acknowledgementToken(in: verified.rawBytes) : nil
        return Whoop5HistoricalMetadata(
            kind: kind, sequence: verified.sequence,
            rawPayload: verified.payload, rawFrame: verified.rawBytes,
            endAcknowledgementToken: token
        )
    }

    /// Returns bytes 21..<29 only when the complete token precedes the validated frame's CRC32.
    private static func acknowledgementToken(in rawFrame: [UInt8]) -> Data? {
        guard rawFrame.count >= 29 else { return nil }
        let declaredLength = Int(rawFrame[2]) | (Int(rawFrame[3]) << 8)
        let crcStart = declaredLength + 4
        guard crcStart >= 29, rawFrame.count == declaredLength + 8 else { return nil }
        return Data(rawFrame[21..<29])
    }
}
