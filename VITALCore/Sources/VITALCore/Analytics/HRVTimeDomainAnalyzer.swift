import Foundation

/// Time-domain variability metrics calculated from accepted WHOOP pulse-to-pulse RR intervals.
///
/// These are wrist-PPG pulse-rate-variability (PRV) estimates, not ECG-derived HRV.
/// The analyzer deliberately does not correct ectopic beats: it uses only observations
/// already marked accepted by the ingestion pipeline and preserves adjacency breaks.
///
/// Metric definitions follow the 1996 ESC/NASPE Task Force report. The five-minute
/// window and its minimum coverage/count gates are conservative VITAL engineering
/// safeguards, not diagnostic criteria or WHOOP scoring rules.
public struct HRVTimeDomainResult: Codable, Sendable, Equatable {
    public let meanRRMilliseconds: Double
    public let medianRRMilliseconds: Double
    public let sdrrMilliseconds: Double
    public let rmssdMilliseconds: Double
    public let pRR20Percent: Double
    public let pRR50Percent: Double
    public let coefficientOfVariationPercent: Double
    public let intervalCount: Int
    public let rejectedIntervalCount: Int
    public let successivePairCount: Int
    public let windowStart: Date
    public let windowEnd: Date
    public let windowDurationSeconds: TimeInterval
    public let acceptedFraction: Double
}

public enum HRVTimeDomainAnalyzer {
    /// Calculates five-minute time-domain PRV metrics from one device's RR stream.
    ///
    /// Defaults require at least 240 seconds of observed span, 100 accepted intervals,
    /// 80 valid successive pairs, no pair bridged across a gap above five seconds, and
    /// at least 80% accepted intervals. Rejected/implausible intervals break adjacency.
    ///
    /// - Important: this is not an ectopic-corrected NN series and its outputs remain RR-based PRV. Do not feed this result
    ///   into nightly HRV, readiness or clinical interpretation until RR correction and
    ///   WHOOP 5.0 firmware validation are complete.
    public static func analyze(
        samples: [PhysiologicalSample],
        windowSeconds: TimeInterval = 300,
        minimumDurationSeconds: TimeInterval = 240,
        minimumIntervals: Int = 100,
        minimumSuccessivePairs: Int = 80,
        maximumGapSeconds: TimeInterval = 5,
        minimumAcceptedFraction: Double = 0.80
    ) -> HRVTimeDomainResult? {
        guard windowSeconds.isFinite, windowSeconds > 0,
              minimumDurationSeconds.isFinite,
              minimumDurationSeconds > 0,
              minimumDurationSeconds <= windowSeconds,
              minimumIntervals >= 3,
              minimumSuccessivePairs >= 2,
              maximumGapSeconds.isFinite, maximumGapSeconds >= 0,
              minimumAcceptedFraction.isFinite,
              (0...1).contains(minimumAcceptedFraction) else {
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

        let lowerBound = latest.timestamp.addingTimeInterval(-windowSeconds)
        let targetDeviceID = latest.deviceID
        let window = ordered.filter {
            $0.timestamp >= lowerBound && $0.deviceID == targetDeviceID
        }
        guard window.count >= minimumIntervals else { return nil }

        var acceptedIntervals: [Double] = []
        var successiveDifferences: [Double] = []
        acceptedIntervals.reserveCapacity(window.count)
        successiveDifferences.reserveCapacity(window.count)

        var rejectedCount = 0
        var previousAccepted: PhysiologicalSample?
        var firstAcceptedTimestamp: Date?
        var lastAcceptedTimestamp: Date?

        for sample in window {
            let isAccepted = sample.quality == .accepted &&
                sample.value.isFinite &&
                (300...2_000).contains(sample.value)

            guard isAccepted else {
                rejectedCount += 1
                // Never bridge an invalid interval when computing successive metrics.
                previousAccepted = nil
                continue
            }

            acceptedIntervals.append(sample.value)
            if firstAcceptedTimestamp == nil {
                firstAcceptedTimestamp = sample.timestamp
            }
            lastAcceptedTimestamp = sample.timestamp

            if let previousAccepted {
                let gap = sample.timestamp.timeIntervalSince(previousAccepted.timestamp)
                if gap >= 0, gap <= maximumGapSeconds {
                    successiveDifferences.append(sample.value - previousAccepted.value)
                }
            }
            previousAccepted = sample
        }

        guard let firstAcceptedTimestamp,
              let lastAcceptedTimestamp else {
            return nil
        }

        let duration = lastAcceptedTimestamp.timeIntervalSince(firstAcceptedTimestamp)
        let acceptedFraction = Double(acceptedIntervals.count) / Double(window.count)

        guard acceptedIntervals.count >= minimumIntervals,
              successiveDifferences.count >= minimumSuccessivePairs,
              duration >= minimumDurationSeconds,
              acceptedFraction >= minimumAcceptedFraction else {
            return nil
        }

        let mean = acceptedIntervals.reduce(0, +) / Double(acceptedIntervals.count)
        guard mean.isFinite, mean > 0 else { return nil }

        let variance = acceptedIntervals.reduce(0.0) { partial, value in
            let delta = value - mean
            return partial + delta * delta
        } / Double(acceptedIntervals.count - 1)
        guard variance.isFinite, variance >= 0 else { return nil }
        let sdrr = sqrt(variance)

        let meanSquaredDifference = successiveDifferences.reduce(0.0) {
            $0 + $1 * $1
        } / Double(successiveDifferences.count)
        guard meanSquaredDifference.isFinite, meanSquaredDifference >= 0 else {
            return nil
        }
        let rmssd = sqrt(meanSquaredDifference)

        let pairCount = Double(successiveDifferences.count)
        let pRR20 = Double(successiveDifferences.filter { abs($0) > 20 }.count) / pairCount * 100
        let pRR50 = Double(successiveDifferences.filter { abs($0) > 50 }.count) / pairCount * 100

        let sortedIntervals = acceptedIntervals.sorted()
        let midpoint = sortedIntervals.count / 2
        let median: Double
        if sortedIntervals.count.isMultiple(of: 2) {
            median = (sortedIntervals[midpoint - 1] + sortedIntervals[midpoint]) / 2
        } else {
            median = sortedIntervals[midpoint]
        }

        let coefficientOfVariation = sdrr / mean * 100
        let values = [sdrr, rmssd, pRR20, pRR50, median, coefficientOfVariation]
        guard values.allSatisfy(\.isFinite) else { return nil }

        return HRVTimeDomainResult(
            meanRRMilliseconds: mean,
            medianRRMilliseconds: median,
            sdrrMilliseconds: sdrr,
            rmssdMilliseconds: rmssd,
            pRR20Percent: pRR20,
            pRR50Percent: pRR50,
            coefficientOfVariationPercent: coefficientOfVariation,
            intervalCount: acceptedIntervals.count,
            rejectedIntervalCount: rejectedCount,
            successivePairCount: successiveDifferences.count,
            windowStart: firstAcceptedTimestamp,
            windowEnd: lastAcceptedTimestamp,
            windowDurationSeconds: duration,
            acceptedFraction: acceptedFraction
        )
    }
}
