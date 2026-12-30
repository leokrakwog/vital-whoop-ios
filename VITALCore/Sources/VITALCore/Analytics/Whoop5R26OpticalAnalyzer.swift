import Foundation

/// Structural coverage of WHOOP 5 R26 windows. Optical values remain uncalibrated raw codes.
public struct Whoop5R26OpticalDiagnostics: Codable, Sendable, Equatable {
    public let recordCount: Int
    public let rawSampleCount: Int
    public let distinctBurstCount: Int
    public let consecutiveRecordTransitions: Int
    public let recordTransitionCount: Int
    public let minimumBaseCode: UInt32?
    public let medianBaseCode: Double?
    public let maximumBaseCode: UInt32?
    public let minimumReconstructedCode: Int64?
    public let medianReconstructedCode: Double?
    public let maximumReconstructedCode: Int64?
    public let positiveDeltaCount: Int
    public let negativeDeltaCount: Int
    public let zeroDeltaCount: Int
    public let saturatedPositiveDeltaCount: Int
    public let saturatedNegativeDeltaCount: Int
    public let nonzeroOnWristSummaryCount: Int
    public let nonzeroSignalAcceptanceCount: Int
    public let nonzeroPaddingCount: Int
    public let distinctMotionSummaryRawCount: Int
    public let firstRecordAt: Date?
    public let lastRecordAt: Date?
}

public enum Whoop5R26OpticalAnalyzer {
    /// Summarizes typed R26 records only; never creates physiological samples or inferred units.
    public static func analyze(records: [StoredWhoopHistoricalRecord]) -> Whoop5R26OpticalDiagnostics? {
        let optical = records.compactMap { record -> (StoredWhoopHistoricalRecord, Whoop5R26OpticalWindow)? in
            guard record.layout == 26,
                  record.header?.timestampSeconds != nil,
                  case .r26(let value) = record.payload,
                  value.reconstructedRawSamples.count == 25 else { return nil }
            return (record, value)
        }
        guard !optical.isEmpty else { return nil }

        let ordered = optical.sorted {
            let lhs = $0.0.timestampSeconds ?? 0
            let rhs = $1.0.timestampSeconds ?? 0
            if lhs != rhs { return lhs < rhs }
            return ($0.0.recordIndex ?? 0) < ($1.0.recordIndex ?? 0)
        }
        let bases = ordered.map { $0.1.rawBaseValue }.sorted()
        let baseMiddle = bases.count / 2
        let baseMedian: Double = bases.count.isMultiple(of: 2)
            ? (Double(bases[baseMiddle - 1]) + Double(bases[baseMiddle])) / 2
            : Double(bases[baseMiddle])

        let rawCodes = ordered.flatMap { $0.1.reconstructedRawSamples }.sorted()
        let rawMiddle = rawCodes.count / 2
        let rawMedian: Double = rawCodes.count.isMultiple(of: 2)
            ? (Double(rawCodes[rawMiddle - 1]) + Double(rawCodes[rawMiddle])) / 2
            : Double(rawCodes[rawMiddle])

        // R26 stores each signed delta in an Int16 word. These counts describe the
        // encoded integer stream only; they do not imply sample rate or sensor quality.
        let deltas = ordered.flatMap { window in
            zip(window.1.reconstructedRawSamples, window.1.reconstructedRawSamples.dropFirst())
                .map { $0.1 - $0.0 }
        }
        let transitions = zip(ordered, ordered.dropFirst()).filter { pair in
            guard let previous = pair.0.0.recordIndex,
                  let next = pair.1.0.recordIndex else { return false }
            return next == previous &+ 1
        }.count
        let dates = ordered.compactMap { item -> Date? in
            guard let seconds = item.0.timestampSeconds else { return nil }
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        }

        return Whoop5R26OpticalDiagnostics(
            recordCount: ordered.count,
            rawSampleCount: rawCodes.count,
            distinctBurstCount: Set(ordered.map { $0.1.burstCounter }).count,
            consecutiveRecordTransitions: transitions,
            recordTransitionCount: max(0, ordered.count - 1),
            minimumBaseCode: bases.first,
            medianBaseCode: baseMedian,
            maximumBaseCode: bases.last,
            minimumReconstructedCode: rawCodes.first,
            medianReconstructedCode: rawMedian,
            maximumReconstructedCode: rawCodes.last,
            positiveDeltaCount: deltas.filter { $0 > 0 }.count,
            negativeDeltaCount: deltas.filter { $0 < 0 }.count,
            zeroDeltaCount: deltas.filter { $0 == 0 }.count,
            saturatedPositiveDeltaCount: deltas.filter { $0 == Int64(Int16.max) }.count,
            saturatedNegativeDeltaCount: deltas.filter { $0 == Int64(Int16.min) }.count,
            nonzeroOnWristSummaryCount: ordered.filter { $0.1.onWristSummaryRaw != 0 }.count,
            nonzeroSignalAcceptanceCount: ordered.filter { $0.1.signalAcceptanceRaw != 0 }.count,
            nonzeroPaddingCount: ordered.filter { $0.1.paddingRaw != 0 }.count,
            distinctMotionSummaryRawCount: Set(ordered.map { $0.1.motionSummaryRawBits }).count,
            firstRecordAt: dates.min(),
            lastRecordAt: dates.max()
        )
    }
}
