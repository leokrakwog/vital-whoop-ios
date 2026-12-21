import Foundation

public enum ReadinessEngine {
    private struct Input {
        let name: String
        let value: Double?
        let baseline: MetricBaseline?
        let weight: Double
        let direction: Double
        let currentSampleCount: Int
        let minimumBaselineSamples: Int
    }

    /// A transparent, provisional personal-baseline composite.
    /// It is not WHOOP's proprietary Recovery score and is not clinically validated.
    /// HRV is positively oriented; RHR and respiratory rate are negatively oriented.
    public static func evaluate(snapshot: DailySnapshot, baseline: PersonalBaseline) -> ReadinessResult {
        let inputs = [
            Input(name: "HRV", value: snapshot.hrvRMSSDMilliseconds, baseline: baseline.hrvRMSSD,
                  weight: 0.55, direction: 1, currentSampleCount: snapshot.sampleCounts.hrvWindows, minimumBaselineSamples: 7),
            Input(name: "Resting HR", value: snapshot.restingHeartRateBPM, baseline: baseline.restingHeartRate,
                  weight: 0.30, direction: -1, currentSampleCount: snapshot.sampleCounts.restingHeartRateNights, minimumBaselineSamples: 7),
            Input(name: "Respiratory rate", value: snapshot.respiratoryRatePerMinute, baseline: baseline.respiratoryRate,
                  weight: 0.15, direction: -1, currentSampleCount: snapshot.sampleCounts.respiratoryRateNights, minimumBaselineSamples: 7)
        ]

        var contributions: [MetricContribution] = []
        var weightedTotal = 0.0
        var availableWeight = 0.0
        var robustSamples = 0

        for input in inputs {
            guard let value = input.value,
                  let reference = input.baseline,
                  value.isFinite,
                  reference.mean.isFinite,
                  reference.standardDeviation.isFinite,
                  input.currentSampleCount > 0,
                  reference.sampleCount >= input.minimumBaselineSamples else {
                contributions.append(.init(name: input.name, zScore: 0, weight: input.weight, available: false))
                continue
            }

            let minimumDeviation = max(abs(reference.mean) * 0.03, 0.5)
            let deviation = max(reference.standardDeviation, minimumDeviation)
            let rawZ = (value - reference.mean) / deviation
            let orientedZ = max(-2.5, min(2.5, rawZ * input.direction))
            weightedTotal += orientedZ * input.weight
            availableWeight += input.weight
            robustSamples += min(reference.sampleCount, input.minimumBaselineSamples)
            contributions.append(.init(name: input.name, zScore: orientedZ, weight: input.weight, available: true))
        }

        let availableMetrics = contributions.filter(\.available).count
        guard availableMetrics >= 2, availableWeight > 0 else {
            return ReadinessResult(
                score: nil,
                confidence: .low,
                contributors: contributions,
                explanation: "Servono almeno due metriche e una baseline personale sufficientemente popolata."
            )
        }

        let normalizedZ = weightedTotal / availableWeight
        let score = Int((50 + normalizedZ * 18).rounded()).clamped(to: 0...100)
        let hasAllThree = availableMetrics == 3
        let highConfidence = hasAllThree && robustSamples >= 21
        let confidence: ConfidenceLevel = highConfidence ? .high : (robustSamples >= 14 ? .medium : .low)
        let explanation = confidence == .low
            ? "Indicatore preliminare: la baseline personale è ancora corta."
            : "Composito trasparente rispetto alla tua baseline; non è uno score WHOOP."

        return ReadinessResult(score: score, confidence: confidence, contributors: contributions, explanation: explanation)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
