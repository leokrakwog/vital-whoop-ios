import Foundation

public enum DataOrigin: String, Codable, Sendable {
    case demo
    case whoop
    case imported
    case simulated

    public var isPersistableUserData: Bool {
        self == .whoop || self == .imported
    }
}

public enum ConfidenceLevel: String, Codable, Sendable {
    case low
    case medium
    case high
}

public struct MetricSampleCounts: Codable, Sendable, Equatable {
    public var hrvWindows: Int
    public var restingHeartRateNights: Int
    public var respiratoryRateNights: Int

    public init(hrvWindows: Int = 0, restingHeartRateNights: Int = 0, respiratoryRateNights: Int = 0) {
        self.hrvWindows = hrvWindows
        self.restingHeartRateNights = restingHeartRateNights
        self.respiratoryRateNights = respiratoryRateNights
    }
}

public enum SleepStage: String, Codable, CaseIterable, Sendable {
    case awake
    case light
    case deep
    case rem
}

public struct SleepStageSegment: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var stage: SleepStage
    public var durationMinutes: Double

    public init(id: UUID = UUID(), stage: SleepStage, durationMinutes: Double) {
        self.id = id
        self.stage = stage
        self.durationMinutes = durationMinutes
    }
}

public struct SleepSummary: Codable, Sendable, Equatable {
    public var timeInBedMinutes: Double
    public var asleepMinutes: Double
    public var efficiencyPercent: Double
    public var stages: [SleepStageSegment]

    public init(timeInBedMinutes: Double, asleepMinutes: Double, efficiencyPercent: Double, stages: [SleepStageSegment] = []) {
        self.timeInBedMinutes = timeInBedMinutes
        self.asleepMinutes = asleepMinutes
        self.efficiencyPercent = efficiencyPercent
        self.stages = stages
    }

    public var durationText: String {
        let total = max(0, Int(asleepMinutes.rounded()))
        return "\(total / 60)h \(total % 60)m"
    }
}

public struct DailySnapshot: Codable, Sendable, Identifiable, Equatable {
    public var id: String { ISO8601DateFormatter().string(from: date) }
    public var date: Date
    public var hrvRMSSDMilliseconds: Double?
    public var restingHeartRateBPM: Double?
    public var respiratoryRatePerMinute: Double?
    public var averageHeartRateBPM: Double?
    public var latestHeartRateBPM: Double?
    public var estimatedStrain: Double?
    public var sleep: SleepSummary?
    public var sampleCounts: MetricSampleCounts
    public var origin: DataOrigin

    public init(
        date: Date,
        hrvRMSSDMilliseconds: Double? = nil,
        restingHeartRateBPM: Double? = nil,
        respiratoryRatePerMinute: Double? = nil,
        averageHeartRateBPM: Double? = nil,
        latestHeartRateBPM: Double? = nil,
        estimatedStrain: Double? = nil,
        sleep: SleepSummary? = nil,
        sampleCounts: MetricSampleCounts = .init(),
        origin: DataOrigin = .demo
    ) {
        self.date = date
        self.hrvRMSSDMilliseconds = hrvRMSSDMilliseconds
        self.restingHeartRateBPM = restingHeartRateBPM
        self.respiratoryRatePerMinute = respiratoryRatePerMinute
        self.averageHeartRateBPM = averageHeartRateBPM
        self.latestHeartRateBPM = latestHeartRateBPM
        self.estimatedStrain = estimatedStrain
        self.sleep = sleep
        self.sampleCounts = sampleCounts
        self.origin = origin
    }
}

public struct MetricBaseline: Codable, Sendable, Equatable {
    public var mean: Double
    public var standardDeviation: Double
    public var sampleCount: Int

    public init(mean: Double, standardDeviation: Double, sampleCount: Int) {
        self.mean = mean
        self.standardDeviation = standardDeviation
        self.sampleCount = sampleCount
    }
}

public struct MetricBaselineCoverage: Codable, Sendable, Equatable {
    public var sampleCount: Int
    public var windowDays: Int
    public var confidence: ConfidenceLevel

    public init(sampleCount: Int, windowDays: Int, confidence: ConfidenceLevel) {
        self.sampleCount = max(0, sampleCount)
        self.windowDays = max(1, windowDays)
        self.confidence = confidence
    }

    /// Seven distinct completed days are the minimum for a usable personal baseline.
    public var isReady: Bool { sampleCount >= 7 }

    /// Percentage of completed days with a valid sample, clamped to 0...100.
    public var coveragePercent: Double {
        min(100, max(0, Double(sampleCount) / Double(max(1, windowDays)) * 100))
    }
}

public struct PersonalBaselineAssessment: Codable, Sendable, Equatable {
    public var hrvRMSSD: MetricBaselineCoverage
    public var restingHeartRate: MetricBaselineCoverage
    public var respiratoryRate: MetricBaselineCoverage
    public var windowDays: Int

    public init(
        hrvRMSSD: MetricBaselineCoverage,
        restingHeartRate: MetricBaselineCoverage,
        respiratoryRate: MetricBaselineCoverage,
        windowDays: Int = 28
    ) {
        self.hrvRMSSD = hrvRMSSD
        self.restingHeartRate = restingHeartRate
        self.respiratoryRate = respiratoryRate
        self.windowDays = max(1, windowDays)
    }
}

public struct PersonalBaseline: Codable, Sendable, Equatable {
    public var hrvRMSSD: MetricBaseline?
    public var restingHeartRate: MetricBaseline?
    public var respiratoryRate: MetricBaseline?
    public var windowDays: Int

    public init(hrvRMSSD: MetricBaseline? = nil, restingHeartRate: MetricBaseline? = nil, respiratoryRate: MetricBaseline? = nil, windowDays: Int = 28) {
        self.hrvRMSSD = hrvRMSSD
        self.restingHeartRate = restingHeartRate
        self.respiratoryRate = respiratoryRate
        self.windowDays = windowDays
    }
}

public struct MetricContribution: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var zScore: Double
    public var weight: Double
    public var available: Bool

    public init(name: String, zScore: Double, weight: Double, available: Bool) {
        self.name = name
        self.zScore = zScore
        self.weight = weight
        self.available = available
    }
}

public struct ReadinessResult: Codable, Sendable, Equatable {
    public var score: Int?
    public var confidence: ConfidenceLevel
    public var contributors: [MetricContribution]
    public var explanation: String

    public init(score: Int?, confidence: ConfidenceLevel, contributors: [MetricContribution], explanation: String) {
        self.score = score
        self.confidence = confidence
        self.contributors = contributors
        self.explanation = explanation
    }
}
