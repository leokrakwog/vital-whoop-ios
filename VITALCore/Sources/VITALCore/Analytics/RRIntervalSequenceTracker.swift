import Foundation

/// Assigns stable, monotonically increasing RR sample indices per device.
///
/// WHOOP type-40 packets carry one packet timestamp for a list of RR intervals.
/// The packet timestamp is only precise to whole seconds in the currently documented
/// layout, so multiple packets can share the same timestamp. Resetting the sample
/// index for every packet makes their order ambiguous to downstream analyzers.
/// This tracker preserves receive order without guessing the unresolved subsecond
/// field or manufacturing per-beat timestamps.
public struct RRIntervalSequenceTracker: Sendable {
    private var nextIndexByDevice: [String: Int] = [:]

    public init() {}

    /// Seeds each device's next index from the highest persisted RR sample index.
    /// Calling this more than once is safe: existing in-memory high-water marks win.
    public mutating func restore(from samples: [PhysiologicalSample]) {
        for sample in samples where sample.kind == .rrIntervalMilliseconds {
            guard let deviceID = sample.deviceID,
                  !deviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let sequenceIndex = sample.sequenceIndex,
                  sequenceIndex >= 0 else {
                continue
            }

            let (candidate, overflow) = sequenceIndex.addingReportingOverflow(1)
            guard !overflow else { continue }
            nextIndexByDevice[deviceID] = max(nextIndexByDevice[deviceID] ?? 0, candidate)
        }
    }

    /// Converts one packet's RR values into samples and assigns indices that continue
    /// across packet boundaries for the same device. Invalid intervals still consume
    /// an index and are marked rejected, preserving their position as an adjacency break.
    public mutating func makeSamples(
        intervalsMilliseconds: [Double],
        timestamp: Date,
        deviceID: String,
        sourceFrameID: UUID? = nil,
        origin: DataOrigin = .whoop
    ) -> [PhysiologicalSample] {
        let normalizedDeviceID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedDeviceID.isEmpty, !intervalsMilliseconds.isEmpty else { return [] }

        let startIndex = nextIndexByDevice[normalizedDeviceID] ?? 0
        let samples = intervalsMilliseconds.enumerated().map { offset, interval in
            let (index, overflow) = startIndex.addingReportingOverflow(offset)
            let stableIndex = overflow ? Int.max : index
            let isPlausible = interval.isFinite && (300...2_000).contains(interval)

            return PhysiologicalSample(
                timestamp: timestamp,
                kind: .rrIntervalMilliseconds,
                value: interval,
                unit: "ms",
                origin: origin,
                quality: isPlausible ? .accepted : .rejected,
                deviceID: normalizedDeviceID,
                sourceFrameID: sourceFrameID,
                sequenceIndex: stableIndex
            )
        }

        let (nextIndex, overflow) = startIndex.addingReportingOverflow(intervalsMilliseconds.count)
        nextIndexByDevice[normalizedDeviceID] = overflow ? Int.max : nextIndex
        return samples
    }
}
