import Foundation

/// Describes the continuity of a single device's stored RR stream without deriving HRV/PRV metrics.
public struct RRIntervalContinuityDiagnostics: Codable, Sendable, Equatable {
    public let totalIntervalCount: Int
    public let acceptedIntervalCount: Int
    public let rejectedIntervalCount: Int
    public let latestWindowIntervalCount: Int
    public let latestWindowAcceptedIntervalCount: Int
    public let longestContinuousIntervalCount: Int
    public let longestContinuousDurationSeconds: TimeInterval
    public let latestWindowLongestContinuousIntervalCount: Int
    public let latestWindowLongestContinuousDurationSeconds: TimeInterval
}

public enum RRIntervalContinuityAnalyzer {
    /// Summarizes accepted RR runs for the most recently active device.
    /// Gaps above maximumGapSeconds and rejected/implausible observations break a run.
    public static func analyze(
        samples: [PhysiologicalSample],
        windowSeconds: TimeInterval = 300,
        maximumGapSeconds: TimeInterval = 5
    ) -> RRIntervalContinuityDiagnostics? {
        guard windowSeconds.isFinite, windowSeconds > 0,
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
                return ($0.sequenceIndex ?? 0) < ($1.sequenceIndex ?? 0)
            }

        guard let latest = ordered.last else { return nil }
        let deviceSamples = ordered.filter { $0.deviceID == latest.deviceID }
        guard !deviceSamples.isEmpty else { return nil }

        let acceptedCount = deviceSamples.filter(isAccepted).count
        let latestWindowStart = latest.timestamp.addingTimeInterval(-windowSeconds)
        let latestWindow = deviceSamples.filter { $0.timestamp >= latestWindowStart }
        let latestWindowAcceptedCount = latestWindow.filter(isAccepted).count

        let longest = longestRun(in: deviceSamples, maximumGapSeconds: maximumGapSeconds)
        let latestLongest = longestRun(in: latestWindow, maximumGapSeconds: maximumGapSeconds)

        return RRIntervalContinuityDiagnostics(
            totalIntervalCount: deviceSamples.count,
            acceptedIntervalCount: acceptedCount,
            rejectedIntervalCount: deviceSamples.count - acceptedCount,
            latestWindowIntervalCount: latestWindow.count,
            latestWindowAcceptedIntervalCount: latestWindowAcceptedCount,
            longestContinuousIntervalCount: longest.count,
            longestContinuousDurationSeconds: longest.duration,
            latestWindowLongestContinuousIntervalCount: latestLongest.count,
            latestWindowLongestContinuousDurationSeconds: latestLongest.duration
        )
    }

    private static func isAccepted(_ sample: PhysiologicalSample) -> Bool {
        sample.quality == .accepted &&
        sample.value.isFinite &&
        (300...2_000).contains(sample.value)
    }

    private static func longestRun(
        in samples: [PhysiologicalSample],
        maximumGapSeconds: TimeInterval
    ) -> (count: Int, duration: TimeInterval) {
        var bestCount = 0
        var bestDuration: TimeInterval = 0
        var currentCount = 0
        var currentStart: Date?
        var previousTimestamp: Date?

        func finishCurrentRun() {
            guard currentCount > 0, let currentStart, let previousTimestamp else { return }
            let duration = max(0, previousTimestamp.timeIntervalSince(currentStart))
            if currentCount > bestCount ||
                (currentCount == bestCount && duration > bestDuration) {
                bestCount = currentCount
                bestDuration = duration
            }
        }

        for sample in samples {
            guard isAccepted(sample) else {
                finishCurrentRun()
                currentCount = 0
                currentStart = nil
                previousTimestamp = nil
                continue
            }

            if let previous = previousTimestamp {
                let gap = sample.timestamp.timeIntervalSince(previous)
                if gap < 0 || gap > maximumGapSeconds {
                    finishCurrentRun()
                    currentCount = 0
                    currentStart = nil
                    previousTimestamp = nil
                }
            }

            if currentCount == 0 {
                currentStart = sample.timestamp
            }
            currentCount += 1
            previousTimestamp = sample.timestamp
        }

        finishCurrentRun()
        return (bestCount, bestDuration)
    }
}
