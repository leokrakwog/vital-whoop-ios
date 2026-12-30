import SwiftUI
import Combine
import UniformTypeIdentifiers

struct DeviceView: View {
    private func channelLabel(_ uuid: String) -> String {
        uuid.split(separator: "-").first.map { String($0).uppercased() } ?? uuid.uppercased()
    }

    private func infoRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(VITALTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func protocolCounter(_ title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(VITALTheme.accent)
            Text(title.uppercased())
                .font(.system(size: 8, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(VITALTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var scanner: WhoopBLEScanner
    @State private var isImportPickerPresented = false
    @State private var importPickerError: String?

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
                    if scanner.deviceModelNumber != nil ||
                        scanner.firmwareRevision != nil ||
                        scanner.hardwareRevision != nil ||
                        scanner.manufacturerName != nil {
                        Panel {
                            SectionHeading(
                                title: "Identità dispositivo",
                                subtitle: "Informazioni standard del Device Information Service (180A)."
                            )
                            if let manufacturer = scanner.manufacturerName {
                                infoRow("Produttore", value: manufacturer)
                            }
                            if let model = scanner.deviceModelNumber {
                                infoRow("Modello", value: model)
                            }
                            if let hardware = scanner.hardwareRevision {
                                infoRow("Revisione hardware", value: hardware)
                            }
                            if let firmware = scanner.firmwareRevision {
                                infoRow("Firmware", value: firmware)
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
                                        Text(device.discoveryHint)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(device.isWhoopCandidate ? VITALTheme.accent : VITALTheme.muted)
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
                            SectionHeading(title: "Caratteristiche WHOOP rilevate", subtitle: "Canali di notifica e caratteristica comando del servizio GATT proprietario.")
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
                        SectionHeading(
                            title: "Protocollo WHOOP 5",
                            subtitle: "Handshake WHOOP 5, richiesta storico e ACK per chunk dopo il commit SQLite. I layout fisiologici non ancora verificati restano raw."
                        )
                        HStack(spacing: 12) {
                            protocolCounter("Notifiche", value: scanner.whoopNotificationsReceived)
                            protocolCounter("Frame validi", value: scanner.whoopFramesDecoded)
                            protocolCounter("Errori", value: scanner.whoopFrameErrors)
                        }
                        Text(scanner.activeNotificationChannels.isEmpty
                             ? "Nessun canale proprietario attivo."
                             : "Canali attivi: \(scanner.activeNotificationChannels.map { channelLabel($0) }.joined(separator: " · "))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(VITALTheme.muted)
                        if !scanner.activeNotificationChannels.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(scanner.activeNotificationChannels, id: \.self) { uuid in
                                    HStack(spacing: 8) {
                                        Text("Canale \(channelLabel(uuid))")
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        Spacer()
                                        Text("\(scanner.whoopNotificationsByChannel[uuid, default: 0]) notifiche")
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                            .foregroundStyle(VITALTheme.accent)
                                        Text(
                                            scanner.whoopLastNotificationByChannel[uuid]
                                                .map { $0.formatted(date: .omitted, time: .standard) }
                                                ?? "in attesa"
                                        )
                                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                                        .foregroundStyle(VITALTheme.muted)
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }
                        Text(scanner.whoopHistorySyncStatus)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(scanner.whoopHistorySyncReady ? VITALTheme.accent : VITALTheme.muted)
                        Text(scanner.whoopDataRangeStatus)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(VITALTheme.muted)
                        if let range = scanner.whoopDataRangeSummary {
                            Text("Pagine non ancora drenate: \(range.pagesBehind) / \(range.ringCapacity). È la coda del buffer circolare, non la quantità totale di sonno o storico disponibile.")
                                .font(.system(size: 10))
                                .foregroundStyle(VITALTheme.muted)
                        }
                        HStack(spacing: 10) {
                            Button {
                                scanner.requestHistoricalSync()
                            } label: {
                                Label("Sincronizza storico WHOOP", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VITALTheme.accent)
                            .foregroundStyle(.black)
                            .disabled(!scanner.whoopHistorySyncReady || scanner.isWhoopHistorySyncActive)

                            Text("ACK \(scanner.acknowledgedHistoricalChunks)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(VITALTheme.accent)
                        }
                        if let summary = scanner.latestWhoopFrameSummary {
                            Text(summary)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(VITALTheme.muted)
                        }
                    }
                    Panel {
                        SectionHeading(
                            title: "Cattura diagnostica protocollo",
                            subtitle: "Esporta frame storici WHOOP completi e validati per l'analisi del firmware."
                        )
                        Button {
                            guard let deviceID = scanner.connectedDeviceIdentifier else { return }
                            Task {
                                await model.prepareWhoopProtocolCaptureExport(
                                    deviceID: deviceID,
                                    modelNumber: scanner.deviceModelNumber,
                                    hardwareRevision: scanner.hardwareRevision,
                                    firmwareRevision: scanner.firmwareRevision
                                )
                            }
                        } label: {
                            HStack {
                                if model.isPreparingProtocolCapture {
                                    ProgressView().tint(.black)
                                } else {
                                    Image(systemName: "waveform.path.ecg")
                                }
                                Text(model.isPreparingProtocolCapture ? "Preparazione cattura…" : "Esporta cattura protocollo WHOOP")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(VITALTheme.accent)
                        .foregroundStyle(.black)
                        .disabled(model.isPreparingProtocolCapture || scanner.connectedDeviceIdentifier == nil)

                        if let url = model.protocolCaptureExportURL {
                            ShareLink(item: url, preview: SharePreview("VITAL WHOOP protocol capture")) {
                                Label("Condividi cattura JSON", systemImage: "square.and.arrow.up")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .tint(VITALTheme.accent)
                        }
                        Text(model.protocolCaptureStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                        Text("Include soltanto frame completi type 47/49/56 ricostruiti dalle notifiche salvate. Esclude i frame realtime type 40, HR/RR decodificati, campioni, seriale e identificativo Bluetooth del dispositivo. I frame storici raw possono comunque contenere dati fisiologici: condividi il file soltanto con chi deve analizzarli.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    if let diagnostics = model.whoopR26OpticalDiagnostics {
                        Panel {
                            SectionHeading(
                                title: "Finestre ottiche storiche · R26",
                                subtitle: "WHOOP 5 · 25 codici raw per record · passo temporale non validato · nessuna unità calibrata"
                            )
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(diagnostics.recordCount)")
                                        .font(.system(size: 28, weight: .bold, design: .rounded))
                                    Text("record R26").font(.system(size: 10, weight: .medium)).foregroundStyle(VITALTheme.muted)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(diagnostics.rawSampleCount)")
                                        .font(.system(size: 28, weight: .bold, design: .rounded))
                                    Text("codici raw ricostruiti").font(.system(size: 10, weight: .medium)).foregroundStyle(VITALTheme.muted)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(diagnostics.distinctBurstCount)")
                                        .font(.system(size: 28, weight: .bold, design: .rounded))
                                    Text("burst distinti").font(.system(size: 10, weight: .medium)).foregroundStyle(VITALTheme.muted)
                                }
                            }
                            if let minCode = diagnostics.minimumBaseCode,
                               let medianCode = diagnostics.medianBaseCode,
                               let maxCode = diagnostics.maximumBaseCode {
                                Text("Base raw min / mediana / max: \(minCode) / \(String(format: "%.0f", medianCode)) / \(maxCode)")
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(VITALTheme.muted)
                            }
                            Text("Indici consecutivi: \(diagnostics.consecutiveRecordTransitions)/\(diagnostics.recordTransitionCount) · status raw distinti: \(diagnostics.distinctMotionSummaryRawCount) · padding non-zero: \(diagnostics.nonzeroPaddingCount)")
                                .font(.system(size: 10)).foregroundStyle(VITALTheme.muted)
                            if let rawMin = diagnostics.minimumReconstructedCode,
                               let rawMedian = diagnostics.medianReconstructedCode,
                               let rawMax = diagnostics.maximumReconstructedCode {
                                Text("Codici ricostruiti min / mediana / max: \(rawMin) / \(String(format: "%.1f", rawMedian)) / \(rawMax)")
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(VITALTheme.muted)
                            }
                            Text("Delta raw · +\(diagnostics.positiveDeltaCount) / −\(diagnostics.negativeDeltaCount) / 0 \(diagnostics.zeroDeltaCount) · saturazioni Int16: +\(diagnostics.saturatedPositiveDeltaCount) / −\(diagnostics.saturatedNegativeDeltaCount)")
                                .font(.system(size: 10)).foregroundStyle(VITALTheme.muted)
                            Text("Footer grezzi non-zero · on-wrist: \(diagnostics.nonzeroOnWristSummaryCount) · signal-acceptance: \(diagnostics.nonzeroSignalAcceptanceCount). Nessuna lunghezza d'onda o calibrazione, nessuna SpO2 e nessun uso per sonno, HRV o Readiness.")
                                .font(.system(size: 10)).foregroundStyle(VITALTheme.muted)
                            if let first = diagnostics.firstRecordAt, let last = diagnostics.lastRecordAt {
                                Text("Intervallo: \(first.formatted(date: .abbreviated, time: .shortened)) – \(last.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 10)).foregroundStyle(VITALTheme.muted)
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
                            Label("\(model.storedHistoricalRecordCount) record storici", systemImage: "clock.arrow.circlepath")
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(VITALTheme.accent)
                        Text("Sono conservati soltanto dati WHOOP o importati. Il simulatore è isolato e non contamina la cronologia reale.")
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(
                            title: "Esportazione dati",
                            subtitle: "Crea un backup locale con snapshot, campioni, payload BLE, record storici e impostazioni personali supportate."
                        )
                        Button {
                            Task { await model.prepareDataExport() }
                        } label: {
                            HStack {
                                if model.isPreparingExport {
                                    ProgressView().tint(.black)
                                } else {
                                    Image(systemName: "square.and.arrow.down")
                                }
                                Text(model.isPreparingExport ? "Preparazione…" : "Prepara archivio JSON")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(VITALTheme.accent)
                        .foregroundStyle(.black)
                        .disabled(model.isPreparingExport)

                        if let url = model.dataExportURL {
                            ShareLink(item: url, preview: SharePreview("VITAL data archive")) {
                                Label("Condividi o salva archivio", systemImage: "square.and.arrow.up")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .tint(VITALTheme.accent)
                        }
                        Text(model.exportStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                        Button {
                            isImportPickerPresented = true
                        } label: {
                            Label(
                                model.isImportingArchive ? "Importazione…" : "Importa archivio VITAL",
                                systemImage: "square.and.arrow.down.on.square"
                            )
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(VITALTheme.accent)
                        .disabled(model.isImportingArchive)

                        Text(model.archiveImportStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(VITALTheme.muted)
                        Text("I payload binari sono inclusi come Base64. Il backup include al massimo gli ultimi 50.000 campioni, frame raw e record storici, oltre alla FC massima personale valida. In importazione le impostazioni del backup vengono applicate soltanto se sul dispositivo non esiste già un valore locale valido; gli identificativi Bluetooth restano esclusi.")
                            .font(.system(size: 10))
                            .foregroundStyle(VITALTheme.muted)
                    }
                    Panel {
                        SectionHeading(title: "Limiti di questa fase")
                        Text("VITAL legge HR/RR, batteria e informazioni standard del dispositivo e decodifica il packet realtime WHOOP type 40. Dopo tutti e quattro i canali proprietari attivi, invia CLIENT_HELLO e, se accettato, SEND_HISTORICAL_DATA (22). Sul profilo fisico WG50_r45 / 50.44.1.0, R18 e R26 sono decodificati strutturalmente: R18 resta diagnostico e R26 conserva codici ottici raw senza calibrazione né interpretazione SpO2. Gli altri layout type 47 restano opachi. I metadata type 49 gestiscono START/END/COMPLETE; ogni END è salvato atomicamente con frame e token originali prima dell'ACK 23. Non vengono inviati comandi di cancellazione, trim o modifica distruttiva dello storico. Gli altri firmware richiedono catture e validazione separate.")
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
        .fileImporter(
            isPresented: $isImportPickerPresented,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await model.importDataArchive(from: url) }
            case .failure(let error):
                importPickerError = error.localizedDescription
            }
        }
        .alert(
            "Importazione archivio",
            isPresented: Binding(
                get: { importPickerError != nil },
                set: { if !$0 { importPickerError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { importPickerError = nil }
        } message: {
            Text(importPickerError ?? "")
        }
    }
}
