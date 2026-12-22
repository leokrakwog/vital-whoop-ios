import SwiftUI

@main
struct VITALApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = AppModel()
    @StateObject private var scanner = WhoopBLEScanner()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environmentObject(scanner)
                .onReceive(scanner.$heartRateBPM) { model.ingestLiveHeartRate($0) }
                .onChange(of: scenePhase) { phase in
                    guard phase != .active else { return }
                    Task { await model.flushPendingSave() }
                }
                .preferredColorScheme(.dark)
        }
    }
}
