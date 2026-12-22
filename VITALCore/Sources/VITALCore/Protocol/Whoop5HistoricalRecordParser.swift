import Foundation

/// Selects whether firmware-reference semantics may be applied to received history frames.
/// The on-device pipeline uses opaqueOnly until packet layouts are captured from the target strap.
public enum Whoop5HistoricalDecodingPolicy: Sendable, Equatable {
    case opaqueOnly
    case referenceBaseline
}

public enum Whoop5HistoricalRecordError: Error, Equatable, Sendable {
    case unsupportedPacketType(UInt8)
    case malformedFrame
    case invalidCount(layout: UInt8, field: String, actual: Int, maximum: Int)
}
public struct Whoop5HistoricalRecordHeader: Codable, Sendable, Equatable {
    public let layout: UInt8
    public let marker: UInt8
    public let recordIndex: UInt32
    public let timestampSeconds: UInt32
}
public struct Whoop5R18Summary: Codable, Sendable, Equatable {
    public let heartRateBPM: UInt8
    public let rrRawWords: [UInt16]
    public let rrIntervalsMilliseconds: [UInt32]
    public let qualityFlagsRaw: UInt8
}
public struct Whoop5R20OpticalBlock: Codable, Sendable, Equatable {
    public let validSampleCountPerSlot: UInt8
    public let sourceA: UInt8
    public let driveA: UInt16
    public let sourceB: UInt8
    public let driveB: UInt16
    public let detectorRoutingA: UInt8
    public let rangeA: UInt32
    public let offsetA: Int16
    public let detectorRoutingB: UInt8
    public let rangeB: UInt32
    public let offsetB: Int16
    public let samplesA: [Int32]
    public let samplesB: [Int32]
    public let reserved: UInt8
}
public struct Whoop5IMUVector: Codable, Sendable, Equatable {
    public let x: Int16
    public let y: Int16
    public let z: Int16
}
public struct Whoop5R21InertialRecord: Codable, Sendable, Equatable {
    public let accelerometerConfiguration: [UInt8]
    public let accelerometerSamples: [Whoop5IMUVector]
    public let gyroscopeConfiguration: [UInt8]
    public let gyroscopeSamples: [Whoop5IMUVector]
    public let timestampFractionRaw: UInt16
}
public struct Whoop5R26OpticalWindow: Codable, Sendable, Equatable {
    public let timestampWordRaw: UInt16
    public let burstCounter: UInt16
    public let rawBaseValue: UInt32
    public let reconstructedRawSamples: [Int64]
    public let motionSummaryRawBits: UInt32
    public let statusRaw: UInt16
    public let onWristSummaryRaw: UInt8
    public let signalAcceptanceRaw: UInt8
    public let paddingRaw: UInt8
}
public enum Whoop5HistoricalRecordPayload: Codable, Sendable, Equatable {
    case r18(Whoop5R18Summary)
    case r20([Whoop5R20OpticalBlock])
    case r21(Whoop5R21InertialRecord)
    case r26(Whoop5R26OpticalWindow)
    case opaque
}
public struct Whoop5HistoricalRecord: Codable, Sendable, Equatable {
    public let layout: UInt8
    public let header: Whoop5HistoricalRecordHeader?
    public let payload: Whoop5HistoricalRecordPayload
    public let rawFrame: [UInt8]
}

/// Structural parser for documented packet-47 R18/R20/R21/R26 shapes.
/// The shared reference baseline is 50.42.1.0; this is not proof of unchanged
/// layout availability on target firmware 50.41.1.0.
public enum Whoop5HistoricalRecordParser {
    private static let lengths: [UInt8: Int] = [18: 124, 20: 2_140, 21: 1_244, 26: 88]
    private static let r20Bases = [26, 448, 870, 1_292, 1_714]

    public static func parse(
        _ frame: Whoop5Frame,
        policy: Whoop5HistoricalDecodingPolicy = .referenceBaseline
    ) throws -> Whoop5HistoricalRecord {
        let verified: Whoop5Frame
        do { verified = try Whoop5FrameDecoder.decode(frame.rawBytes) }
        catch { throw Whoop5HistoricalRecordError.malformedFrame }
        guard verified.packetType == 47 else {
            throw Whoop5HistoricalRecordError.unsupportedPacketType(verified.packetType)
        }
        let b = verified.rawBytes
        guard b.count >= 11 else { throw Whoop5HistoricalRecordError.malformedFrame }
        let layout = b[9]
        guard let expected = lengths[layout], b.count == expected else {
            return Whoop5HistoricalRecord(layout: layout, header: nil, payload: .opaque, rawFrame: b)
        }
        let header = Whoop5HistoricalRecordHeader(
            layout: layout, marker: b[10], recordIndex: u32(b, 11), timestampSeconds: u32(b, 15)
        )
        let payload: Whoop5HistoricalRecordPayload
        switch layout {
        case 18: payload = .r18(try parseR18(b))
        case 20: payload = .r20(try parseR20(b))
        case 21: payload = .r21(try parseR21(b))
        case 26: payload = .r26(parseR26(b))
        default: payload = .opaque
        }
        return Whoop5HistoricalRecord(layout: layout, header: header, payload: payload, rawFrame: b)
    }

