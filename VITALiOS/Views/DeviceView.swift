import SwiftUI
import Combine

struct DeviceView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var scanner: WhoopBLEScanner

    var body: some View {
        ScreenBackground {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("DISPOSITIVO").font(.system(size: 28, weight: .black, design: .rounded)).tracking(2)
                        Text("Connessione locale Bluetooth LE").font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        HStack(spacing: 12) {
                            Image(systemName: "wave.3.right")
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundStyle(VITALTheme.accent)
                                .frame(width: 48, height: 48)
                                .background(VITALTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(scanner.connectedDeviceName ?? "WHOOP 5.0 / MG").font(.system(size: 15, weight: .bold))
                                Text(scanner.connectedDeviceName == nil ? "Ricerca e collegamento BLE" : "Collegamento attivo")
                                    .font(.system(size: 11)).foregroundStyle(VITALTheme.muted)
                            }
                            Spacer()
                            if let battery = scanner.batteryPercentage {
                                Label("\(battery)%", systemImage: "battery.100")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(VITALTheme.accent)
                            }
                        }
                        Text(scanner.status)
                            .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                        if let heartRate = scanner.heartRateBPM {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(heartRate)").font(.system(size: 42, weight: .bold, design: .rounded))
                                Text("BPM LIVE").font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1).foregroundStyle(VITALTheme.muted)
                                Spacer()
                                Text("\(scanner.latestRRIntervals.count) RR")
                                    .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(VITALTheme.accent)
                            }
                            .padding(.vertical, 4)
                        }
                        HStack(spacing: 10) {
                            if scanner.connectedDeviceName == nil {
                                Button {
                                    scanner.isScanning ? scanner.stopScan() : scanner.startScan()
                                } label: {
                                    Label(scanner.isScanning ? "Interrompi" : "Scansiona", systemImage: scanner.isScanning ? "stop.fill" : "antenna.radiowaves.left.and.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(VITALTheme.accent)
                                .foregroundStyle(.black)
                            } else {
                                Button(role: .destructive) {
                                    scanner.disconnect()
                                } label: {
                                    Label("Disconnetti", systemImage: "xmark.circle")
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    if !scanner.devices.isEmpty && scanner.connectedDeviceName == nil {
                        Panel {
                            SectionHeading(title: "Dispositivi rilevati")
                            ForEach(scanner.devices) { device in
                                HStack(spacing: 10) {
                                    Image(systemName: "watchface.applewatch.case")
                                        .foregroundStyle(VITALTheme.accent)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(device.name).font(.system(size: 13, weight: .semibold))
                                        Text("Segnale \(device.rssi) dBm")
                                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(VITALTheme.muted)
                                    }
                                    Spacer()
                                    Button("Connetti") { scanner.connect(to: device.id) }
                                        .font(.system(size: 11, weight: .semibold))
                                        .buttonStyle(.bordered)
                                        .tint(VITALTheme.accent)
                                }
                            }
                        }
                    }
                    if !scanner.whoopCharacteristics.isEmpty {
                        Panel {
                            SectionHeading(title: "Caratteristiche WHOOP rilevate", subtitle: "Sola ispezione GATT · nessun comando inviato")
                            ForEach(scanner.whoopCharacteristics, id: \.self) { uuid in
                                HStack {
                                    Text(uuid)
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    Spacer()
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(VITALTheme.accent)
                                }
                            }
                        }
                    }
                    Panel {
                        SectionHeading(title: "Simulatore locale", subtitle: "Genera campioni sintetici per verificare l'interfaccia senza il WHOOP.")
                        HStack(spacing: 8) {
                            Circle()
                                .fill(model.simulatorIsRunning ? VITALTheme.warning : VITALTheme.muted)
                                .frame(width: 8, height: 8)
                            Text(model.simulatorIsRunning ? "SIMULAZIONE ATTIVA · NON È UN WHOOP" : "SIMULATORE FERMO")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .tracking(0.7)
                                .foregroundStyle(model.simulatorIsRunning ? VITALTheme.warning : VITALTheme.muted)
                            Spacer()
                            Text("\(model.simulatorPacketCount) pacchetti")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        if let batch = model.simulatedBatch {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(batch.heartRateBPM)")
                                    .font(.system(size: 38, weight: .bold, design: .rounded))
                                Text("BPM SIMULATI")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .tracking(0.8)
                                    .foregroundStyle(VITALTheme.muted)
                                Spacer()
                                Text("\(batch.rrIntervalsMilliseconds.count) RR")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(VITALTheme.warning)
                            }
                        } else {
                            Text("Il simulatore genera HR e intervalli RR sintetici. I campioni hanno origine SIMULATED e non vengono salvati nel database WHOOP né usati per la readiness.")
                                .font(.system(size: 11))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        Button {
                            model.simulatorIsRunning ? model.stopSimulator() : model.startSimulator()
                        } label: {
                            Label(
                                model.simulatorIsRunning ? "Ferma simulatore" : "Avvia simulatore",
                                systemImage: model.simulatorIsRunning ? "stop.fill" : "play.fill"
                            )
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                        }
                        .buttonStyle(.bordered)
                        .tint(model.simulatorIsRunning ? VITALTheme.warning : VITALTheme.accent)
                    }
                    Panel {
                        SectionHeading(title: "Archivio SQLite")
                        Text(model.storageStatus)
                            .font(.system(size: 12))
                            .foregroundStyle(VITALTheme.muted)
                        HStack(spacing: 14) {
                            Label("\(model.storedSampleCount) campioni", systemImage: "waveform.path")
                            Label("\(model.storedRawFrameCount) frame raw", systemImage: "internaldrive")
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(VITALTheme.accent)
                        Text("Sono conservati soltanto dati WHOOP o importati. Il simulatore è isolato e non contamina la cronologia reale.")
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(title: "Limiti di questa fase")
                        Text("VITAL si collega e prova a leggere HR/RR e batteria tramite i servizi Bluetooth standard. Non esegue ancora il pairing del canale proprietario, la decodifica dello storico o il backfill completo. Questi passaggi verranno aggiunti dopo l'audit dei record WHOOP 5.0 e verificati sul tuo firmware 50.41.1.0.")
                            .font(.system(size: 12)).foregroundStyle(VITALTheme.muted)
                    }
                }
                .padding(18)
            }
        }
        .onDisappear {
            scanner.stopScan()
            model.stopSimulator()
        }
    }
}
