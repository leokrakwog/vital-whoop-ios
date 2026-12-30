import Foundation

/// Selects which historical packet-47 layouts may be interpreted on-device.
public enum Whoop5HistoricalDecodingPolicy: Sendable, Equatable {
    case opaqueOnly
    case referenceBaseline
    /// Target-specific allowlist backed by a physical 50.44.1.0 / WG50_r45 capture.
    /// Only the exact R18 envelope is enabled; all other layouts remain opaque.
    case firmware504410R18
    /// Adds the physically observed R26 envelope; optical data remains raw-only.
    case firmware504410R18R26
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
/// WHOOP 5 R18 band byte at frame offset 81. Coarse diagnostic only, not sleep staging.
public struct Whoop5R18BandState: Codable, Sendable, Equatable {
    public let rawByte: UInt8
    /// Bits 4–5: 0 wake / 1 still / 2 asleep / 3 up.
    public var sleepStateRaw: UInt8 { (rawByte >> 4) & 0x03 }
    /// Bits 0–1: on-wrist/validity code; individual meanings remain raw.
    public var onWristValidityRaw: UInt8 { rawByte & 0x03 }
    /// Bits 2–3: raw wake-quality code.
    public var wakeQualityRaw: UInt8 { (rawByte >> 2) & 0x03 }
    /// Bits 6–7: reserved/unknown in current captures.
    public var reservedBitsRaw: UInt8 { (rawByte >> 6) & 0x03 }
    public init(rawByte: UInt8) { self.rawByte = rawByte }
}

public struct Whoop5R18Summary: Codable, Sendable, Equatable {
    public let heartRateBPM: UInt8
    public let rrRawWords: [UInt16]
    public let rrIntervalsMilliseconds: [UInt32]
    public let qualityFlagsRaw: UInt8
    public let bandState: Whoop5R18BandState?

    // Optional backing fields keep previously persisted Codable rows readable while raw frames migrate.
    public let dynamicAccelerationGRaw: Float?
    public let gravityXGRaw: Float?
    public let gravityYGRaw: Float?
    public let gravityZGRaw: Float?
    public let stepCounterRaw: UInt16?
    public let cadenceRaw: UInt16?
    public let hardwareStepCounterRaw: UInt16?
    public let activityClassRaw: UInt8?
    public let auxiliaryTemperature1Raw: Int16?
    public let auxiliaryTemperature2Raw: Int16?
    public let skinTemperatureRaw: UInt16?
    /// Byte 82 is retained as an experimental/status value; it is not emitted as SpO2.
    public let spo2StatusRaw: UInt8?

    public var bandSleepStateRaw: UInt8? { bandState?.sleepStateRaw }
    public var onWristValidityRaw: UInt8? { bandState?.onWristValidityRaw }
    public var wakeQualityRaw: UInt8? { bandState?.wakeQualityRaw }

