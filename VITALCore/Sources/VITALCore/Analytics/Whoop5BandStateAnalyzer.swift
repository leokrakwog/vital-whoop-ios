import Foundation

/// Counts coarse WHOOP 5 R18 band-state samples. Not a sleep-session detector or stage classifier.
public struct Whoop5BandStateDiagnostics: Codable, Sendable, Equatable {
    public let recordCount: Int
    public let wakeCount: Int
    public let stillCount: Int
    public let asleepCount: Int
    public let upCount: Int
    public let nonzeroOnWristValidityCount: Int
    public let firstSampleAt: Date?
    public let lastSampleAt: Date?

    public init(recordCount: Int, wakeCount: Int, stillCount: Int, asleepCount: Int,
                upCount: Int, nonzeroOnWristValidityCount: Int,
                firstSampleAt: Date?, lastSampleAt: Date?) {
        self.recordCount = max(0, recordCount)
        self.wakeCount = max(0, wakeCount)
        self.stillCount = max(0, stillCount)
        self.asleepCount = max(0, asleepCount)
        self.upCount = max(0, upCount)
        self.nonzeroOnWristValidityCount = max(0, nonzeroOnWristValidityCount)
        self.firstSampleAt = firstSampleAt
        self.lastSampleAt = lastSampleAt
    }
    public var hasAsleepSamples: Bool { asleepCount > 0 }
}

public enum Whoop5BandStateAnalyzer {
    /// Analyzes decoded R18 records only. Unknown/opaque records are ignored.
    public static func analyze(records: [StoredWhoopHistoricalRecord]) -> Whoop5BandStateDiagnostics? {
        var count = 0, wake = 0, still = 0, asleep = 0, up = 0, onWrist = 0
        var timestamps: [Date] = []
        for record in records where record.layout == 18 {
            guard case .r18(let summary) = record.payload,
                  let state = summary.bandState else { continue }
            count += 1
            if state.onWristValidityRaw != 0 { onWrist += 1 }
            switch state.sleepStateRaw {
            case 0: wake += 1
            case 1: still += 1
            case 2: asleep += 1
            case 3: up += 1
            default: break
            }
            if let timestamp = record.timestampSeconds {
                timestamps.append(Date(timeIntervalSince1970: TimeInterval(timestamp)))
            }
        }
        guard count > 0 else { return nil }
        return Whoop5BandStateDiagnostics(
            recordCount: count, wakeCount: wake, stillCount: still, asleepCount: asleep,
            upCount: up, nonzeroOnWristValidityCount: onWrist,
            firstSampleAt: timestamps.min(), lastSampleAt: timestamps.max()
        )
    }
}
