import Foundation

/// Descriptive coverage of supported WHOOP 5 R18 sensor fields. Does not derive disease,
/// core temperature, sleep stages or SpO2 from the raw values.
public struct Whoop5R18SensorDiagnostics: Codable, Sendable, Equatable {
    public let recordCount: Int
    public let skinTemperatureCount: Int
    public let medianSkinTemperatureCelsius: Double?
    public let medianAuxiliaryTemperature1Celsius: Double?
    public let medianAuxiliaryTemperature2Celsius: Double?
    public let medianDynamicAccelerationG: Double?
    public let medianGravityMagnitudeG: Double?
    public let latestStepCounterRaw: UInt16?
    public let latestHardwareStepCounterRaw: UInt16?
    public let latestCadenceRaw: UInt16?
    public let nonzeroByte82Count: Int
    public let firstSampleAt: Date?
    public let lastSampleAt: Date?

    public init(
        recordCount: Int,
        skinTemperatureCount: Int,
        medianSkinTemperatureCelsius: Double?,
        medianAuxiliaryTemperature1Celsius: Double?,
        medianAuxiliaryTemperature2Celsius: Double?,
        medianDynamicAccelerationG: Double?,
        medianGravityMagnitudeG: Double?,
        latestStepCounterRaw: UInt16?,
        latestHardwareStepCounterRaw: UInt16?,
        latestCadenceRaw: UInt16?,
        nonzeroByte82Count: Int,
        firstSampleAt: Date?,
        lastSampleAt: Date?
    ) {
        self.recordCount = max(0, recordCount)
        self.skinTemperatureCount = max(0, skinTemperatureCount)
        self.medianSkinTemperatureCelsius = medianSkinTemperatureCelsius
        self.medianAuxiliaryTemperature1Celsius = medianAuxiliaryTemperature1Celsius
        self.medianAuxiliaryTemperature2Celsius = medianAuxiliaryTemperature2Celsius
        self.medianDynamicAccelerationG = medianDynamicAccelerationG
        self.medianGravityMagnitudeG = medianGravityMagnitudeG
        self.latestStepCounterRaw = latestStepCounterRaw
        self.latestHardwareStepCounterRaw = latestHardwareStepCounterRaw
        self.latestCadenceRaw = latestCadenceRaw
        self.nonzeroByte82Count = max(0, nonzeroByte82Count)
        self.firstSampleAt = firstSampleAt
        self.lastSampleAt = lastSampleAt
    }
}

public enum Whoop5R18SensorAnalyzer {
    public static func analyze(records: [StoredWhoopHistoricalRecord]) -> Whoop5R18SensorDiagnostics? {
        let r18 = records.compactMap { record -> (StoredWhoopHistoricalRecord, Whoop5R18Summary)? in
            guard record.layout == 18, case .r18(let summary) = record.payload else { return nil }
            return (record, summary)
        }
        guard !r18.isEmpty else { return nil }

        func median(_ values: [Double]) -> Double? {
            let sorted = values.filter(\.isFinite).sorted()
            guard !sorted.isEmpty else { return nil }
            let middle = sorted.count / 2
            if sorted.count.isMultiple(of: 2) {
                return (sorted[middle - 1] + sorted[middle]) / 2
            }
            return sorted[middle]
        }
        let summaries = r18.map(\.1)
        let dated = r18.sorted {
            ($0.0.timestampSeconds ?? 0) < ($1.0.timestampSeconds ?? 0)
        }
        let latest = dated.last?.1
        let timestamps = r18.compactMap { $0.0.timestampSeconds }
            .map { Date(timeIntervalSince1970: TimeInterval($0)) }

        let skin = summaries.compactMap(\.skinTemperatureCelsius)
        return Whoop5R18SensorDiagnostics(
            recordCount: r18.count,
            skinTemperatureCount: skin.count,
            medianSkinTemperatureCelsius: median(skin),
            medianAuxiliaryTemperature1Celsius: median(summaries.compactMap(\.auxiliaryTemperature1Celsius)),
            medianAuxiliaryTemperature2Celsius: median(summaries.compactMap(\.auxiliaryTemperature2Celsius)),
            medianDynamicAccelerationG: median(summaries.compactMap(\.dynamicAccelerationG)),
            medianGravityMagnitudeG: median(summaries.compactMap(\.gravityMagnitudeG)),
            latestStepCounterRaw: latest?.stepCounterRaw,
            latestHardwareStepCounterRaw: latest?.hardwareStepCounterRaw,
            latestCadenceRaw: latest?.cadenceRaw,
            nonzeroByte82Count: summaries.filter { ($0.spo2StatusRaw ?? 0) != 0 }.count,
            firstSampleAt: timestamps.min(),
            lastSampleAt: timestamps.max()
        )
    }
}
