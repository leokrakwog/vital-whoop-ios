import Foundation

/// Deterministic local sample generator used to exercise VITAL screens and storage
/// flows without a physical WHOOP. It does not emulate the WHOOP BLE protocol.
public enum PhysiologicalSampleSimulator {
    public static let deviceID = "vital-demo-simulator"

    public static func makeBatch(at timestamp: Date = .now, sequence: Int) -> SimulatedMeasurementBatch {
        let t = Double(max(0, sequence))
        let heartRate = Int((69.0 + 7.0 * sin(t * 0.13) + 2.0 * sin(t * 0.037)).rounded())
        let baseRR = 60_000.0 / Double(heartRate)
        let rr = (0..<4).map { index -> Double in
            let phase = t * 0.31 + Double(index) * 1.7
            return baseRR + 18.0 * sin(phase) + 7.0 * sin(phase * 0.47)
        }

        let samples = [
            PhysiologicalSample(
                timestamp: timestamp,
                kind: .heartRateBPM,
                value: Double(heartRate),
                unit: "bpm",
                origin: .simulated,
                quality: .simulated,
                deviceID: deviceID
            )
        ] + rr.enumerated().map { index, value in
            PhysiologicalSample(
                timestamp: timestamp,
                kind: .rrIntervalMilliseconds,
                value: value,
                unit: "ms",
                origin: .simulated,
                quality: .simulated,
                deviceID: deviceID,
                sequenceIndex: index
            )
        }

        return SimulatedMeasurementBatch(
            timestamp: timestamp,
            heartRateBPM: heartRate,
            rrIntervalsMilliseconds: rr,
            samples: samples
        )
    }
}
