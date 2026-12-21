import Foundation

public enum HRVCalculationError: Error, Equatable {
    case insufficientIntervals
}

public enum HRVCalculator {
    /// Basic RMSSD over consecutive normal-to-normal RR intervals.
    /// This first pass only removes physiologically implausible intervals; it does not
    /// yet implement ectopic-beat correction or WHOOP-specific signal-quality filters.
    public static func rmssd(milliseconds: [Double]) throws -> Double {
        let valid = milliseconds.filter { $0.isFinite && (300...2_000).contains($0) }
        guard valid.count >= 4 else { throw HRVCalculationError.insufficientIntervals }

        let squaredDifferences = zip(valid.dropFirst(), valid).map { current, previous in
            let delta = current - previous
            return delta * delta
        }
        guard !squaredDifferences.isEmpty else { throw HRVCalculationError.insufficientIntervals }
        return sqrt(squaredDifferences.reduce(0, +) / Double(squaredDifferences.count))
    }
}
