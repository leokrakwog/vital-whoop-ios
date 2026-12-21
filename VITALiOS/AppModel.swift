import Foundation
import SwiftUI
import VITALCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var today: DailySnapshot
    @Published private(set) var baseline: PersonalBaseline
    @Published private(set) var history: [DailySnapshot]
    @Published private(set) var storageStatus = "Preparazione archivio locale…"

    private let repository: DailySnapshotRepository?

    init() {
        let fixture = DemoFixtures.today()
        self.today = fixture.0
        self.baseline = fixture.1
        self.history = DemoFixtures.trailingSnapshots()

        do {
            self.repository = try DailySnapshotRepository()
        } catch {
            self.repository = nil
            self.storageStatus = "Archivio locale non disponibile: \(error.localizedDescription)"
        }

        Task { await restoreStoredSnapshots() }
    }

    var readiness: ReadinessResult {
        ReadinessEngine.evaluate(snapshot: today, baseline: baseline)
    }

    var isDemoMode: Bool {
        today.origin == .demo
    }

    var isHistoryDemo: Bool {
        history.allSatisfy { $0.origin == .demo }
    }

    /// Ingests a validated live heart-rate notification. Demo values are never merged
    /// into a real WHOOP snapshot; a new real record starts with missing fields as nil.
    func ingestLiveHeartRate(_ bpm: Int?, rrIntervals: [Double]) {
        guard let bpm, (25...240).contains(bpm) else { return }

        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        var snapshot: DailySnapshot

        if today.origin == .whoop, calendar.isDate(today.date, inSameDayAs: .now) {
            snapshot = today
        } else {
            snapshot = DailySnapshot(date: todayStart, origin: .whoop)
        }

        snapshot.latestHeartRateBPM = Double(bpm)

        if let hrv = try? HRVCalculator.rmssd(milliseconds: rrIntervals) {
            snapshot.hrvRMSSDMilliseconds = hrv
            snapshot.sampleCounts.hrvWindows = max(snapshot.sampleCounts.hrvWindows, 1)
        }

        commit(snapshot)
    }

    private func restoreStoredSnapshots() async {
        guard let repository else {
            if storageStatus.hasPrefix("Preparazione") {
                storageStatus = "Archivio locale non disponibile."
            }
            return
        }

        do {
            let records = try await repository.allSnapshots().filter { $0.origin != .demo }
            guard !records.isEmpty else {
                storageStatus = "Archivio locale pronto · nessun dato WHOOP salvato."
                return
            }

            history = records
            if let todayRecord = records.last(where: { Calendar.current.isDate($0.date, inSameDayAs: .now) }) {
                today = todayRecord
                baseline = BaselineCalculator.calculate(from: records, endingBefore: .now)
            }
            storageStatus = "Archivio locale · \(records.count) giornate salvate."
        } catch {
            storageStatus = "Errore lettura archivio: \(error.localizedDescription)"
        }
    }

    private func commit(_ snapshot: DailySnapshot) {
        today = snapshot

        let calendar = Calendar.current
        let targetDay = calendar.startOfDay(for: snapshot.date)
        if snapshot.origin != .demo {
            history.removeAll { $0.origin == .demo }
        }
        if let index = history.firstIndex(where: { calendar.startOfDay(for: $0.date) == targetDay }) {
            history[index] = snapshot
        } else {
            history.append(snapshot)
        }
        history.sort { $0.date < $1.date }
        baseline = BaselineCalculator.calculate(from: history, endingBefore: .now)

        guard let repository else {
            storageStatus = "Dato ricevuto, ma archivio locale non disponibile."
            return
        }

        Task {
            do {
                try await repository.upsert(snapshot)
                storageStatus = "Archivio locale aggiornato · \(history.count) giornate."
            } catch {
                storageStatus = "Errore salvataggio: \(error.localizedDescription)"
            }
        }
    }
}
