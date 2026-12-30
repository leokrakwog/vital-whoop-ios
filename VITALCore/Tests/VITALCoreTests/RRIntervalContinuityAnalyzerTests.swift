import XCTest
@testable import VITALCore

final class RRIntervalContinuityAnalyzerTests: XCTestCase {
    private func sample(
        _ timestamp: TimeInterval,
        value: Double = 800,
        quality: SampleQuality = .accepted,
        deviceID: String = "strap-A",
        sequence: Int
    ) -> PhysiologicalSample {
        PhysiologicalSample(
            timestamp: Date(timeIntervalSince1970: timestamp),
            kind: .rrIntervalMilliseconds,
            value: value,
            unit: "ms",
            origin: .whoop,
            quality: quality,
            deviceID: deviceID,
            sequenceIndex: sequence
        )
    }

    func testCountsAcceptedIntervalsAndBreaksRunsAtGapsAndRejectedSamples() {
        let samples = [
            sample(0, sequence: 0),
            sample(1, sequence: 1),
            sample(2, sequence: 2),
            sample(3, sequence: 3),
            sample(4, sequence: 4),
            sample(20, sequence: 5),
            sample(21, quality: .rejected, sequence: 6),
            sample(22, sequence: 7),
            sample(23, sequence: 8)
        ]

        let result = RRIntervalContinuityAnalyzer.analyze(samples: samples)

        XCTAssertEqual(result?.totalIntervalCount, 9)
        XCTAssertEqual(result?.acceptedIntervalCount, 8)
        XCTAssertEqual(result?.rejectedIntervalCount, 1)
        XCTAssertEqual(result?.latestWindowIntervalCount, 9)
        XCTAssertEqual(result?.latestWindowAcceptedIntervalCount, 8)
        XCTAssertEqual(result?.longestContinuousIntervalCount, 5)
        XCTAssertEqual(result?.longestContinuousDurationSeconds, 4)
        XCTAssertEqual(result?.latestWindowLongestContinuousIntervalCount, 5)
        XCTAssertEqual(result?.latestWindowLongestContinuousDurationSeconds, 4)
    }

    func testLatestWindowAndMostRecentDeviceAreIsolated() {
        let otherDevice = (0..<20).map { index in
            sample(Double(index), deviceID: "strap-A", sequence: index)
        }
        let latestDevice = (0..<3).map { index in
            sample(500 + Double(index), deviceID: "strap-B", sequence: index)
        }

        let result = RRIntervalContinuityAnalyzer.analyze(samples: otherDevice + latestDevice)

        XCTAssertEqual(result?.totalIntervalCount, 3)
        XCTAssertEqual(result?.acceptedIntervalCount, 3)
        XCTAssertEqual(result?.latestWindowIntervalCount, 3)
        XCTAssertEqual(result?.longestContinuousIntervalCount, 3)
        XCTAssertEqual(result?.longestContinuousDurationSeconds, 2)
    }

    func testImplausibleButMarkedAcceptedValueStillBreaksRun() {
        let samples = [
            sample(0, sequence: 0),
            sample(1, sequence: 1),
            sample(2, value: 2_500, sequence: 2),
            sample(3, sequence: 3),
            sample(4, sequence: 4)
        ]

        let result = RRIntervalContinuityAnalyzer.analyze(samples: samples)

        XCTAssertEqual(result?.acceptedIntervalCount, 4)
        XCTAssertEqual(result?.rejectedIntervalCount, 1)
        XCTAssertEqual(result?.longestContinuousIntervalCount, 2)
        XCTAssertEqual(result?.longestContinuousDurationSeconds, 1)
    }

    func testInvalidConfigurationOrEmptyStreamReturnsNil() {
        XCTAssertNil(RRIntervalContinuityAnalyzer.analyze(samples: []))
        let samples = [sample(0, sequence: 0)]
        XCTAssertNil(RRIntervalContinuityAnalyzer.analyze(samples: samples, windowSeconds: 0))
        XCTAssertNil(RRIntervalContinuityAnalyzer.analyze(samples: samples, maximumGapSeconds: -1))
    }
}
