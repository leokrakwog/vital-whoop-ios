import XCTest
@testable import VITALCore

final class RRIntervalQualityAnalyzerTests: XCTestCase {
    private func makeSamples(_ values: [Double], deviceID: String = "whoop-5") -> [PhysiologicalSample] {
        values.enumerated().map { index, value in
            PhysiologicalSample(
                timestamp: Date(timeIntervalSince1970: Double(index)),
                kind: .rrIntervalMilliseconds,
                value: value,
                unit: "ms",
                origin: .whoop,
                quality: .accepted,
                deviceID: deviceID,
                sequenceIndex: index
            )
        }
    }

    func testStableSeriesHasNoLocalOutlierCandidates() {
        let values = [800.0, 810, 790, 805, 795, 802, 808, 792, 804, 798, 807]
        let result = RRIntervalQualityAnalyzer.assess(samples: makeSamples(values))

        XCTAssertEqual(result?.acceptedIntervalCount, values.count)
        XCTAssertEqual(result?.assessedIntervalCount, values.count)
        XCTAssertEqual(result?.localOutlierCandidateCount, 0)
    }

    func testIsolatedDeviationIsFlaggedWithoutChangingSourceSamples() {
        let values = [800.0, 810, 790, 805, 795, 1_200, 805, 790, 810, 800, 805]
        let samples = makeSamples(values)
        let result = RRIntervalQualityAnalyzer.assess(samples: samples)

        XCTAssertEqual(result?.localOutlierCandidateCount, 1)
        XCTAssertEqual(result?.localOutlierCandidatePercent ?? 0, 100.0 / 11.0, accuracy: 0.001)
        XCTAssertEqual(samples.map { $0.value }, values)
        XCTAssertEqual(samples.filter { $0.quality == .accepted }.count, values.count)
    }

    func testRejectedIntervalBreaksNeighborhoodInsteadOfBeingBridged() {
        var samples = makeSamples([800, 810, 790, 805, 795, 800, 810, 790, 805, 795])
        samples[5].quality = .rejected

        let result = RRIntervalQualityAnalyzer.assess(samples: samples)
        XCTAssertNil(result)
    }

    func testLargeTimeGapSplitsRuns() {
        var samples = makeSamples([800, 810, 790, 805, 795, 800, 810, 790, 805, 795])
        for index in 5..<samples.count {
            samples[index].timestamp = Date(timeIntervalSince1970: Double(index + 20))
        }

        let result = RRIntervalQualityAnalyzer.assess(samples: samples)
        XCTAssertNil(result)
    }

    func testLatestDeviceIsAnalyzedWithoutMixingOtherDevices() {
        let first = makeSamples(Array(repeating: 800, count: 11).map(Double.init), deviceID: "strap-A")
        let second = makeSamples([800, 810, 790, 805, 795], deviceID: "strap-B")
            .map { sample -> PhysiologicalSample in
                var changed = sample
                changed.timestamp = changed.timestamp.addingTimeInterval(100)
                return changed
            }

        let result = RRIntervalQualityAnalyzer.assess(samples: first + second)
        XCTAssertNil(result)
    }

    func testInvalidConfigurationReturnsNil() {
        let samples = makeSamples(Array(repeating: 800, count: 11).map(Double.init))
        XCTAssertNil(RRIntervalQualityAnalyzer.assess(samples: samples, thresholdMilliseconds: 0))
        XCTAssertNil(RRIntervalQualityAnalyzer.assess(samples: samples, neighborhoodRadius: 2, minimumNeighbors: 5))
    }
}