    public var skinTemperatureCelsius: Double? {
        guard let raw = skinTemperatureRaw else { return nil }
        let value = Double(raw) / 100
        return (5...45).contains(value) ? value : nil
    }
    public var auxiliaryTemperature1Celsius: Double? {
        guard let raw = auxiliaryTemperature1Raw else { return nil }
        let value = Double(raw) / 10
        return (0...60).contains(value) ? value : nil
    }
    public var auxiliaryTemperature2Celsius: Double? {
        guard let raw = auxiliaryTemperature2Raw else { return nil }
        let value = Double(raw) / 10
        return (0...60).contains(value) ? value : nil
    }
    public var dynamicAccelerationG: Double? {
        guard let raw = dynamicAccelerationGRaw, raw.isFinite else { return nil }
        return Double(raw)
    }
    public var gravityMagnitudeG: Double? {
        guard let x = gravityXGRaw, let y = gravityYGRaw, let z = gravityZGRaw,
              x.isFinite, y.isFinite, z.isFinite else { return nil }
        let dx = Double(x), dy = Double(y), dz = Double(z)
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    public init(
        heartRateBPM: UInt8, rrRawWords: [UInt16], rrIntervalsMilliseconds: [UInt32],
        qualityFlagsRaw: UInt8, bandState: Whoop5R18BandState? = nil,
        dynamicAccelerationGRaw: Float? = nil,
        gravityXGRaw: Float? = nil, gravityYGRaw: Float? = nil, gravityZGRaw: Float? = nil,
        stepCounterRaw: UInt16? = nil, cadenceRaw: UInt16? = nil,
        hardwareStepCounterRaw: UInt16? = nil, activityClassRaw: UInt8? = nil,
        auxiliaryTemperature1Raw: Int16? = nil, auxiliaryTemperature2Raw: Int16? = nil,
        skinTemperatureRaw: UInt16? = nil, spo2StatusRaw: UInt8? = nil
    ) {
        self.heartRateBPM = heartRateBPM
        self.rrRawWords = rrRawWords
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
        self.qualityFlagsRaw = qualityFlagsRaw
        self.bandState = bandState
        self.dynamicAccelerationGRaw = dynamicAccelerationGRaw
        self.gravityXGRaw = gravityXGRaw
        self.gravityYGRaw = gravityYGRaw
        self.gravityZGRaw = gravityZGRaw
        self.stepCounterRaw = stepCounterRaw
        self.cadenceRaw = cadenceRaw
        self.hardwareStepCounterRaw = hardwareStepCounterRaw
        self.activityClassRaw = activityClassRaw
        self.auxiliaryTemperature1Raw = auxiliaryTemperature1Raw
        self.auxiliaryTemperature2Raw = auxiliaryTemperature2Raw
        self.skinTemperatureRaw = skinTemperatureRaw
        self.spo2StatusRaw = spo2StatusRaw
    }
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

/// Raw waveform data for historical layouts R16/R17. No clinical interpretation is applied.
public struct Whoop5ECGWaveform: Codable, Sendable, Equatable {
    public let isRaw18Bit: Bool
    public let qualityRaw: UInt8
    public let stateBitsRaw: UInt8
    public let sampleCount: UInt16
    public let samplesRaw: [Int32]
    public let sampleFlagBit6: [UInt8]
    public let sampleFlagBit7: [UInt8]
    public let leadCountRaw: UInt8
    public let leadIRaw: [Int16]
    public let leadQRaw: [Int16]
}

/// Historical R22 queued-channel data; channel/version metadata remain raw.
public struct Whoop5R22QueuedChannel: Codable, Sendable, Equatable {
    public let innerVersionRaw: UInt8
    public let innerSubversionRaw: UInt8
    public let channelRaw: UInt8?
    public let metadataRaw: UInt16?
    public let sampleBitsRaw: [UInt32]
}

public enum Whoop5HistoricalRecordPayload: Codable, Sendable, Equatable {
    case ecg(Whoop5ECGWaveform)
    case r18(Whoop5R18Summary)
    case r20([Whoop5R20OpticalBlock])
    case r21(Whoop5R21InertialRecord)
    case r22(Whoop5R22QueuedChannel)
    case r26(Whoop5R26OpticalWindow)
    case opaque
}
public struct Whoop5HistoricalRecord: Codable, Sendable, Equatable {
    public let layout: UInt8
    public let header: Whoop5HistoricalRecordHeader?
    public let payload: Whoop5HistoricalRecordPayload
    public let rawFrame: [UInt8]
}

/// Structural parser for reference packet-47 R16/R17/R18/R20/R21/R22/R26 layouts.
/// The target-specific 50.44.1.0 policy enables only the observed R18 envelope;
/// RR word semantics remain diagnostic and are not an analytics input.
public enum Whoop5HistoricalRecordParser {
    private static let lengths: [UInt8: Int] = [
        16: 1_584, 17: 240, 18: 124, 20: 2_140,
        21: 1_244, 22: 188, 26: 88
    ]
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
        guard policy != .opaqueOnly else {
            return Whoop5HistoricalRecord(layout: layout, header: nil, payload: .opaque, rawFrame: b)
        }
        if policy == .firmware504410R18 && (layout != 18 || b[10] != 0x80) {
            return Whoop5HistoricalRecord(layout: layout, header: nil, payload: .opaque, rawFrame: b)
        }
        if policy == .firmware504410R18R26 &&
            (![18, 26].contains(Int(layout)) || b[10] != 0x80) {
            return Whoop5HistoricalRecord(layout: layout, header: nil, payload: .opaque, rawFrame: b)
        }
        guard let expected = lengths[layout], b.count == expected else {
            return Whoop5HistoricalRecord(layout: layout, header: nil, payload: .opaque, rawFrame: b)
        }
        let header = Whoop5HistoricalRecordHeader(
            layout: layout, marker: b[10], recordIndex: u32(b, 11), timestampSeconds: u32(b, 15)
        )
        let payload: Whoop5HistoricalRecordPayload
        switch layout {
        case 16, 17: payload = .ecg(try parseECG(b, layout: layout))
        case 18: payload = .r18(try parseR18(b))
        case 20: payload = .r20(try parseR20(b))
        case 21: payload = .r21(try parseR21(b))
        case 22: payload = .r22(parseR22(b))
        case 26: payload = .r26(parseR26(b))
        default: payload = .opaque
        }
        return Whoop5HistoricalRecord(layout: layout, header: header, payload: payload, rawFrame: b)
    }

    private static func parseECG(_ b: [UInt8], layout: UInt8) throws -> Whoop5ECGWaveform {
        let isRaw = layout == 16
        let count = Int(u16(b, 32))
        let maximum = isRaw ? 500 : 100
        guard count <= maximum else {
            throw Whoop5HistoricalRecordError.invalidCount(
                layout: layout, field: "sampleCount", actual: count, maximum: maximum
            )
        }

        var samples = [Int32]()
        var flag6 = [UInt8]()
        var flag7 = [UInt8]()
        var leadCountRaw: UInt8 = 0
        var leadI = [Int16]()
        var leadQ = [Int16]()

        if isRaw {
            samples.reserveCapacity(count)
            flag6.reserveCapacity(count)
            flag7.reserveCapacity(count)
            for index in 0..<count {
                let offset = 34 + index * 3
                let encoded = (Int32(b[offset] & 0x03) << 16)
                    | (Int32(b[offset + 1]) << 8)
                    | Int32(b[offset + 2])
                samples.append(encoded >= 131_072 ? encoded - 262_144 : encoded)
                flag6.append((b[offset] >> 6) & 1)
                flag7.append((b[offset] >> 7) & 1)
            }

            leadCountRaw = b[1_534]
            let leadCount = min(Int(leadCountRaw), 11)
            leadI = (0..<leadCount).map { Int16(bitPattern: u16(b, 1_535 + $0 * 2)) }
            leadQ = (0..<leadCount).map { Int16(bitPattern: u16(b, 1_557 + $0 * 2)) }
        } else {
            samples = (0..<count).map { Int32(Int16(bitPattern: u16(b, 34 + $0 * 2))) }
        }

        return Whoop5ECGWaveform(
            isRaw18Bit: isRaw,
            qualityRaw: b[21],
            stateBitsRaw: b[22],
            sampleCount: UInt16(count),
            samplesRaw: samples,
            sampleFlagBit6: flag6,
            sampleFlagBit7: flag7,
            leadCountRaw: leadCountRaw,
            leadIRaw: leadI,
            leadQRaw: leadQ
        )
    }

    private static func parseR22(_ b: [UInt8]) -> Whoop5R22QueuedChannel {
        let version = b[21]
        let subversion = b[22]
        guard version == 9 else {
            return Whoop5R22QueuedChannel(
                innerVersionRaw: version,
                innerSubversionRaw: subversion,
                channelRaw: nil,
                metadataRaw: nil,
                sampleBitsRaw: []
            )
        }

        var values = [Int64(u32(b, 31))]
        values.reserveCapacity(50)
        for index in 0..<49 {
            let delta = Int16(bitPattern: u16(b, 35 + index * 2))
            values.append(values[values.count - 1] + Int64(delta))
        }
        return Whoop5R22QueuedChannel(
            innerVersionRaw: version,
            innerSubversionRaw: subversion,
            channelRaw: b[141],
            metadataRaw: u16(b, 137),
            sampleBitsRaw: values.map { UInt32(truncatingIfNeeded: $0) }
        )
    }

    private static func parseR18(_ b: [UInt8]) throws -> Whoop5R18Summary {
        let count = Int(b[23])
        guard count <= 4 else {
            throw Whoop5HistoricalRecordError.invalidCount(layout: 18, field: "rrCount", actual: count, maximum: 4)
        }
        let words = (0..<count).map { u16(b, 24 + $0 * 2) }
        let ms = words.filter { $0 > 0 }.map { UInt32($0) }
        return Whoop5R18Summary(
            heartRateBPM: b[22], rrRawWords: words, rrIntervalsMilliseconds: ms,
            qualityFlagsRaw: b[36],
            bandState: Whoop5R18BandState(rawByte: b[81]),
            dynamicAccelerationGRaw: f32(b, 41),
            gravityXGRaw: f32(b, 45),
            gravityYGRaw: f32(b, 49),
            gravityZGRaw: f32(b, 53),
            stepCounterRaw: u16(b, 57),
            cadenceRaw: u16(b, 59),
            hardwareStepCounterRaw: u16(b, 61),
            activityClassRaw: b[63],
            auxiliaryTemperature1Raw: Int16(bitPattern: u16(b, 69)),
            auxiliaryTemperature2Raw: Int16(bitPattern: u16(b, 71)),
            skinTemperatureRaw: u16(b, 73),
            spo2StatusRaw: b[82]
        )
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
    private static func f32(_ b: [UInt8], _ i: Int) -> Float {
        Float(bitPattern: u32(b, i))
    }
}
