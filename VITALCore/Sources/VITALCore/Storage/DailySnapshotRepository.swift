import Foundation

/// Local repository for daily snapshots. Records remain on-device and are keyed by calendar day.
public actor DailySnapshotRepository {
    private let store: LocalJSONStore
    private let storageKey = "daily-snapshots"

    public init(directoryURL: URL? = nil) throws {
        self.store = try LocalJSONStore(directoryURL: directoryURL)
    }

    public func allSnapshots() async throws -> [DailySnapshot] {
        let values = try await store.load([DailySnapshot].self, key: storageKey) ?? []
        return values.sorted { $0.date < $1.date }
    }

    /// Replaces the existing record for the same calendar day, otherwise appends it.
    public func upsert(_ snapshot: DailySnapshot, calendar: Calendar = .current) async throws {
        var values = try await allSnapshots()
        let targetDay = calendar.startOfDay(for: snapshot.date)
        if let index = values.firstIndex(where: { calendar.startOfDay(for: $0.date) == targetDay }) {
            values[index] = snapshot
        } else {
            values.append(snapshot)
        }
        values.sort { $0.date < $1.date }
        try await store.save(values, key: storageKey)
    }

    public func deleteAll() async throws {
        try await store.save([DailySnapshot](), key: storageKey)
    }
}
