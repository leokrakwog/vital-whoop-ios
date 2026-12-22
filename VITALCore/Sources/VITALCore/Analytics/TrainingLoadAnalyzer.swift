import Foundation

/// Transparent cardiovascular load derived from sufficiently covered HR minutes.
/// This is an Edwards-style estimate, not WHOOP Strain and not a clinical metric.
public struct TrainingLoadAnalysis: Codable, Sendable, Equatable {
    public let edwardsPoints: Double
    public let observedMinutes: Int
    public let rejectedMinutes: Int
    public let samplesUsed: Int
    public let maximumHeartRateBPM: Double
    public let firstObservedMinute: Date
    public let lastObservedMinute: Date

    public init(
        edwardsPoints: Double,
        observedMinutes: Int,
        rejectedMinutes: Int,
        samplesUsed: Int,
        maximumHeartRateBPM: Double,
        firstObservedMinute: Date,
        lastObservedMinute: Date
    ) {
        self.edwardsPoints = edwardsPoints
        self.observedMinutes = observedMinutes
        self.rejectedMinutes = rejectedMinutes
        self.samplesUsed = samplesUsed
        self.maximumHeartRateBPM = maximumHeartRateBPM
        self.firstObservedMinute = firstObservedMinute
        self.lastObservedMinute = lastObservedMinute
    }
}

public enum TrainingLoadAnalyzer {
    /// Converts sufficiently sampled, real HR observations into one-minute averages.
    /// No missing minute is interpolated or assigned a guessed duration.
    public static func analyze(
        samples: [PhysiologicalSample],
        maximumHeartRateBPM: Double,
        minimumSamplesPerMinute: Int = 45,
        minimumCoverageSeconds: TimeInterval = 45,
        maximumGapSeconds: TimeInterval = 5
    ) -> TrainingLoadAnalysis? {
        guard (100...240).contains(maximumHeartRateBPM),
              minimumSamplesPerMinute >= 2,
              minimumCoverageSeconds.isFinite, minimumCoverageSeconds >= 0,
              maximumGapSeconds.isFinite, maximumGapSeconds > 0 else {
            return nil
        }

        let orderedHeartRateSamples = samples
            .filter { $0.kind == .heartRateBPM && $0.origin.isPersistableUserData }
            .sorted { $0.timestamp < $1.timestamp }
        guard let latestSample = orderedHeartRateSamples.last else { return nil }

        // Import archives may contain multiple devices. Analyze only the most recent
        // device stream; nil IDs remain isolated from every named device.
        let targetDeviceID = latestSample.deviceID
        let heartRateSamples = orderedHeartRateSamples.filter { $0.deviceID == targetDeviceID }

        var buckets: [Int64: [PhysiologicalSample]] = [:]
        for sample in heartRateSamples {
            let minute = Int64(floor(sample.timestamp.timeIntervalSince1970 / 60))
            buckets[minute, default: []].append(sample)
        }

        var minuteAverages: [HeartRateMinute] = []
        var minuteKeys: [Int64] = []
        var samplesUsed = 0

        for key in buckets.keys.sorted() {
            guard let bucket = buckets[key] else { continue }
            let valid = bucket
                .filter {
                    $0.quality == .accepted &&
                    $0.value.isFinite &&
                    (25...240).contains($0.value)
                }
                .sorted { $0.timestamp < $1.timestamp }

            // Collapse duplicate timestamps so repeated notifications cannot
            // artificially satisfy the per-minute coverage requirement.
            var unique: [PhysiologicalSample] = []
            for sample in valid {
                if unique.last?.timestamp != sample.timestamp {
                    unique.append(sample)
                }
            }

            guard unique.count >= minimumSamplesPerMinute,
                  let first = unique.first,
                  let last = unique.last,
                  last.timestamp.timeIntervalSince(first.timestamp) >= minimumCoverageSeconds else {
                continue
            }

            let gaps = zip(unique, unique.dropFirst()).map {
                $1.timestamp.timeIntervalSince($0.timestamp)
            }
            guard gaps.allSatisfy({ $0 >= 0 && $0 <= maximumGapSeconds }) else {
                continue
            }

            let average = unique.reduce(0.0) { $0 + $1.value } / Double(unique.count)
            minuteAverages.append(HeartRateMinute(heartRateBPM: average, durationMinutes: 1))
            minuteKeys.append(key)
            samplesUsed += unique.count
        }

        guard !minuteAverages.isEmpty,
              let firstKey = minuteKeys.first,
              let lastKey = minuteKeys.last,
              let points = TrainingLoadCalculator.edwardsLoad(
                minutes: minuteAverages,
                maximumHeartRateBPM: maximumHeartRateBPM
              ) else {
            return nil
        }

        return TrainingLoadAnalysis(
            edwardsPoints: points,
            observedMinutes: minuteAverages.count,
            rejectedMinutes: max(0, buckets.count - minuteAverages.count),
            samplesUsed: samplesUsed,
            maximumHeartRateBPM: maximumHeartRateBPM,
            firstObservedMinute: Date(timeIntervalSince1970: Double(firstKey) * 60),
            lastObservedMinute: Date(timeIntervalSince1970: Double(lastKey) * 60)
        )
    }
}
