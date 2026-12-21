import Foundation

/// Builds a personal baseline from completed days strictly before `endingBefore`.
/// Each metric is summarized independently because wearable data coverage can differ
/// between HRV, resting heart rate and respiratory rate.
public enum BaselineCalculator {
    public static let defaultWindowDays = 28
    public static let minimumSamples = 7

    public static func calculate(
        from snapshots: [DailySnapshot],
        endingBefore date: Date,
        windowDays: Int = defaultWindowDays,
        calendar: Calendar = .current,
        minimumSamples: Int = BaselineCalculator.minimumSamples
    ) -> PersonalBaseline {
        let safeWindow = max(1, windowDays)
        let safeMinimum = max(2, minimumSamples)
        let end = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: -safeWindow, to: end) else {
            return PersonalBaseline(windowDays: safeWindow)
        }

        let eligible = snapshots.filter { snapshot in
            let day = calendar.startOfDay(for: snapshot.date)
            return day >= start && day < end && snapshot.origin != .demo
        }

        let hrvValues = eligible.compactMap { snapshot -> Double? in
            guard snapshot.sampleCounts.hrvWindows > 0,
                  let value = snapshot.hrvRMSSDMilliseconds,
                  value.isFinite, (1...300).contains(value) else { return nil }
            return value
        }
        let restingValues = eligible.compactMap { snapshot -> Double? in
            guard snapshot.sampleCounts.restingHeartRateNights > 0,
                  let value = snapshot.restingHeartRateBPM,
                  value.isFinite, (25...150).contains(value) else { return nil }
            return value
        }
        let respiratoryValues = eligible.compactMap { snapshot -> Double? in
            guard snapshot.sampleCounts.respiratoryRateNights > 0,
                  let value = snapshot.respiratoryRatePerMinute,
                  value.isFinite, (4...60).contains(value) else { return nil }
            return value
        }

        return PersonalBaseline(
            hrvRMSSD: summarize(hrvValues, minimumSamples: safeMinimum),
            restingHeartRate: summarize(restingValues, minimumSamples: safeMinimum),
            respiratoryRate: summarize(respiratoryValues, minimumSamples: safeMinimum),
            windowDays: safeWindow
        )
    }

    private static func summarize(_ values: [Double], minimumSamples: Int) -> MetricBaseline? {
        guard values.count >= minimumSamples else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let squaredDeviations = values.reduce(0.0) { partial, value in
            let delta = value - mean
            return partial + delta * delta
        }
        // Sample standard deviation (Bessel correction).
        let standardDeviation = sqrt(squaredDeviations / Double(values.count - 1))
        return MetricBaseline(mean: mean, standardDeviation: standardDeviation, sampleCount: values.count)
    }
}
