import Foundation

public enum Whoop5FrameError: Error, Equatable {
    case invalidStartOfFrame
    case unsupportedFormat(UInt8)
    case invalidDeclaredLength(Int)
    case incompleteFrame(expected: Int, actual: Int)
    case trailingBytes(expected: Int, actual: Int)
    case headerChecksumMismatch
    case payloadChecksumMismatch
    case bufferLimitExceeded(actual: Int)
}

public struct Whoop5Frame: Sendable, Equatable {
    public let packetType: UInt8
    public let sequence: UInt8
    public let command: UInt8
    public let payload: [UInt8]
    public let rawBytes: [UInt8]

    public init(packetType: UInt8, sequence: UInt8, command: UInt8, payload: [UInt8], rawBytes: [UInt8]) {
        self.packetType = packetType
        self.sequence = sequence
        self.command = command
        self.payload = payload
        self.rawBytes = rawBytes
    }
}

/// Decoder for the documented WHOOP 5.0/MG `puffin` frame envelope.
/// It only validates and parses received bytes; it does not construct or send commands.
public enum Whoop5FrameDecoder {
    public static let startOfFrame: UInt8 = 0xAA
    public static let formatV1: UInt8 = 0x01
    public static let minimumDeclaredLength = 7
    public static let maximumFrameLength = 65_543

    public static func decode(_ bytes: [UInt8]) throws -> Whoop5Frame {
        guard bytes.count >= 8 else {
            throw Whoop5FrameError.incompleteFrame(expected: 8, actual: bytes.count)
        }
        guard bytes[0] == startOfFrame else { throw Whoop5FrameError.invalidStartOfFrame }
        guard bytes[1] == formatV1 else { throw Whoop5FrameError.unsupportedFormat(bytes[1]) }

        let declaredLength = Int(readUInt16LE(bytes, at: 2))
        guard declaredLength >= minimumDeclaredLength else {
            throw Whoop5FrameError.invalidDeclaredLength(declaredLength)
        }

        let totalLength = declaredLength + 8
        guard totalLength <= maximumFrameLength else {
            throw Whoop5FrameError.invalidDeclaredLength(declaredLength)
        }
        guard bytes.count >= totalLength else {
            throw Whoop5FrameError.incompleteFrame(expected: totalLength, actual: bytes.count)
        }
        guard bytes.count == totalLength else {
            throw Whoop5FrameError.trailingBytes(expected: totalLength, actual: bytes.count)
        }

        let frame = bytes
        let suppliedHeaderCRC = readUInt16LE(frame, at: 6)
        let calculatedHeaderCRC = crc16Modbus(Array(frame[0..<6]))
        guard suppliedHeaderCRC == calculatedHeaderCRC else {
            throw Whoop5FrameError.headerChecksumMismatch
        }

        let payloadEnd = declaredLength + 4
        let inner = Array(frame[8..<payloadEnd])
        let suppliedPayloadCRC = readUInt32LE(frame, at: payloadEnd)
        guard suppliedPayloadCRC == crc32(inner) else {
            throw Whoop5FrameError.payloadChecksumMismatch
        }
        guard inner.count >= 3 else {
            throw Whoop5FrameError.invalidDeclaredLength(declaredLength)
        }

        return Whoop5Frame(
            packetType: inner[0],
            sequence: inner[1],
            command: inner[2],
            payload: Array(inner.dropFirst(3)),
            rawBytes: frame
        )
    }

    public static func crc16Modbus(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                crc = (crc & 0x0001) == 1 ? (crc >> 1) ^ 0xA001 : crc >> 1
            }
        }
        return crc
    }

    public static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return crc ^ 0xFFFF_FFFF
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

/// Accumulates BLE notification fragments and emits complete WHOOP 5.0 frames.
/// Corrupt frames are reported as failures and discarded without discarding later frames.
public struct Whoop5FrameReassembler: Sendable {
    private var buffer: [UInt8] = []
    public let maximumBufferedBytes: Int

    public init(maximumBufferedBytes: Int = 131_086) {
        self.maximumBufferedBytes = maximumBufferedBytes
    }

    public mutating func append(_ fragment: [UInt8]) -> [Result<Whoop5Frame, Whoop5FrameError>] {
        guard !fragment.isEmpty else { return [] }
        buffer.append(contentsOf: fragment)
        if buffer.count > maximumBufferedBytes {
            let actualCount = buffer.count
            buffer.removeAll(keepingCapacity: true)
            return [.failure(.bufferLimitExceeded(actual: actualCount))]
        }

        var results: [Result<Whoop5Frame, Whoop5FrameError>] = []
        while true {
            guard let start = buffer.firstIndex(of: Whoop5FrameDecoder.startOfFrame) else {
                buffer.removeAll(keepingCapacity: true)
                break
            }
            if start > buffer.startIndex { buffer.removeFirst(start) }
            guard buffer.count >= 8 else { break }

            // Do not trust the declared length until the header checksum matches.
            let suppliedCRC = UInt16(buffer[6]) | (UInt16(buffer[7]) << 8)
            guard suppliedCRC == Whoop5FrameDecoder.crc16Modbus(Array(buffer.prefix(6))) else {
                buffer.removeFirst()
                results.append(.failure(.headerChecksumMismatch))
                continue
            }

            let declaredLength = Int(buffer[2]) | (Int(buffer[3]) << 8)
            guard declaredLength >= Whoop5FrameDecoder.minimumDeclaredLength,
                  declaredLength + 8 <= Whoop5FrameDecoder.maximumFrameLength else {
                buffer.removeFirst()
                results.append(.failure(.invalidDeclaredLength(declaredLength)))
                continue
            }
            let totalLength = declaredLength + 8
            guard buffer.count >= totalLength else { break }

            let candidate = Array(buffer.prefix(totalLength))
            buffer.removeFirst(totalLength)
            do {
                results.append(.success(try Whoop5FrameDecoder.decode(candidate)))
            } catch let error as Whoop5FrameError {
                results.append(.failure(error))
            } catch {
                results.append(.failure(.invalidDeclaredLength(declaredLength)))
            }
        }
        return results
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }
}
