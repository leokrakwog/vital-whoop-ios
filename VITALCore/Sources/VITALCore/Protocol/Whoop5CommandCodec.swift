import Foundation

public enum Whoop5CommandCodecError: Error, Equatable, Sendable {
    case invalidAcknowledgementTokenLength(Int)
}

/// Outgoing WHOOP 5/MG command framing and response correlation.
/// Only normal history-read and per-chunk result commands are provided; trim/erase controls are absent.
public enum Whoop5CommandCodec {
    public static let commandPacketType: UInt8 = 35
    public static let commandResponsePacketType: UInt8 = 36
    public static let puffinCommandResponsePacketType: UInt8 = 38
    public static let clientHelloFrame: [UInt8] = [
        0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
        0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D
    ]

    public static let sendHistoricalDataCommand: UInt8 = 22
    public static let historicalDataResultCommand: UInt8 = 23
    /// Read-only ring-buffer diagnostic; never used to gate historical transfer.
    public static let getDataRangeCommand: UInt8 = 34

    public static func commandFrame(command: UInt8, sequence: UInt8, payload: [UInt8]) -> [UInt8] {
        var inner = [commandPacketType, sequence, command] + payload
        let padding = (4 - inner.count % 4) % 4
        if padding > 0 {
            inner.append(contentsOf: repeatElement(UInt8(0), count: padding))
        }

        let declaredLength = inner.count + 4
        var frame: [UInt8] = [
            0xAA, 0x01,
            UInt8(declaredLength & 0xFF),
            UInt8((declaredLength >> 8) & 0xFF),
            0x00, 0x01, 0x00, 0x00
        ]
        let headerCRC = Whoop5FrameDecoder.crc16Modbus(Array(frame[0..<6]))
        frame[6] = UInt8(headerCRC & 0xFF)
        frame[7] = UInt8(headerCRC >> 8)
        frame.append(contentsOf: inner)
        let payloadCRC = Whoop5FrameDecoder.crc32(inner)
        frame.append(contentsOf: [
            UInt8(payloadCRC & 0xFF),
            UInt8((payloadCRC >> 8) & 0xFF),
            UInt8((payloadCRC >> 16) & 0xFF),
            UInt8((payloadCRC >> 24) & 0xFF)
        ])
        return frame
    }

    public static func historyRequestFrame(sequence: UInt8) -> [UInt8] {
        commandFrame(command: sendHistoricalDataCommand, sequence: sequence, payload: [0x00])
    }

    /// Read-only GET_DATA_RANGE probe. Its response is diagnostic only.
    public static func dataRangeRequestFrame(sequence: UInt8) -> [UInt8] {
        commandFrame(command: getDataRangeCommand, sequence: sequence, payload: [0x00])
    }

    public static func historyAcknowledgementFrame(
        sequence: UInt8,
        endToken: Data
    ) throws -> [UInt8] {
        guard endToken.count == 8 else {
            throw Whoop5CommandCodecError.invalidAcknowledgementTokenLength(endToken.count)
        }
        return commandFrame(
            command: historicalDataResultCommand,
            sequence: sequence,
            payload: [0x01] + Array(endToken)
        )
    }

    public static func response(from frame: Whoop5Frame) -> Whoop5CommandResponse? {
        guard frame.packetType == commandResponsePacketType ||
              frame.packetType == puffinCommandResponsePacketType,
              frame.payload.count >= 2 else { return nil }
        return Whoop5CommandResponse(
            command: frame.command,
            originSequence: frame.payload[0],
            result: frame.payload[1],
            body: Array(frame.payload.dropFirst(2))
        )
    }
}

public struct Whoop5CommandResponse: Sendable, Equatable {
    public let command: UInt8
    public let originSequence: UInt8
    /// 0 = failure, 1 = success, 2 = pending, 3 = unsupported. Unknown values are preserved.
    public let result: UInt8
    public let body: [UInt8]

    public init(command: UInt8, originSequence: UInt8, result: UInt8, body: [UInt8]) {
        self.command = command
        self.originSequence = originSequence
        self.result = result
        self.body = body
    }
}