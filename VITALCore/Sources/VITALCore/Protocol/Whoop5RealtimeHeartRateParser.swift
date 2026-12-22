import Foundation

public enum Whoop5RealtimeHeartRateError: Error, Equatable {
    case unsupportedPacketType(UInt8)
    case malformedFrame
    case truncatedRRData(expectedWords: Int, availableWords: Int)
}

/// Decoded WHOOP 5/MG packet-type 40 live heart-rate record.
/// RR words in this proprietary packet use 1/1024-second ticks, unlike the
/// observed WHOOP 5 non-SIG millisecond values on standard characteristic 0x2A37.
public struct Whoop5RealtimeHeartRateMeasurement: Codable, Sendable, Equatable {
    public let timestamp: Date
    public let rawTimestampSeconds: UInt32
    public let deviceSubsecondField: UInt16
    public let heartRateBPM: Int
    public let rrRawWords: [UInt16]
    public let rrIntervalsMilliseconds: [Double]

    public init(
        timestamp: Date,
        rawTimestampSeconds: UInt32,
        deviceSubsecondField: UInt16,
        heartRateBPM: Int,
        rrRawWords: [UInt16],
        rrIntervalsMilliseconds: [Double]
    ) {
        self.timestamp = timestamp
        self.rawTimestampSeconds = rawTimestampSeconds
        self.deviceSubsecondField = deviceSubsecondField
        self.heartRateBPM = heartRateBPM
        self.rrRawWords = rrRawWords
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
    }
}

public enum Whoop5RealtimeHeartRateParser {
    /// Parses an already envelope/CRC-validated type-40 WHOOP 5 frame.
    /// Offsets are absolute in the reassembled frame, never notification-local.
    public static func parse(_ frame: Whoop5Frame) throws -> Whoop5RealtimeHeartRateMeasurement {
        guard frame.packetType == 40 else {
            throw Whoop5RealtimeHeartRateError.unsupportedPacketType(frame.packetType)
        }

        let bytes = frame.rawBytes
        guard bytes.count >= 22,
              bytes[0] == Whoop5FrameDecoder.startOfFrame,
              bytes[1] == Whoop5FrameDecoder.formatV1,
              bytes[8] == 40 else {
            throw Whoop5RealtimeHeartRateError.malformedFrame
        }

        let crcStart = bytes.count - 4
        guard crcStart >= 18 else {
            throw Whoop5RealtimeHeartRateError.malformedFrame
        }

        let declaredCount = Int(bytes[17])
        let availableWords = max(0, (crcStart - 18) / 2)
        guard declaredCount <= availableWords else {
            throw Whoop5RealtimeHeartRateError.truncatedRRData(
                expectedWords: declaredCount,
                availableWords: availableWords
            )
        }

        let timestamp = readUInt32LE(bytes, at: 10)
        let subsecond = readUInt16LE(bytes, at: 14)
        let heartRate = Int(bytes[16])

        var rawWords: [UInt16] = []
        var rrMilliseconds: [Double] = []
        rawWords.reserveCapacity(declaredCount)
        rrMilliseconds.reserveCapacity(declaredCount)

        for index in 0..<declaredCount {
            let word = readUInt16LE(bytes, at: 18 + index * 2)
            rawWords.append(word)
            guard word > 0 else { continue }
            let milliseconds = (UInt32(word) * 1_000 + 512) / 1_024
            rrMilliseconds.append(Double(milliseconds))
        }

        return Whoop5RealtimeHeartRateMeasurement(
            timestamp: Date(timeIntervalSince1970: TimeInterval(timestamp)),
            rawTimestampSeconds: timestamp,
            deviceSubsecondField: subsecond,
            heartRateBPM: heartRate,
            rrRawWords: rawWords,
            rrIntervalsMilliseconds: rrMilliseconds
        )
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
        (UInt32(bytes[offset + 1]) << 8) |
        (UInt32(bytes[offset + 2]) << 16) |
        (UInt32(bytes[offset + 3]) << 24)
    }
}
