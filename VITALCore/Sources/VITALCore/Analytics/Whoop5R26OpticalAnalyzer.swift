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
                  case .r26(let value) = record.payload else { return nil }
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
        let middle = bases.count / 2
        let median: Double = bases.count.isMultiple(of: 2)
            ? (Double(bases[middle - 1]) + Double(bases[middle])) / 2
            : Double(bases[middle])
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
            rawSampleCount: ordered.reduce(0) { $0 + $1.1.reconstructedRawSamples.count },
            distinctBurstCount: Set(ordered.map { $0.1.burstCounter }).count,
            consecutiveRecordTransitions: transitions,
            recordTransitionCount: max(0, ordered.count - 1),
            minimumBaseCode: bases.first,
            medianBaseCode: median,
            maximumBaseCode: bases.last,
            nonzeroOnWristSummaryCount: ordered.filter { $0.1.onWristSummaryRaw != 0 }.count,
            nonzeroSignalAcceptanceCount: ordered.filter { $0.1.signalAcceptanceRaw != 0 }.count,
            nonzeroPaddingCount: ordered.filter { $0.1.paddingRaw != 0 }.count,
            distinctMotionSummaryRawCount: Set(ordered.map { $0.1.motionSummaryRawBits }).count,
            firstRecordAt: dates.min(),
            lastRecordAt: dates.max()
        )
    }
}
