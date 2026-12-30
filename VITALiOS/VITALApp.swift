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
                    model.enqueueHistoricalRecord(event)
                }
                .onReceive(scanner.historicalMetadataEvents) { event in
                    model.enqueueHistoricalMetadata(event) { token in
                        scanner.acknowledgeHistoricalChunk(token)
                    }
                }
                .onChange(of: scanner.firmwareRevision) { _ in
                    reDecodeStoredWhoopR18HistoryIfReady()
                }
                .onChange(of: scanner.hardwareRevision) { _ in
                    reDecodeStoredWhoopR18HistoryIfReady()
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

    private func reDecodeStoredWhoopR18HistoryIfReady() {
        guard let deviceID = scanner.connectedDeviceIdentifier,
              scanner.firmwareRevision == "50.44.1.0",
              scanner.hardwareRevision == "WG50_r45" else { return }
        Task {
            await model.redecodeStoredWhoopR18History(
                deviceID: deviceID,
                firmwareRevision: scanner.firmwareRevision,
                hardwareRevision: scanner.hardwareRevision
            )
        }
    }
}
