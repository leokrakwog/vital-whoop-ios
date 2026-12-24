import XCTest
@testable import VITALCore

final class BaselineAssessmentTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func snapshot(
        daysAgo: Int,
        hrv: Double? = 50,
        rhr: Double? = 55,
        respiratory: Double? = 15,
        origin: DataOrigin = .whoop,
        counts: MetricSampleCounts = .init(hrvWindows: 1, restingHeartRateNights: 1, respiratoryRateNights: 1),
        endingAt end: Date
    ) -> DailySnapshot {
        DailySnapshot(
            date: calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: end))!,
            hrvRMSSDMilliseconds: hrv,
            restingHeartRateBPM: rhr,
            respiratoryRatePerMinute: respiratory,
            sampleCounts: counts,
            origin: origin
        )
    }

    func testCoverageConfidenceUsesSevenFourteenAndTwentyOneCompletedDays() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshots = (1...21).map { snapshot(daysAgo: $0, endingAt: end) }
        let assessment = BaselineCalculator.assess(from: snapshots, endingBefore: end, calendar: calendar)

        XCTAssertEqual(assessment.hrvRMSSD.sampleCount, 21)
        XCTAssertEqual(assessment.hrvRMSSD.confidence, .high)
        XCTAssertEqual(assessment.restingHeartRate.confidence, .high)
        XCTAssertEqual(assessment.respiratoryRate.confidence, .high)
        XCTAssertEqual(assessment.hrvRMSSD.coveragePercent, 75, accuracy: 0.001)
    }

    func testSevenAndFourteenDaysMapToInitialAndMediumConfidence() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let seven = (1...7).map { snapshot(daysAgo: $0, endingAt: end) }
        let fourteen = (1...14).map { snapshot(daysAgo: $0, endingAt: end) }

        let first = BaselineCalculator.assess(from: seven, endingBefore: end, calendar: calendar)
        let second = BaselineCalculator.assess(from: fourteen, endingBefore: end, calendar: calendar)

        XCTAssertTrue(first.hrvRMSSD.isReady)
        XCTAssertEqual(first.hrvRMSSD.confidence, .low)
        XCTAssertEqual(second.hrvRMSSD.confidence, .medium)
    }

    func testMetricsHaveIndependentCoverageAndInvalidDaysAreExcluded() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshots = (1...10).map { day in
            snapshot(
                daysAgo: day,
                hrv: day <= 8 ? 50 : nil,
                rhr: day <= 5 ? 55 : nil,
                respiratory: day <= 10 ? 15 : 90,
                counts: .init(hrvWindows: day <= 8 ? 1 : 0,
                              restingHeartRateNights: day <= 5 ? 1 : 0,
                              respiratoryRateNights: 1),
                endingAt: end
            )
        }
        let result = BaselineCalculator.assess(from: snapshots, endingBefore: end, calendar: calendar)

        XCTAssertEqual(result.hrvRMSSD.sampleCount, 8)
        XCTAssertEqual(result.restingHeartRate.sampleCount, 5)
        XCTAssertEqual(result.respiratoryRate.sampleCount, 0)
        XCTAssertTrue(result.hrvRMSSD.isReady)
        XCTAssertFalse(result.restingHeartRate.isReady)
        XCTAssertFalse(result.respiratoryRate.isReady)
    }

    func testDemoCurrentDayAndDuplicateDaysDoNotIncreaseCoverage() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let sevenDays = (1...6).map { snapshot(daysAgo: $0, endingAt: end) }
        let duplicate = snapshot(daysAgo: 1, endingAt: end)
        let demo = snapshot(daysAgo: 7, origin: .demo, endingAt: end)
        let today = DailySnapshot(
            date: calendar.startOfDay(for: end),
            hrvRMSSDMilliseconds: 60,
            sampleCounts: .init(hrvWindows: 1),
            origin: .whoop
        )
        let result = BaselineCalculator.assess(
            from: sevenDays + [duplicate, demo, today],
            endingBefore: end,
            calendar: calendar
        )

        XCTAssertEqual(result.hrvRMSSD.sampleCount, 6)
        XCTAssertFalse(result.hrvRMSSD.isReady)
    }

    func testInsufficientCoverageNeverReportsReady() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshots = (1...6).map { snapshot(daysAgo: $0, endingAt: end) }
        let result = BaselineCalculator.assess(from: snapshots, endingBefore: end, calendar: calendar)

        XCTAssertEqual(result.hrvRMSSD.sampleCount, 6)
        XCTAssertEqual(result.hrvRMSSD.confidence, .low)
        XCTAssertFalse(result.hrvRMSSD.isReady)
    }
}
