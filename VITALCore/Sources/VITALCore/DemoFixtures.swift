import Foundation

public enum DemoFixtures {
    public static func today(calendar: Calendar = .current, now: Date = .now) -> (DailySnapshot, PersonalBaseline) {
        let startOfDay = calendar.startOfDay(for: now)
        let sleep = SleepSummary(
            timeInBedMinutes: 492,
            asleepMinutes: 456,
            efficiencyPercent: 92.7,
            stages: [
                .init(stage: .deep, durationMinutes: 92),
                .init(stage: .light, durationMinutes: 232),
                .init(stage: .rem, durationMinutes: 132),
                .init(stage: .awake, durationMinutes: 36)
            ]
        )
        let snapshot = DailySnapshot(
            date: startOfDay,
            hrvRMSSDMilliseconds: 58.4,
            restingHeartRateBPM: 51,
            respiratoryRatePerMinute: 14.2,
            averageHeartRateBPM: 67,
            estimatedStrain: 11.8,
            sleep: sleep,
            sampleCounts: .init(hrvWindows: 5, restingHeartRateNights: 1, respiratoryRateNights: 1),
            origin: .demo
        )
        let baseline = PersonalBaseline(
            hrvRMSSD: .init(mean: 54, standardDeviation: 9, sampleCount: 21),
            restingHeartRate: .init(mean: 55, standardDeviation: 3, sampleCount: 21),
            respiratoryRate: .init(mean: 14.8, standardDeviation: 0.8, sampleCount: 21),
            windowDays: 28
        )
        return (snapshot, baseline)
    }

    public static func trailingSnapshots(calendar: Calendar = .current, now: Date = .now) -> [DailySnapshot] {
        let values: [(Double, Double, Double, Double)] = [
            (49, 56, 15.0, 7.2), (51, 55, 14.8, 8.4), (47, 57, 15.1, 10.1),
            (53, 54, 14.9, 9.2), (55, 54, 14.7, 11.0), (52, 55, 14.8, 12.2),
            (57, 53, 14.5, 10.4), (58.4, 51, 14.2, 11.8)
        ]
        return values.enumerated().compactMap { index, tuple in
            guard let date = calendar.date(byAdding: .day, value: index - (values.count - 1), to: calendar.startOfDay(for: now)) else { return nil }
            return DailySnapshot(
                date: date,
                hrvRMSSDMilliseconds: tuple.0,
                restingHeartRateBPM: tuple.1,
                respiratoryRatePerMinute: tuple.2,
                estimatedStrain: tuple.3,
                sampleCounts: .init(hrvWindows: 4, restingHeartRateNights: 1, respiratoryRateNights: 1),
                origin: .demo
            )
        }
    }
}
