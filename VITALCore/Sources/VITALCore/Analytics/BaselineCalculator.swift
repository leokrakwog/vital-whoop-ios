import Foundation

/// Builds a personal baseline from completed days strictly before `endingBefore`.
/// Each metric is summarized independently because wearable data coverage can differ
/// between HRV, resting heart rate and respiratory rate.
public enum BaselineCalculator {
    public static let defaultWindowDays = 28
    public static let minimumSamples = 7


    /// Reports per-metric coverage using the same completed-day window as calculate().
    /// Demo records, the current incomplete day, invalid values and duplicate calendar
    /// days are excluded. Confidence is a transparent sample-count tier, not a clinical
    /// confidence interval or a claim that the wearable signal is accurate.
    public static func assess(
        from snapshots: [DailySnapshot],
        endingBefore date: Date,
        windowDays: Int = BaselineCalculator.defaultWindowDays,
        calendar: Calendar = .current
    ) -> PersonalBaselineAssessment {
        let safeWindow = max(1, windowDays)
        let end = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: -safeWindow, to: end)
            ?? end.addingTimeInterval(-Double(safeWindow) * 86_400)
        let eligible = snapshots.filter { snapshot in
            let day = calendar.startOfDay(for: snapshot.date)
            return day >= start && day < end && snapshot.origin != .demo
        }

        func coverage(
            value: (DailySnapshot) -> Double?,
            count: (DailySnapshot) -> Int,
            valid: (Double) -> Bool
        ) -> MetricBaselineCoverage {
            var days = Set<Date>()
            for snapshot in eligible {
                guard count(snapshot) > 0,
                      let metric = value(snapshot),
                      metric.isFinite, valid(metric) else { continue }
                days.insert(calendar.startOfDay(for: snapshot.date))
            }
            let sampleCount = days.count
            let confidence: ConfidenceLevel = sampleCount >= 21 ? .high :
                (sampleCount >= 14 ? .medium : .low)
            return MetricBaselineCoverage(
                sampleCount: sampleCount,
                windowDays: safeWindow,
                confidence: confidence
            )
        }

        return PersonalBaselineAssessment(
            hrvRMSSD: coverage(
                value: { $0.hrvRMSSDMilliseconds },
                count: { $0.sampleCounts.hrvWindows },
                valid: { (1...300).contains($0) }
            ),
            restingHeartRate: coverage(
                value: { $0.restingHeartRateBPM },
                count: { $0.sampleCounts.restingHeartRateNights },
                valid: { (25...150).contains($0) }
            ),
            respiratoryRate: coverage(
                value: { $0.respiratoryRatePerMinute },
                count: { $0.sampleCounts.respiratoryRateNights },
                valid: { (4...60).contains($0) }
            ),
            windowDays: safeWindow
        )
    }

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
