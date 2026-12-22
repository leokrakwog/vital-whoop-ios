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
                .onReceive(scanner.$latestHeartRateEvent.compactMap { $0 }) { event in
                    model.ingestLiveMeasurement(
                        heartRateBPM: event.heartRateBPM,
                        rrIntervalsMilliseconds: event.rrIntervalsMilliseconds,
                        payload: event.rawPayload,
                        deviceID: event.deviceIdentifier,
                        timestamp: event.timestamp
                    )
                }
                .onChange(of: scenePhase) { phase in
                    guard phase != .active else { return }
                    model.stopSimulator()
                    Task { await model.flushPendingSave() }
                }
                .preferredColorScheme(.dark)
        }
    }
}
