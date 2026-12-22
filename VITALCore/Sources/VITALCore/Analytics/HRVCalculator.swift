import Foundation

public enum HRVCalculationError: Error, Equatable {
    case insufficientIntervals
}

public enum HRVCalculator {
    /// Basic RMSSD over consecutive normal-to-normal RR intervals.
    /// This first pass only removes physiologically implausible intervals; it does not
    /// yet implement ectopic-beat correction or WHOOP-specific signal-quality filters.
    public static func rmssd(milliseconds: [Double]) throws -> Double {
        // Differences only between beats that were adjacent in the input: a rejected
        // interval must not create an artificial successive pair.
        func isValid(_ v: Double) -> Bool { v.isFinite && (300...2_000).contains(v) }
        guard milliseconds.filter(isValid).count >= 4 else { throw HRVCalculationError.insufficientIntervals }

        let squaredDifferences = zip(milliseconds, milliseconds.dropFirst()).compactMap { a, b -> Double? in
            guard isValid(a), isValid(b) else { return nil }
            return (b - a) * (b - a)
        }
        guard !squaredDifferences.isEmpty else { throw HRVCalculationError.insufficientIntervals }
        return sqrt(squaredDifferences.reduce(0, +) / Double(squaredDifferences.count))
    }
}
