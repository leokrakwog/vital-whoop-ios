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
                        timestamp: event.timestamp,
                        receivedAt: event.receivedAt,
                        serviceUUID: event.serviceUUID,
                        characteristicUUID: event.characteristicUUID
                    )
                }
                .onReceive(scanner.historicalRecordEvents) { event in
                    model.ingestHistoricalRecord(
                        event.record,
                        deviceID: event.deviceIdentifier,
                        serviceUUID: event.serviceUUID,
                        characteristicUUID: event.characteristicUUID,
                        receivedAt: event.receivedAt
                    )
                }
                .onReceive(scanner.historicalMetadataEvents) { event in
                    model.ingestHistoricalMetadata(
                        event.metadata,
                        deviceID: event.deviceIdentifier,
                        serviceUUID: event.serviceUUID,
                        characteristicUUID: event.characteristicUUID,
                        receivedAt: event.receivedAt
                    )
                }
                .onReceive(scanner.$latestWhoopRawNotification.compactMap { $0 }) { event in
                    model.ingestWhoopRawNotification(
                        payload: event.payload,
                        serviceUUID: event.serviceUUID,
                        characteristicUUID: event.characteristicUUID,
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
