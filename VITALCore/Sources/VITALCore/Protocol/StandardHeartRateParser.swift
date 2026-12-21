import Foundation

public enum StandardHeartRateError: Error, Equatable {
    case emptyMeasurement
    case truncatedMeasurement
}

public struct StandardHeartRateMeasurement: Sendable, Equatable {
    public let heartRateBPM: Int
    public let rrIntervalsMilliseconds: [Double]
    public let sensorContactSupported: Bool
    public let sensorContactDetected: Bool?
    public let energyExpendedKiloJoules: Int?

    public init(heartRateBPM: Int, rrIntervalsMilliseconds: [Double], sensorContactSupported: Bool,
                sensorContactDetected: Bool?, energyExpendedKiloJoules: Int?) {
        self.heartRateBPM = heartRateBPM
        self.rrIntervalsMilliseconds = rrIntervalsMilliseconds
        self.sensorContactSupported = sensorContactSupported
        self.sensorContactDetected = sensorContactDetected
        self.energyExpendedKiloJoules = energyExpendedKiloJoules
    }
}

/// Parser for the Bluetooth SIG Heart Rate Measurement characteristic (0x2A37).
/// RR values are converted from 1/1024-second units into milliseconds.
public enum StandardHeartRateParser {
    public static func parse(_ bytes: [UInt8]) throws -> StandardHeartRateMeasurement {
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
        if (flags & 0x10) != 0 {
            guard (bytes.count - cursor).isMultiple(of: 2) else {
                throw StandardHeartRateError.truncatedMeasurement
            }
            while cursor + 1 < bytes.count {
                let raw = UInt16(bytes[cursor]) | (UInt16(bytes[cursor + 1]) << 8)
                rr.append(Double(raw) * 1_000.0 / 1_024.0)
                cursor += 2
            }
        }

        return StandardHeartRateMeasurement(
            heartRateBPM: heartRate,
            rrIntervalsMilliseconds: rr,
            sensorContactSupported: contactSupported,
            sensorContactDetected: contactDetected,
            energyExpendedKiloJoules: energy
        )
    }
}
