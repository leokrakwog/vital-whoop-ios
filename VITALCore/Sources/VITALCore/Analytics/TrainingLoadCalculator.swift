import Foundation

public struct HeartRateMinute: Codable, Sendable, Equatable {
    public var heartRateBPM: Double
    public var durationMinutes: Double

    public init(heartRateBPM: Double, durationMinutes: Double = 1) {
        self.heartRateBPM = heartRateBPM
        self.durationMinutes = durationMinutes
    }
}

public enum TrainingLoadCalculator {
    /// Edwards-style zone-weighted training load points.
    /// This is deliberately not mapped to WHOOP's 0–21 Strain scale.
    public static func edwardsLoad(minutes: [HeartRateMinute], maximumHeartRateBPM: Double) -> Double? {
        guard maximumHeartRateBPM > 0 else { return nil }
        var points = 0.0
        for sample in minutes where sample.heartRateBPM.isFinite && sample.durationMinutes > 0 {
            let percent = sample.heartRateBPM / maximumHeartRateBPM
            let zoneWeight: Double
            switch percent {
            case ..<0.50: zoneWeight = 0
            case ..<0.60: zoneWeight = 1
            case ..<0.70: zoneWeight = 2
            case ..<0.80: zoneWeight = 3
            case ..<0.90: zoneWeight = 4
            default: zoneWeight = 5
            }
            points += zoneWeight * sample.durationMinutes
        }
        return points
    }
}
