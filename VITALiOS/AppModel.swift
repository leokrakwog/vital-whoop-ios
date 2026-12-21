import Foundation
import SwiftUI
import VITALCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var today: DailySnapshot
    @Published private(set) var baseline: PersonalBaseline
    @Published private(set) var history: [DailySnapshot]

    init() {
        let fixture = DemoFixtures.today()
        self.today = fixture.0
        self.baseline = fixture.1
        self.history = DemoFixtures.trailingSnapshots()
    }

    var readiness: ReadinessResult {
        ReadinessEngine.evaluate(snapshot: today, baseline: baseline)
    }

    var isDemoMode: Bool {
        today.origin == .demo
    }
}
