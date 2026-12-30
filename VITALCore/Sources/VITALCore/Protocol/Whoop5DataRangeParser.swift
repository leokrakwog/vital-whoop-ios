import Foundation

/// Snapshot of the WHOOP 5 ring-buffer pointers returned by GET_DATA_RANGE.
/// pagesBehind describes unread ring-buffer pages only; it is not the total history remaining.
public struct Whoop5DataRange: Equatable, Sendable {
    public let writePointer: UInt32
    public let readPointer: UInt32
    public let ringCapacity: UInt32
    public let pagesBehind: UInt32

    public init(writePointer: UInt32, readPointer: UInt32, ringCapacity: UInt32, pagesBehind: UInt32) {
        self.writePointer = writePointer
        self.readPointer = readPointer
        self.ringCapacity = ringCapacity
        self.pagesBehind = pagesBehind
    }
}

public enum Whoop5DataRangeParser {
    /// Parses a SUCCESS response to command 34. PENDING and malformed replies return nil.
    /// The W/U/T words are at absolute frame offsets 22/26/34 in the response.
    public static func parse(_ frame: Whoop5Frame) -> Whoop5DataRange? {
        guard let response = Whoop5CommandCodec.response(from: frame),
              response.command == Whoop5CommandCodec.getDataRangeCommand, response.result == 1 else { return nil }
        let bytes = frame.rawBytes
        guard bytes.count >= 38 else { return nil }
        let write = u32LE(bytes, at: 22)
        let read = u32LE(bytes, at: 26)
        let capacity = u32LE(bytes, at: 34)
        guard capacity > 0, capacity <= 0x00FF_FFFF, write < capacity, read < capacity else { return nil }
        let behind = write < read ? write + (capacity - read) : write - read
        guard behind <= capacity else { return nil }
        return Whoop5DataRange(writePointer: write, readPointer: read, ringCapacity: capacity, pagesBehind: behind)
    }

    private static func u32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
    }
}
