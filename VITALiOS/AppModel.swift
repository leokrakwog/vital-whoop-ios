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

    // Coalesce high-frequency BLE updates into bounded persistence batches.
    // The latest in-memory value remains immediately visible in the UI.
    private static let persistenceIntervalNanoseconds: UInt64 = 5_000_000_000
    private var pendingSnapshot: DailySnapshot?
    private var persistenceTask: Task<Void, Never>?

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
    func ingestLiveHeartRate(_ bpm: Int?) {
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

        // No HRV here: a spot RR reading is not comparable with the nightly baseline.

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
            } else if today.origin == .demo {
                today = DailySnapshot(date: Calendar.current.startOfDay(for: .now), origin: .whoop)
            }
            baseline = BaselineCalculator.calculate(from: records, endingBefore: .now)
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

        guard repository != nil else {
            storageStatus = "Dato ricevuto, ma archivio locale non disponibile."
            return
        }

        schedulePersistence(of: snapshot)
    }

    /// Flushes the latest coalesced snapshot. Called when the app leaves the active
    /// state so the short batching window does not unnecessarily delay background saves.
    func flushPendingSave() async {
        persistenceTask?.cancel()
        persistenceTask = nil
        guard let snapshot = pendingSnapshot else { return }
        pendingSnapshot = nil
        await persist(snapshot)
    }

    private func schedulePersistence(of snapshot: DailySnapshot) {
        pendingSnapshot = snapshot
        storageStatus = "Dato acquisito · salvataggio locale in coda…"

        // Keep one timer alive while readings continue to arrive. New readings replace
        // the pending value, so the repository receives the newest snapshot at most
        // once per interval instead of rewriting the JSON file for every BLE packet.
        guard persistenceTask == nil else { return }
        persistenceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.persistenceIntervalNanoseconds)
            } catch {
                return
            }
            guard let self else { return }
            // Release the timer reference before flushing so flushPendingSave does not
            // cancel the task that is currently executing it.
            self.persistenceTask = nil
            await self.flushPendingSave()
        }
    }

    private func persist(_ snapshot: DailySnapshot) async {
        guard let repository else {
            storageStatus = "Dato ricevuto, ma archivio locale non disponibile."
            return
        }

        do {
            try await repository.upsert(snapshot)
            storageStatus = "Archivio locale aggiornato · \(history.count) giornate."
        } catch {
            storageStatus = "Errore salvataggio: \(error.localizedDescription)"
        }
    }
}
