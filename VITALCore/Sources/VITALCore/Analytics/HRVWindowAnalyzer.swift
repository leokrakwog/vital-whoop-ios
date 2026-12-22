import Foundation

/// A short-term RMSSD result calculated from accepted RR observations.
/// It is intentionally separate from nightly HRV and must not feed readiness.
public struct HRVWindowResult: Codable, Sendable, Equatable {
    public let rmssdMilliseconds: Double
    public let intervalCount: Int
    public let successivePairCount: Int
    public let windowStart: Date
    public let windowEnd: Date

    public init(rmssdMilliseconds: Double, intervalCount: Int, successivePairCount: Int, windowStart: Date, windowEnd: Date) {
        self.rmssdMilliseconds = rmssdMilliseconds
        self.intervalCount = intervalCount
        self.successivePairCount = successivePairCount
        self.windowStart = windowStart
        self.windowEnd = windowEnd
    }
}

public enum HRVWindowAnalyzer {
    /// Calculates rolling RMSSD from accepted RR intervals in a bounded window.
    /// Rejected/implausible intervals break adjacency; intervals from different
    /// devices are never mixed. This is short-term HRV, not nightly HRV.
    public static func analyze(
        samples: [PhysiologicalSample],
        windowSeconds: TimeInterval = 120,
        minimumIntervals: Int = 30,
        maximumGapSeconds: TimeInterval = 5
    ) -> HRVWindowResult? {
        guard windowSeconds.isFinite, windowSeconds > 0,
              minimumIntervals >= 4,
              maximumGapSeconds.isFinite, maximumGapSeconds >= 0 else { return nil }

        let ordered = samples
            .filter { $0.kind == .rrIntervalMilliseconds && $0.origin.isPersistableUserData }
            .sorted {
                if $0.timestamp != $1.timestamp { return $0.timestamp < $1.timestamp }
                return ($0.sequenceIndex ?? 0) < ($1.sequenceIndex ?? 0)
            }
        guard let latest = ordered.last else { return nil }

        let lowerBound = latest.timestamp.addingTimeInterval(-windowSeconds)
        // Exact optional equality is intentional: records without a device ID
        // form their own unknown-device group and must never be merged with a named strap.
        let targetDeviceID = latest.deviceID
        let window = ordered.filter {
            $0.timestamp >= lowerBound && $0.deviceID == targetDeviceID
        }

        var acceptedCount = 0
        var squaredDifferences: [Double] = []
        var previous: PhysiologicalSample?
        var firstAccepted: Date?
        var lastAccepted: Date?

        for sample in window {
            let valid = sample.quality == .accepted &&
                sample.value.isFinite &&
                (300...2_000).contains(sample.value)
            guard valid else {
                previous = nil
                continue
            }

            acceptedCount += 1
            if firstAccepted == nil { firstAccepted = sample.timestamp }
            lastAccepted = sample.timestamp

            if let previous {
                let gap = sample.timestamp.timeIntervalSince(previous.timestamp)
                if gap >= 0, gap <= maximumGapSeconds {
                    let delta = sample.value - previous.value
                    squaredDifferences.append(delta * delta)
                }
            }
            previous = sample
        }

        guard acceptedCount >= minimumIntervals,
              squaredDifferences.count >= minimumIntervals - 1,
              let firstAccepted, let lastAccepted else { return nil }

        let value = sqrt(squaredDifferences.reduce(0, +) / Double(squaredDifferences.count))
        guard value.isFinite else { return nil }
        return HRVWindowResult(
            rmssdMilliseconds: value,
            intervalCount: acceptedCount,
            successivePairCount: squaredDifferences.count,
            windowStart: firstAccepted,
            windowEnd: lastAccepted
        )
    }
}
