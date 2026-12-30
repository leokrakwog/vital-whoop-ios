import Foundation

/// A non-correcting diagnostic summary of local RR interval outlier candidates.
/// A candidate is a statistical deviation, not an identified ectopic beat or arrhythmia.
public struct RRIntervalQualityAssessment: Codable, Sendable, Equatable {
    public let acceptedIntervalCount: Int
    public let rejectedIntervalCount: Int
    public let assessedIntervalCount: Int
    public let localOutlierCandidateCount: Int
    public let thresholdMilliseconds: Double
    public let windowStart: Date
    public let windowEnd: Date

    public var localOutlierCandidatePercent: Double {
        guard assessedIntervalCount > 0 else { return 0 }
        return Double(localOutlierCandidateCount) / Double(assessedIntervalCount) * 100
    }
}

/// Conservative local-median screening for abrupt RR deviations.
///
/// The analyzer never changes, interpolates, removes or reclassifies source samples.
/// Gaps and rejected intervals split the sequence so the local neighborhood cannot bridge
/// a discontinuity. The default 250 ms threshold is a screening starting point only;
/// it is not an individualized correction threshold and must be validated on real data.
public enum RRIntervalQualityAnalyzer {
    public static let defaultThresholdMilliseconds = 250.0

    public static func assess(
        samples: [PhysiologicalSample],
        windowSeconds: TimeInterval = 300,
        neighborhoodRadius: Int = 5,
        minimumNeighbors: Int = 5,
        thresholdMilliseconds: Double = defaultThresholdMilliseconds,
        maximumGapSeconds: TimeInterval = 5
    ) -> RRIntervalQualityAssessment? {
        guard windowSeconds.isFinite, windowSeconds > 0,
              neighborhoodRadius >= 1,
              minimumNeighbors >= 3,
              minimumNeighbors <= neighborhoodRadius * 2,
              thresholdMilliseconds.isFinite, thresholdMilliseconds > 0,
              maximumGapSeconds.isFinite, maximumGapSeconds >= 0 else {
            return nil
        }

        let ordered = samples
            .filter {
                $0.kind == .rrIntervalMilliseconds &&
                $0.origin.isPersistableUserData
            }
            .sorted {
                if $0.timestamp != $1.timestamp {
                    return $0.timestamp < $1.timestamp
                }
                let leftSequence = $0.sequenceIndex ?? 0
                let rightSequence = $1.sequenceIndex ?? 0
                if leftSequence != rightSequence {
                    return leftSequence < rightSequence
                }
                return $0.id.uuidString < $1.id.uuidString
            }

        guard let latest = ordered.last else { return nil }
        let lowerBound = latest.timestamp.addingTimeInterval(-windowSeconds)
        let window = ordered.filter {
            $0.timestamp >= lowerBound && $0.deviceID == latest.deviceID
        }
        guard !window.isEmpty else { return nil }

        var runs: [[PhysiologicalSample]] = []
        var currentRun: [PhysiologicalSample] = []
        var acceptedCount = 0
        var rejectedCount = 0

        for sample in window {
            let valid = sample.quality == .accepted &&
                sample.value.isFinite &&
                (300...2_000).contains(sample.value)

            guard valid else {
                rejectedCount += 1
                if !currentRun.isEmpty {
                    runs.append(currentRun)
                    currentRun.removeAll(keepingCapacity: true)
                }
                continue
            }

            if let previous = currentRun.last {
                let gap = sample.timestamp.timeIntervalSince(previous.timestamp)
                if gap < 0 || gap > maximumGapSeconds {
                    runs.append(currentRun)
                    currentRun.removeAll(keepingCapacity: true)
                }
            }

            currentRun.append(sample)
            acceptedCount += 1
        }

        if !currentRun.isEmpty {
            runs.append(currentRun)
        }
        guard acceptedCount >= minimumNeighbors + 1,
              let firstAccepted = runs.first?.first?.timestamp,
              let lastAccepted = runs.last?.last?.timestamp else {
            return nil
        }

        var assessedCount = 0
        var candidateCount = 0

        for run in runs where run.count > minimumNeighbors {
            for index in run.indices {
                let start = max(0, index - neighborhoodRadius)
                let end = min(run.count, index + neighborhoodRadius + 1)
                var neighbors: [Double] = []
                neighbors.reserveCapacity(end - start - 1)

                for neighborIndex in start..<end where neighborIndex != index {
                    neighbors.append(run[neighborIndex].value)
                }

                guard neighbors.count >= minimumNeighbors else { continue }
                neighbors.sort()
                let midpoint = neighbors.count / 2
                let localMedian: Double
                if neighbors.count.isMultiple(of: 2) {
                    localMedian = (neighbors[midpoint - 1] + neighbors[midpoint]) / 2
                } else {
                    localMedian = neighbors[midpoint]
                }

                assessedCount += 1
                if abs(run[index].value - localMedian) > thresholdMilliseconds {
                    candidateCount += 1
                }
            }
        }

        guard assessedCount > 0 else { return nil }
        return RRIntervalQualityAssessment(
            acceptedIntervalCount: acceptedCount,
            rejectedIntervalCount: rejectedCount,
            assessedIntervalCount: assessedCount,
            localOutlierCandidateCount: candidateCount,
            thresholdMilliseconds: thresholdMilliseconds,
            windowStart: firstAccepted,
            windowEnd: lastAccepted
        )
    }
}
