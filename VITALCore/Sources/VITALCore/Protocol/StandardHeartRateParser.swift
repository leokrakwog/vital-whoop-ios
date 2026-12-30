import Foundation

public enum StandardHeartRateError: Error, Equatable {
    case emptyMeasurement
    case truncatedMeasurement
}

/// RR encoding observed on a specific transport/profile.
public enum StandardHeartRateRRUnit: String, Codable, Sendable, Equatable {
    /// Bluetooth SIG unit: 1/1024-second ticks.
    case bluetoothSIG1024HzTicks
    /// Observed on WHOOP 5.0 firmware 50.41.1.0 over standard characteristic 0x2A37.
    case whoop5Milliseconds

    /// Returns a unit only for WHOOP 5 profiles with an observed, independently
    /// checked encoding. Unknown firmware/hardware combinations remain unverified.
    public static func whoop5Profile(
        firmwareRevision: String?,
        hardwareRevision: String?
    ) -> StandardHeartRateRRUnit? {
        let firmware = firmwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hardware = hardwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch firmware {
        case "50.44.1.0":
            guard hardware == "WG50_r45" else { return nil }
            return .bluetoothSIG1024HzTicks
        case "50.41.1.0":
            return .whoop5Milliseconds
        default:
            return nil
        }
    }
}

public struct StandardHeartRateMeasurement: Sendable, Equatable {
    public let heartRateBPM: Int
    public let rrIntervalsMilliseconds: [Double]
    /// Original unsigned little-endian RR words, retained for auditability.
    public let rrRawWords: [UInt16]
    public let rrIntervalUnit: StandardHeartRateRRUnit
    public let sensorContactSupported: Bool
    public let sensorContactDetected: Bool?
    public let energyExpendedKiloJoules: Int?

    public init(
        heartRateBPM: Int,
        rrIntervalsMilliseconds: [Double],
        sensorContactSupported: Bool,
        sensorContactDetected: Bool?,
        energyExpendedKiloJoules: Int?,
        rrRawWords: [UInt16] = [],
        rrIntervalUnit: StandardHeartRateRRUnit = .bluetoothSIG1024HzTicks
    ) {
        self.heartRateBPM = heartRateBPM
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
        self.rrRawWords = rrRawWords
        self.rrIntervalUnit = rrIntervalUnit
        self.sensorContactSupported = sensorContactSupported
        self.sensorContactDetected = sensorContactDetected
        self.energyExpendedKiloJoules = energyExpendedKiloJoules
    }
}

/// Parser for the Bluetooth SIG Heart Rate Measurement characteristic (0x2A37).
/// Default behavior follows the BLE specification. WHOOP 5 callers should select a unit
/// only through the firmware-gated profile resolver above; unknown profiles must not
/// feed RR values into analytics.
public enum StandardHeartRateParser {
    public static func parse(
        _ bytes: [UInt8],
        rrIntervalUnit: StandardHeartRateRRUnit = .bluetoothSIG1024HzTicks
    ) throws -> StandardHeartRateMeasurement {
        guard let flags = bytes.first else { throw StandardHeartRateError.emptyMeasurement }
        var cursor = 1

        let usesUInt16 = (flags & 0x01) != 0
        let heartRate: Int
        if usesUInt16 {
            guard bytes.count >= cursor + 2 else { throw StandardHeartRateError.truncatedMeasurement }
            heartRate = Int(bytes[cursor]) | (Int(bytes[cursor + 1]) << 8)
            cursor += 2
        } else {
            guard bytes.count >= cursor + 1 else { throw StandardHeartRateError.truncatedMeasurement }
            heartRate = Int(bytes[cursor])
            cursor += 1
        }

        let contactSupported = (flags & 0x04) != 0
        let contactDetected: Bool? = contactSupported ? ((flags & 0x02) != 0) : nil

        var energy: Int?
        if (flags & 0x08) != 0 {
            guard bytes.count >= cursor + 2 else { throw StandardHeartRateError.truncatedMeasurement }
            energy = Int(bytes[cursor]) | (Int(bytes[cursor + 1]) << 8)
            cursor += 2
        }

        var rr: [Double] = []
        var rawWords: [UInt16] = []
        if (flags & 0x10) != 0 {
            guard (bytes.count - cursor).isMultiple(of: 2) else {
                throw StandardHeartRateError.truncatedMeasurement
            }
            while cursor + 1 < bytes.count {
                let raw = UInt16(bytes[cursor]) | (UInt16(bytes[cursor + 1]) << 8)
                rawWords.append(raw)
                let milliseconds: Double
                switch rrIntervalUnit {
                case .bluetoothSIG1024HzTicks:
                    milliseconds = Double(raw) * 1_000.0 / 1_024.0
                case .whoop5Milliseconds:
                    milliseconds = Double(raw)
                }
                rr.append(milliseconds)
                cursor += 2
            }
        }

        return StandardHeartRateMeasurement(
            heartRateBPM: heartRate,
            rrIntervalsMilliseconds: rr,
            sensorContactSupported: contactSupported,
            sensorContactDetected: contactDetected,
            energyExpendedKiloJoules: energy,
            rrRawWords: rawWords,
            rrIntervalUnit: rrIntervalUnit
        )
    }
}