    private static func parseR18(_ b: [UInt8]) throws -> Whoop5R18Summary {
        let count = Int(b[23])
        guard count <= 4 else {
            throw Whoop5HistoricalRecordError.invalidCount(layout: 18, field: "rrCount", actual: count, maximum: 4)
        }
        let words = (0..<count).map { u16(b, 24 + $0 * 2) }
        let ms = words.filter { $0 > 0 }.map { (UInt32($0) * 1_000 + 512) / 1_024 }
        return Whoop5R18Summary(heartRateBPM: b[22], rrRawWords: words, rrIntervalsMilliseconds: ms, qualityFlagsRaw: b[36])
    }

    private static func parseR20(_ b: [UInt8]) throws -> [Whoop5R20OpticalBlock] {
        try r20Bases.map { base in
            let count = Int(b[base])
            guard count <= 50 else {
                throw Whoop5HistoricalRecordError.invalidCount(layout: 20, field: "opticalSlotCount", actual: count, maximum: 50)
            }
            let a = (0..<count).map { Int32(bitPattern: u32(b, base + 21 + $0 * 4)) }
            let c = (0..<count).map { Int32(bitPattern: u32(b, base + 221 + $0 * 4)) }
            return Whoop5R20OpticalBlock(
                validSampleCountPerSlot: UInt8(count),
                sourceA: b[base + 1], driveA: u16(b, base + 2),
                sourceB: b[base + 4], driveB: u16(b, base + 5),
                detectorRoutingA: b[base + 7], rangeA: u32(b, base + 8),
                offsetA: Int16(bitPattern: u16(b, base + 12)),
                detectorRoutingB: b[base + 14], rangeB: u32(b, base + 15),
                offsetB: Int16(bitPattern: u16(b, base + 19)),
                samplesA: a, samplesB: c, reserved: b[base + 421]
            )
        }
    }

    private static func parseR21(_ b: [UInt8]) throws -> Whoop5R21InertialRecord {
        let ac = Int(u16(b, 24)), gc = Int(u16(b, 630))
        guard ac <= 100 else {
            throw Whoop5HistoricalRecordError.invalidCount(layout: 21, field: "accelerometerCount", actual: ac, maximum: 100)
        }
        guard gc <= 100 else {
            throw Whoop5HistoricalRecordError.invalidCount(layout: 21, field: "gyroscopeCount", actual: gc, maximum: 100)
        }
        func vectors(_ count: Int, _ x: Int, _ y: Int, _ z: Int) -> [Whoop5IMUVector] {
            (0..<count).map { i in
                Whoop5IMUVector(
                    x: Int16(bitPattern: u16(b, x + i * 2)),
                    y: Int16(bitPattern: u16(b, y + i * 2)),
                    z: Int16(bitPattern: u16(b, z + i * 2))
                )
            }
        }
        return Whoop5R21InertialRecord(
            accelerometerConfiguration: [b[21], b[22], b[26], b[27], b[628]],
            accelerometerSamples: vectors(ac, 28, 228, 428),
            gyroscopeConfiguration: [b[632], b[633]],
            gyroscopeSamples: vectors(gc, 640, 840, 1_040),
            timestampFractionRaw: u16(b, 19)
        )
    }

    private static func parseR26(_ b: [UInt8]) -> Whoop5R26OpticalWindow {
        let base = u32(b, 23)
        var samples = [Int64(base)]
        for i in 0..<24 {
            let delta = Int16(bitPattern: u16(b, 27 + i * 2))
            samples.append(samples[samples.count - 1] + Int64(delta))
        }
        return Whoop5R26OpticalWindow(
            timestampWordRaw: u16(b, 19), burstCounter: u16(b, 21), rawBaseValue: base,
            reconstructedRawSamples: samples, motionSummaryRawBits: u32(b, 75),
            statusRaw: u16(b, 79), onWristSummaryRaw: b[81],
            signalAcceptanceRaw: b[82], paddingRaw: b[83]
        )
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }
}
