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
    /// Poincaré ellipse axes calculated from the same accepted successive RR pairs.
    public let sd1Milliseconds: Double
    public let sd2Milliseconds: Double
    public let sd1Sd2Ratio: Double?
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
    /// - Important: no ectopic-beat correction is performed. Outputs are RR-derived PPG PRV, not NN-based HRV.
    ///   Do not feed this result into nightly HRV or readiness until RR correction and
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
        var successivePairSums: [Double] = []
        acceptedIntervals.reserveCapacity(window.count)
        successiveDifferences.reserveCapacity(window.count)
        successivePairSums.reserveCapacity(window.count)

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
                    successivePairSums.append(sample.value + previousAccepted.value)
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

        // Poincaré coordinates are rotated onto the perpendicular and identity axes.
        // The SD is the sample standard deviation, matching the published definitions.
        let rootTwo = sqrt(2.0)
        guard let sd1 = sampleStandardDeviation(of: successiveDifferences.map { $0 / rootTwo }),
              let sd2 = sampleStandardDeviation(of: successivePairSums.map { $0 / rootTwo }) else {
            return nil
        }
        let sd1Sd2Ratio = sd2 > 0 ? sd1 / sd2 : nil
        if let sd1Sd2Ratio, !sd1Sd2Ratio.isFinite { return nil }

        let sortedIntervals = acceptedIntervals.sorted()
        let midpoint = sortedIntervals.count / 2
        let median: Double
        if sortedIntervals.count.isMultiple(of: 2) {
            median = (sortedIntervals[midpoint - 1] + sortedIntervals[midpoint]) / 2
        } else {
            median = sortedIntervals[midpoint]
        }

        let coefficientOfVariation = sdrr / mean * 100
        var values = [sdrr, rmssd, sd1, sd2, pRR20, pRR50, median, coefficientOfVariation]
        if let sd1Sd2Ratio { values.append(sd1Sd2Ratio) }
        guard values.allSatisfy(\.isFinite) else { return nil }

        return HRVTimeDomainResult(
            meanRRMilliseconds: mean,
            medianRRMilliseconds: median,
            sdrrMilliseconds: sdrr,
            rmssdMilliseconds: rmssd,
            sd1Milliseconds: sd1,
            sd2Milliseconds: sd2,
            sd1Sd2Ratio: sd1Sd2Ratio,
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

    /// Welford's online sample variance avoids manufacturing a tiny non-zero SD
    /// when every transformed coordinate is exactly constant (for example SD2=0).
    private static func sampleStandardDeviation(of values: [Double]) -> Double? {
        guard values.count > 1, values.allSatisfy(\.isFinite) else { return nil }

        var count = 0
        var mean = 0.0
        var sumSquaredDeviations = 0.0

        for value in values {
            count += 1
            let delta = value - mean
            mean += delta / Double(count)
            let deltaAfterUpdate = value - mean
            sumSquaredDeviations += delta * deltaAfterUpdate
            guard mean.isFinite, sumSquaredDeviations.isFinite else { return nil }
        }

        let variance = sumSquaredDeviations / Double(count - 1)
        guard variance.isFinite, variance >= 0 else { return nil }
        let standardDeviation = sqrt(variance)
        return standardDeviation.isFinite ? standardDeviation : nil
    }
}
