import Foundation
import CoreBluetooth
import Combine
import VITALCore

struct NearbyDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
    let discoveryHint: String
    let isWhoopCandidate: Bool
    let isWhoop5Candidate: Bool
}

@MainActor
final class WhoopBLEScanner: NSObject, ObservableObject {
    private enum CommandWriteKind: Equatable {
        case clientHello
        case dataRangeProbe
        case historyRequest
        case historyAcknowledgement
    }
    private struct QueuedCommandWrite {
        let kind: CommandWriteKind
        let data: Data
    }

    private static let serviceUUID = CBUUID(string: Whoop5GATTProfile.serviceUUID)
    private static let commandCharacteristicUUID = CBUUID(string: Whoop5GATTProfile.commandCharacteristicUUID)
    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private static let batteryServiceUUID = CBUUID(string: "180F")
    private static let batteryLevelUUID = CBUUID(string: "2A19")
    private static let deviceInformationServiceUUID = CBUUID(string: "180A")
    private static let modelNumberStringUUID = CBUUID(string: "2A24")
    private static let firmwareRevisionStringUUID = CBUUID(string: "2A26")
    private static let hardwareRevisionStringUUID = CBUUID(string: "2A27")
    private static let manufacturerNameStringUUID = CBUUID(string: "2A29")
    private static let preferredPeripheralDefaultsKey = "vital.whoop.preferredPeripheralIdentifier"
    private static let preferredPeripheralIsWhoop5Key = "vital.whoop.preferredPeripheralIsWhoop5"
    private static let scanTimeoutNanoseconds: UInt64 = 20_000_000_000
    private static let connectionTimeoutNanoseconds: UInt64 = 15_000_000_000
    private static let serviceDiscoveryTimeoutNanoseconds: UInt64 = 12_000_000_000
    private static let reconnectDelaysSeconds: [UInt64] = [2, 5, 10, 20]

    @Published private(set) var status = "Inizializzazione Bluetooth…"
    @Published private(set) var devices: [NearbyDevice] = []
    @Published private(set) var isScanning = false
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var connectedDeviceIdentifier: String?
    @Published private(set) var heartRateBPM: Int?
    @Published private(set) var latestRRIntervals: [Double] = []
    @Published private(set) var latestHeartRateEvent: HeartRateNotificationEvent?
    @Published private(set) var latestWhoopRawNotification: WhoopRawNotificationEvent?
    @Published private(set) var batteryPercentage: Int?
    @Published private(set) var deviceModelNumber: String?
    @Published private(set) var firmwareRevision: String?
    @Published private(set) var hardwareRevision: String?
    @Published private(set) var manufacturerName: String?
    @Published private(set) var whoopCharacteristics: [String] = []
    @Published private(set) var activeNotificationChannels: [String] = []
    @Published private(set) var whoopNotificationsReceived = 0
    @Published private(set) var whoopNotificationsByChannel: [String: Int] = [:]
    @Published private(set) var whoopLastNotificationByChannel: [String: Date] = [:]
    @Published private(set) var whoopFramesDecoded = 0
    @Published private(set) var whoopFrameErrors = 0
    @Published private(set) var latestWhoopFrameSummary: String?
    @Published private(set) var whoopHistorySyncReady = false
    @Published private(set) var isWhoopHistorySyncActive = false
    @Published private(set) var whoopHistorySyncStatus = "In attesa della connessione WHOOP."
    @Published private(set) var whoopDataRangeSummary: Whoop5DataRange?
    @Published private(set) var whoopDataRangeStatus = "GET_DATA_RANGE non ancora interrogato."
    @Published private(set) var acknowledgedHistoricalChunks = 0
    let historicalRecordEvents = PassthroughSubject<WhoopHistoricalRecordNotificationEvent, Never>()
    let historicalMetadataEvents = PassthroughSubject<WhoopHistoricalMetadataNotificationEvent, Never>()

    private var central: CBCentralManager!
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var pendingConnectionID: UUID?
    private var timedOutConnectionID: UUID?
    private var userRequestedDisconnect = false
    private var connectedPeripheralUsesWhoop5RR = false
    /// Generic BLE devices use the SIG unit. WHOOP 5 RR is enabled only after a
    /// firmware/hardware profile with an observed encoding has been identified.
    private var standardHeartRateRRUnit: StandardHeartRateRRUnit? {
        guard connectedPeripheralUsesWhoop5RR else { return .bluetoothSIG1024HzTicks }
        return StandardHeartRateRRUnit.whoop5Profile(
            firmwareRevision: firmwareRevision,
            hardwareRevision: hardwareRevision
        )
    }
    private var reconnectAttempt = 0
    private var scanTimeoutTask: Task<Void, Never>?
    private var connectionTimeoutTask: Task<Void, Never>?
    private var serviceDiscoveryTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var notificationPipeline = Whoop5NotificationPipeline()
    private var commandCharacteristic: CBCharacteristic?
    private var supportedWhoopNotificationChannels: Set<String> = []
    private var queuedCommandWrites: [QueuedCommandWrite] = []
    private var inFlightCommandWrite: QueuedCommandWrite?
    private var clientHelloQueued = false
    private var clientHelloAccepted = false
    private var clientHelloTimeoutTask: Task<Void, Never>?
    private var historyRequestSequence: UInt8?
    private var dataRangeProbeSequence: UInt8?
    private var dataRangeProbeTimeoutTask: Task<Void, Never>?
    private var nextWhoopCommandSequence: UInt8 = 2
    private var historyWatchdogTask: Task<Void, Never>?
    private var requiresDeviceInformationBeforeHandshake = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    private var preferredPeripheralIdentifier: UUID? {
        guard let value = UserDefaults.standard.string(forKey: Self.preferredPeripheralDefaultsKey) else {
            return nil
        }
        return UUID(uuidString: value)
    }

    func startScan() {
        guard central.state == .poweredOn else {
            status = "Attiva il Bluetooth e autorizza VITAL nelle impostazioni."
            return
        }
        guard connectedPeripheral == nil, pendingConnectionID == nil else {
            status = "Disconnetti o attendi il collegamento già in corso."
            return
        }

        scanTimeoutTask?.cancel()
        devices.removeAll()
        discoveredPeripherals.removeAll()

        // Some firmware/device states do not advertise the custom service UUID.
        // Scan broadly, then rank candidates by WHOOP name or advertised service.
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        isScanning = true
        status = "Ricerca BLE in corso. I dispositivi WHOOP riconoscibili vengono mostrati per primi…"
        scheduleScanTimeout()
    }

    func stopScan() {
        scanTimeoutTask?.cancel()
        scanTimeoutTask = nil
        central.stopScan()
        isScanning = false
        if connectedPeripheral == nil, pendingConnectionID == nil {
            status = devices.isEmpty
                ? "Nessun dispositivo BLE rilevato."
                : "Ricerca terminata. Verifica il dispositivo prima di collegarti."
        }
    }

    private func scheduleScanTimeout() {
        scanTimeoutTask?.cancel()
        scanTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.scanTimeoutNanoseconds)
            } catch {
                return
            }
            guard let self, self.isScanning else { return }
            self.central.stopScan()
            self.isScanning = false
            self.scanTimeoutTask = nil
            let candidateCount = self.devices.filter(\.isWhoopCandidate).count
            self.status = candidateCount > 0
                ? "Ricerca terminata. Trovati \(candidateCount) possibili dispositivi WHOOP."
                : "Ricerca terminata: nessun WHOOP identificabile. Verifica che il bracciale sia vicino e riavvia la ricerca."
        }
    }

    func connect(to id: UUID) {
        guard central.state == .poweredOn,
              let peripheral = discoveredPeripherals[id] else {
            status = "Dispositivo non più disponibile. Ripeti la ricerca."
            return
        }

        scanTimeoutTask?.cancel()
        reconnectTask?.cancel()
        reconnectTask = nil
        central.stopScan()
        isScanning = false
        UserDefaults.standard.set(id.uuidString, forKey: Self.preferredPeripheralDefaultsKey)
        let isWhoop5Candidate = devices.first(where: { $0.id == id })?.isWhoop5Candidate ?? false
        UserDefaults.standard.set(isWhoop5Candidate, forKey: Self.preferredPeripheralIsWhoop5Key)
        connectedPeripheralUsesWhoop5RR = isWhoop5Candidate
        userRequestedDisconnect = false
        reconnectAttempt = 0
        beginConnection(to: peripheral)
    }

    private func beginConnection(to peripheral: CBPeripheral) {
        guard central.state == .poweredOn else {
            status = "Bluetooth non disponibile: collegamento sospeso."
            return
        }
        if preferredPeripheralIdentifier == peripheral.identifier {
            connectedPeripheralUsesWhoop5RR = UserDefaults.standard.bool(forKey: Self.preferredPeripheralIsWhoop5Key)
        }
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = peripheral.identifier
        timedOutConnectionID = nil
        status = "Connessione a \(peripheral.name ?? "WHOOP")…"
        central.connect(peripheral, options: nil)
        scheduleConnectionTimeout(for: peripheral)
    }

    private func scheduleConnectionTimeout(for peripheral: CBPeripheral) {
        connectionTimeoutTask?.cancel()
        let identifier = peripheral.identifier
        connectionTimeoutTask = Task { [weak self, weak peripheral] in
            do {
                try await Task.sleep(nanoseconds: Self.connectionTimeoutNanoseconds)
            } catch {
                return
            }
            guard let self, let peripheral,
                  self.connectedPeripheral == nil,
                  self.pendingConnectionID == identifier else { return }

            self.pendingConnectionID = nil
            self.timedOutConnectionID = identifier
            self.connectionTimeoutTask = nil
            self.status = "Connessione scaduta. Avvicina il WHOOP e riprovo automaticamente."
            self.central.cancelPeripheralConnection(peripheral)
        }
    }

    private func restorePreferredPeripheralIfAvailable() {
        guard !userRequestedDisconnect,
              connectedPeripheral == nil,
              pendingConnectionID == nil,
              reconnectTask == nil,
              let identifier = preferredPeripheralIdentifier else { return }

        let peripherals = central.retrievePeripherals(withIdentifiers: [identifier])
        guard let peripheral = peripherals.first else {
            status = "WHOOP precedente non ancora disponibile. Premi Scansiona per ritrovarlo."
            return
        }
        discoveredPeripherals[identifier] = peripheral
        status = "Tentativo di riconnessione al WHOOP memorizzato…"
        beginConnection(to: peripheral)
    }

    private func scheduleReconnect(for peripheral: CBPeripheral, detail: String) {
        guard !userRequestedDisconnect,
              preferredPeripheralIdentifier == peripheral.identifier,
              central.state == .poweredOn else { return }

        guard reconnectAttempt < Self.reconnectDelaysSeconds.count else {
            status = "Riconnessione automatica sospesa dopo \(reconnectAttempt) tentativi. Premi Scansiona per riprovare."
            return
        }

        reconnectTask?.cancel()
        let delay = Self.reconnectDelaysSeconds[reconnectAttempt]
        reconnectAttempt += 1
        let attempt = reconnectAttempt
        status = "\(detail) · nuovo tentativo \(attempt)/\(Self.reconnectDelaysSeconds.count) tra \(delay)s."
        reconnectTask = Task { [weak self, weak peripheral] in
            do {
                try await Task.sleep(nanoseconds: delay * 1_000_000_000)
            } catch {
                return
            }
            guard let self, let peripheral,
                  !self.userRequestedDisconnect,
                  self.preferredPeripheralIdentifier == peripheral.identifier,
                  self.connectedPeripheral == nil,
                  self.pendingConnectionID == nil,
                  self.central.state == .poweredOn else { return }
            self.reconnectTask = nil
            self.beginConnection(to: peripheral)
        }
    }

    /// On the exact validated profile, probe ring-buffer backlog read-only; always fall back to history.
    func requestHistoricalSync() {
        guard whoopHistorySyncReady else {
            whoopHistorySyncStatus = "Sincronizzazione non pronta: attendo CLIENT_HELLO."
            return
        }
        guard !isWhoopHistorySyncActive else {
            whoopHistorySyncStatus = "Sincronizzazione storico già in corso."
            return
        }
        guard commandCharacteristic != nil else {
            whoopHistorySyncStatus = "Caratteristica comando WHOOP non disponibile."
            return
        }

        isWhoopHistorySyncActive = true
        historyRequestSequence = nil
        if firmwareRevision == "50.44.1.0", hardwareRevision == "WG50_r45" {
            let sequence = takeWhoopCommandSequence()
            dataRangeProbeSequence = sequence
            whoopDataRangeSummary = nil
            whoopDataRangeStatus = "Interrogo il buffer circolare (sola lettura)…"
            whoopHistorySyncStatus = "Preflight diagnostico GET_DATA_RANGE (34)…"
            enqueueCommandWrite(
                kind: .dataRangeProbe,
                bytes: Whoop5CommandCodec.dataRangeRequestFrame(sequence: sequence)
            )
        } else {
            whoopDataRangeStatus = "Profilo non validato per GET_DATA_RANGE: richiesta storico diretta."
            beginHistoricalDataRequest()
        }
    }

    private func beginHistoricalDataRequest() {
        guard whoopHistorySyncReady, isWhoopHistorySyncActive, historyRequestSequence == nil else { return }
        dataRangeProbeTimeoutTask?.cancel()
        dataRangeProbeTimeoutTask = nil
        dataRangeProbeSequence = nil
        let sequence = takeWhoopCommandSequence()
        historyRequestSequence = sequence
        whoopHistorySyncStatus = "Invio SEND_HISTORICAL_DATA (22)…"
        enqueueCommandWrite(
            kind: .historyRequest,
            bytes: Whoop5CommandCodec.historyRequestFrame(sequence: sequence)
        )
        armHistoryWatchdog()
    }

    private func armDataRangeProbeTimeout() {
        dataRangeProbeTimeoutTask?.cancel()
        dataRangeProbeTimeoutTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
            guard let self, self.dataRangeProbeSequence != nil, self.isWhoopHistorySyncActive else { return }
            self.dataRangeProbeSequence = nil
            self.dataRangeProbeTimeoutTask = nil
            self.whoopDataRangeStatus = "Nessuna risposta GET_DATA_RANGE entro 2,5 s: proseguo con lo storico."
            self.beginHistoricalDataRequest()
        }
    }

    /// Sends command 23 only after AppModel confirms the HISTORY_END chunk and
    /// its raw boundary frame have committed to SQLite in one transaction.
    func acknowledgeHistoricalChunk(_ endToken: Data) {
        guard endToken.count == 8 else {
            whoopHistorySyncStatus = "ACK sospeso: token HISTORY_END non valido (servono 8 byte)."
            return
        }
        guard whoopHistorySyncReady, commandCharacteristic != nil else {
            whoopHistorySyncStatus = "ACK sospeso: sessione WHOOP non pronta."
            return
        }

        do {
            let sequence = takeWhoopCommandSequence()
            let frame = try Whoop5CommandCodec.historyAcknowledgementFrame(
                sequence: sequence,
                endToken: endToken
            )
            whoopHistorySyncStatus = "Chunk salvato in SQLite · invio ACK 23 con token originale…"
            enqueueCommandWrite(kind: .historyAcknowledgement, bytes: frame)
        } catch {
            whoopHistorySyncStatus = "ACK non generato: \(error.localizedDescription)"
        }
    }

    private func takeWhoopCommandSequence() -> UInt8 {
        let value = nextWhoopCommandSequence
        nextWhoopCommandSequence &+= 1
        return value
    }

    private func enqueueCommandWrite(kind: CommandWriteKind, bytes: [UInt8]) {
        queuedCommandWrites.append(QueuedCommandWrite(kind: kind, data: Data(bytes)))
        pumpCommandWriteQueue()
    }

    private func pumpCommandWriteQueue() {
        guard inFlightCommandWrite == nil,
              !queuedCommandWrites.isEmpty,
              let peripheral = connectedPeripheral,
              let characteristic = commandCharacteristic else { return }
        guard characteristic.properties.contains(.write) else {
            whoopHistorySyncStatus = "La caratteristica comando non supporta write con risposta: nessun comando inviato."
            queuedCommandWrites.removeAll()
            return
        }

        let next = queuedCommandWrites.removeFirst()
        inFlightCommandWrite = next
        peripheral.writeValue(next.data, for: characteristic, type: .withResponse)
    }

    private func maybeStartWhoopClientHello() {
        guard !clientHelloQueued, !clientHelloAccepted,
              !supportedWhoopNotificationChannels.isEmpty,
              Set(activeNotificationChannels) == supportedWhoopNotificationChannels else { return }
        guard !requiresDeviceInformationBeforeHandshake ||
              (firmwareRevision != nil && hardwareRevision != nil) else {
            whoopHistorySyncStatus = "Canali WHOOP sottoscritti · attendo firmware e hardware prima dell'handshake."
            return
        }
        guard commandCharacteristic?.properties.contains(.write) == true else {
            whoopHistorySyncStatus = "Canali di notifica attivi, ma la caratteristica comando non espone write con risposta."
            return
        }

        clientHelloQueued = true
        whoopHistorySyncStatus = "Canali WHOOP sottoscritti · invio CLIENT_HELLO…"
        enqueueCommandWrite(kind: .clientHello, bytes: Whoop5CommandCodec.clientHelloFrame)
    }

    private func handleWhoopCommandResponse(_ frame: Whoop5Frame) {
        guard let response = Whoop5CommandCodec.response(from: frame) else { return }

        if response.command == 145, response.originSequence == 1 {
            if response.result == 1 {
                guard !clientHelloAccepted else { return }
                clientHelloTimeoutTask?.cancel()
                clientHelloTimeoutTask = nil
                clientHelloAccepted = true
                whoopHistorySyncReady = true
                whoopHistorySyncStatus = "CLIENT_HELLO accettato · avvio sincronizzazione storico."
                requestHistoricalSync()
            } else if response.result != 2 {
                whoopHistorySyncStatus = "CLIENT_HELLO rifiutato dal dispositivo (result \(response.result))."
            }
            return
        }

        if response.command == Whoop5CommandCodec.getDataRangeCommand,
           let expectedSequence = dataRangeProbeSequence, response.originSequence == expectedSequence {
            if response.result == 2 {
                whoopDataRangeStatus = "GET_DATA_RANGE in elaborazione (PENDING)…"
                return
            }
            dataRangeProbeTimeoutTask?.cancel()
            dataRangeProbeTimeoutTask = nil
            dataRangeProbeSequence = nil
            if response.result == 1, let range = Whoop5DataRangeParser.parse(frame) {
                whoopDataRangeSummary = range
                whoopDataRangeStatus = "Buffer circolare: \(range.pagesBehind) pagine in attesa · W \(range.writePointer) / R \(range.readPointer) / capacità \(range.ringCapacity)."
            } else if response.result == 1 {
                whoopDataRangeStatus = "GET_DATA_RANGE risposto, ma i puntatori non superano i controlli di integrità."
            } else {
                whoopDataRangeStatus = "GET_DATA_RANGE non supportato/respinto (result \(response.result)); proseguo."
            }
            beginHistoricalDataRequest()
            return
        }

        if response.command == Whoop5CommandCodec.sendHistoricalDataCommand,
           let expectedSequence = historyRequestSequence,
           response.originSequence == expectedSequence {
            if response.result == 1 {
                whoopHistorySyncStatus = "Richiesta storico accettata · ricezione dei chunk in corso."
            } else if response.result != 2 {
                isWhoopHistorySyncActive = false
                historyWatchdogTask?.cancel()
                historyWatchdogTask = nil
                whoopHistorySyncStatus = "Richiesta storico rifiutata (result \(response.result))."
            }
        } else if response.command == Whoop5CommandCodec.historicalDataResultCommand,
                  response.result == 0 {
            whoopHistorySyncStatus = "Il firmware ha rifiutato un ACK storico; il chunk locale resta salvato."
        }
    }

    private func armClientHelloTimeout() {
        clientHelloTimeoutTask?.cancel()
        clientHelloTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 20_000_000_000)
            } catch {
                return
            }
            guard let self, !self.clientHelloAccepted else { return }
            self.clientHelloTimeoutTask = nil
            self.whoopHistorySyncStatus = "CLIENT_HELLO scritto ma risposta firmware non ricevuta entro 20 secondi."
        }
    }

    private func armHistoryWatchdog() {
        historyWatchdogTask?.cancel()
        historyWatchdogTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 90_000_000_000)
            } catch {
                return
            }
            guard let self, self.isWhoopHistorySyncActive else { return }
            self.isWhoopHistorySyncActive = false
            self.historyWatchdogTask = nil
            self.whoopHistorySyncStatus = "Nessun avanzamento dello storico da 90 secondi. I chunk non confermati restano sul cinturino."
        }
    }

    private func resetWhoopProtocolSession() {
        clientHelloTimeoutTask?.cancel()
        clientHelloTimeoutTask = nil
        dataRangeProbeTimeoutTask?.cancel()
        dataRangeProbeTimeoutTask = nil
        dataRangeProbeSequence = nil
        whoopDataRangeSummary = nil
        whoopDataRangeStatus = "GET_DATA_RANGE non ancora interrogato."
        historyWatchdogTask?.cancel()
        historyWatchdogTask = nil
        commandCharacteristic = nil
        requiresDeviceInformationBeforeHandshake = false
        deviceModelNumber = nil
        firmwareRevision = nil
        hardwareRevision = nil
        manufacturerName = nil
        whoopCharacteristics = []
        activeNotificationChannels = []
        supportedWhoopNotificationChannels.removeAll()
        queuedCommandWrites.removeAll()
        inFlightCommandWrite = nil
        clientHelloQueued = false
        clientHelloAccepted = false
        historyRequestSequence = nil
        nextWhoopCommandSequence = 2
        whoopHistorySyncReady = false
        isWhoopHistorySyncActive = false
        acknowledgedHistoricalChunks = 0
        whoopNotificationsReceived = 0
        whoopFramesDecoded = 0
        whoopFrameErrors = 0
        whoopNotificationsByChannel.removeAll()
        whoopLastNotificationByChannel.removeAll()
        latestWhoopFrameSummary = nil
        whoopHistorySyncStatus = "In attesa della connessione WHOOP."
    }

    func disconnect() {
        userRequestedDisconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        serviceDiscoveryTimeoutTask?.cancel()
        serviceDiscoveryTimeoutTask = nil
        let targetIdentifier = connectedPeripheral?.identifier ?? pendingConnectionID
        let targetPeripheral = connectedPeripheral
            ?? targetIdentifier.flatMap { discoveredPeripherals[$0] }
        pendingConnectionID = nil
        timedOutConnectionID = nil
        reconnectAttempt = 0
        UserDefaults.standard.removeObject(forKey: Self.preferredPeripheralDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.preferredPeripheralIsWhoop5Key)
        connectedPeripheralUsesWhoop5RR = false

        guard let targetPeripheral else {
            status = "Collegamento annullato."
            return
        }
        status = "Disconnessione richiesta…"
        central.cancelPeripheralConnection(targetPeripheral)
    }

    private func clearLiveState() {
        connectedDeviceName = nil
        connectedDeviceIdentifier = nil
        heartRateBPM = nil
        latestRRIntervals = []
        latestHeartRateEvent = nil
        batteryPercentage = nil
        deviceModelNumber = nil
        firmwareRevision = nil
        hardwareRevision = nil
        manufacturerName = nil
        whoopCharacteristics = []
        activeNotificationChannels = []
        connectedPeripheralUsesWhoop5RR = false
        notificationPipeline.reset()
        latestWhoopFrameSummary = nil
        resetWhoopProtocolSession()
    }

    private func isCurrentPeripheral(_ peripheral: CBPeripheral) -> Bool {
        connectedPeripheral?.identifier == peripheral.identifier ||
        pendingConnectionID == peripheral.identifier ||
        preferredPeripheralIdentifier == peripheral.identifier
    }
}

extension WhoopBLEScanner: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            scanTimeoutTask?.cancel()
            scanTimeoutTask = nil
            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            serviceDiscoveryTimeoutTask?.cancel()
            serviceDiscoveryTimeoutTask = nil
            reconnectTask?.cancel()
            reconnectTask = nil
            pendingConnectionID = nil
            connectedPeripheral = nil
            clearLiveState()
            isScanning = false
        }

        switch central.state {
        case .poweredOn:
            status = "Bluetooth pronto. Ricerca WHOOP disponibile."
            restorePreferredPeripheralIfAvailable()
        case .poweredOff:
            status = "Bluetooth disattivato."
        case .unauthorized:
            status = "Permesso Bluetooth negato. Abilitalo nelle Impostazioni di iOS."
        case .unsupported:
            status = "Bluetooth LE non supportato da questo dispositivo."
        case .resetting:
            status = "Bluetooth in ripristino…"
        case .unknown:
            status = "Stato Bluetooth non ancora disponibile."
        @unknown default:
            status = "Stato Bluetooth sconosciuto."
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        discoveredPeripherals[peripheral.identifier] = peripheral

        let advertisedServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let overflowServices = (advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID]) ?? []
        let serviceMatch = (advertisedServices + overflowServices).contains { $0 == Self.serviceUUID }
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let resolvedName = advertisedName ?? peripheral.name
        let displayName = resolvedName ?? "Dispositivo BLE \(peripheral.identifier.uuidString.prefix(6))"
        let nameMatch = displayName.localizedCaseInsensitiveContains("whoop")
        let compactName = displayName.lowercased().filter { !$0.isWhitespace }
        let whoop5NameMatch = compactName.contains("whoop5") || compactName.contains("whoopmg")
        let whoop5Candidate = serviceMatch || whoop5NameMatch
        let candidate = serviceMatch || nameMatch
        let hint: String
        if serviceMatch {
            hint = "Servizio WHOOP 5 annunciato"
        } else if nameMatch {
            hint = "Nome WHOOP rilevato · servizio da verificare"
        } else {
            hint = "BLE non identificato · verifica manualmente"
        }

        let item = NearbyDevice(
            id: peripheral.identifier,
            name: displayName,
            rssi: RSSI.intValue,
            discoveryHint: hint,
            isWhoopCandidate: candidate,
            isWhoop5Candidate: whoop5Candidate
        )
        if let index = devices.firstIndex(where: { $0.id == item.id }) {
            devices[index] = item
        } else {
            devices.append(item)
        }
        devices.sort {
            if $0.isWhoopCandidate != $1.isWhoopCandidate {
                return $0.isWhoopCandidate && !$1.isWhoopCandidate
            }
            return $0.rssi > $1.rssi
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard isCurrentPeripheral(peripheral) else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        pendingConnectionID = nil
        timedOutConnectionID = nil
        reconnectAttempt = 0
        connectedPeripheral = peripheral
        resetWhoopProtocolSession()
        peripheral.delegate = self
        connectedDeviceName = peripheral.name ?? "WHOOP"
        connectedDeviceIdentifier = peripheral.identifier.uuidString
        status = "Collegato. Ricerca servizi WHOOP, frequenza cardiaca e batteria…"
        serviceDiscoveryTimeoutTask?.cancel()
        serviceDiscoveryTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.serviceDiscoveryTimeoutNanoseconds)
            } catch {
                return
            }
            guard let self, self.connectedPeripheral?.identifier == peripheral.identifier else { return }
            self.serviceDiscoveryTimeoutTask = nil
            self.status = "Collegato, ma la discovery GATT non ha risposto entro 12 secondi."
        }
        peripheral.discoverServices([
            Self.serviceUUID,
            Self.heartRateServiceUUID,
            Self.batteryServiceUUID,
            Self.deviceInformationServiceUUID
        ])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard isCurrentPeripheral(peripheral) else { return }
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = nil
        connectedPeripheral = nil
        let detail = timedOutConnectionID == peripheral.identifier
            ? "Connessione scaduta"
            : "Connessione non riuscita: \(error?.localizedDescription ?? "errore Bluetooth")"
        timedOutConnectionID = nil
        if userRequestedDisconnect {
            clearLiveState()
            status = "Disconnesso."
        } else {
            scheduleReconnect(for: peripheral, detail: detail)
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard isCurrentPeripheral(peripheral) else { return }
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        serviceDiscoveryTimeoutTask?.cancel()
        serviceDiscoveryTimeoutTask = nil
        pendingConnectionID = nil
        connectedPeripheral = nil
        clearLiveState()

        if userRequestedDisconnect {
            timedOutConnectionID = nil
            status = "Dispositivo disconnesso."
        } else {
            let detail = timedOutConnectionID == peripheral.identifier
                ? "Connessione scaduta"
                : (error == nil ? "Collegamento interrotto" : "Disconnessione: \(error!.localizedDescription)")
            timedOutConnectionID = nil
            scheduleReconnect(for: peripheral, detail: detail)
        }
    }
}

extension WhoopBLEScanner: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        serviceDiscoveryTimeoutTask?.cancel()
        serviceDiscoveryTimeoutTask = nil

        guard error == nil, let services = peripheral.services else {
            status = "Errore durante la lettura dei servizi Bluetooth: \(error?.localizedDescription ?? "risposta non valida")."
            return
        }

        let foundWhoop = services.contains { $0.uuid == Self.serviceUUID }
        if foundWhoop {
            connectedPeripheralUsesWhoop5RR = true
            UserDefaults.standard.set(true, forKey: Self.preferredPeripheralIsWhoop5Key)
        }
        let foundHeartRate = services.contains { $0.uuid == Self.heartRateServiceUUID }
        let foundBattery = services.contains { $0.uuid == Self.batteryServiceUUID }
        let foundDeviceInfo = services.contains { $0.uuid == Self.deviceInformationServiceUUID }
        requiresDeviceInformationBeforeHandshake = foundDeviceInfo

        for service in services {
            if service.uuid == Self.serviceUUID {
                peripheral.discoverCharacteristics(nil, for: service)
            } else if service.uuid == Self.heartRateServiceUUID {
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            } else if service.uuid == Self.batteryServiceUUID {
                peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: service)
            } else if service.uuid == Self.deviceInformationServiceUUID {
                peripheral.discoverCharacteristics([
                    Self.modelNumberStringUUID,
                    Self.firmwareRevisionStringUUID,
                    Self.hardwareRevisionStringUUID,
                    Self.manufacturerNameStringUUID
                ], for: service)
            }
        }

        if foundWhoop {
            status = "Servizio WHOOP trovato. Ispezione passiva dei canali di notifica…"
        } else if foundHeartRate || foundBattery || foundDeviceInfo {
            status = "Servizi standard e/o informazioni dispositivo trovati. Il servizio proprietario WHOOP non è stato esposto."
        } else {
            status = "Connesso, ma non sono stati trovati i servizi WHOOP/HR/Batteria attesi."
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        guard error == nil, let characteristics = service.characteristics else {
            if service.uuid == Self.deviceInformationServiceUUID {
                requiresDeviceInformationBeforeHandshake = false
                maybeStartWhoopClientHello()
            }
            status = "Errore durante la lettura delle caratteristiche: \(error?.localizedDescription ?? "risposta non valida")."
            return
        }

        if service.uuid == Self.deviceInformationServiceUUID {
            let readableUUIDs = Set(
                characteristics
                    .filter { $0.properties.contains(.read) }
                    .map { $0.uuid }
            )
            requiresDeviceInformationBeforeHandshake =
                readableUUIDs.contains(Self.firmwareRevisionStringUUID) &&
                readableUUIDs.contains(Self.hardwareRevisionStringUUID)
            for characteristic in characteristics where characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if !requiresDeviceInformationBeforeHandshake {
                maybeStartWhoopClientHello()
            }
        }

        if service.uuid == Self.serviceUUID {
            whoopCharacteristics = characteristics.map { $0.uuid.uuidString.lowercased() }.sorted()
            commandCharacteristic = characteristics.first(where: { $0.uuid == Self.commandCharacteristicUUID })
            var supportedChannels: [String] = []
            for characteristic in characteristics {
                let uuid = characteristic.uuid.uuidString.lowercased()
                guard Whoop5GATTProfile.isNotificationCharacteristic(uuid) else { continue }
                if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                    supportedChannels.append(uuid)
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
            supportedWhoopNotificationChannels = Set(supportedChannels)
            status = supportedChannels.isEmpty
                ? "Servizio WHOOP trovato, ma nessun canale di notifica documentato è abilitato."
                : "Servizio WHOOP trovato. Sottoscrizione a \(supportedChannels.count) canali e preparazione sessione protocollo."
            maybeStartWhoopClientHello()
        }

        for characteristic in characteristics {
            if characteristic.uuid == Self.heartRateMeasurementUUID,
               characteristic.properties.contains(.notify) {
                peripheral.setNotifyValue(true, for: characteristic)
            } else if characteristic.uuid == Self.batteryLevelUUID,
                      characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        let uuid = characteristic.uuid.uuidString.lowercased()

        // Keep the WHOOP-channel counters separate from the standard 2A37 HR stream.
        guard Whoop5GATTProfile.isNotificationCharacteristic(uuid) else {
            if let error, characteristic.uuid == Self.heartRateMeasurementUUID {
                status = "Sottoscrizione HR standard non riuscita: \(error.localizedDescription)"
            }
            return
        }

        if let error {
            activeNotificationChannels.removeAll { $0 == uuid }
            status = "Sottoscrizione \(uuid) non riuscita: \(error.localizedDescription)"
            return
        }

        if characteristic.isNotifying {
            if !activeNotificationChannels.contains(uuid) {
                activeNotificationChannels.append(uuid)
                activeNotificationChannels.sort()
            }
            status = "Canali WHOOP attivi: \(activeNotificationChannels.count) sottoscrizioni."
        } else {
            activeNotificationChannels.removeAll { $0 == uuid }
        }
        maybeStartWhoopClientHello()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier,
              characteristic.uuid == Self.commandCharacteristicUUID,
              let completed = inFlightCommandWrite else { return }

        inFlightCommandWrite = nil
        if let error {
            let operation: String
            switch completed.kind {
            case .clientHello: operation = "CLIENT_HELLO"
            case .dataRangeProbe: operation = "GET_DATA_RANGE"
            case .historyRequest: operation = "SEND_HISTORICAL_DATA"
            case .historyAcknowledgement: operation = "ACK storico"
            }
            whoopHistorySyncStatus = "Scrittura \(operation) non riuscita: \(error.localizedDescription)"
            if completed.kind == .clientHello {
                clientHelloQueued = false
            }
            if completed.kind == .historyRequest {
                isWhoopHistorySyncActive = false
                historyWatchdogTask?.cancel()
                historyWatchdogTask = nil
            }
            queuedCommandWrites.removeAll()
            if completed.kind == .dataRangeProbe {
                dataRangeProbeTimeoutTask?.cancel()
                dataRangeProbeTimeoutTask = nil
                dataRangeProbeSequence = nil
                whoopDataRangeStatus = "Scrittura GET_DATA_RANGE non riuscita; tento comunque SEND_HISTORICAL_DATA."
                beginHistoricalDataRequest()
            }
            return
        }

        switch completed.kind {
        case .clientHello:
            whoopHistorySyncStatus = "CLIENT_HELLO confermato a livello GATT · in attesa della risposta firmware."
            armClientHelloTimeout()
        case .dataRangeProbe:
            whoopHistorySyncStatus = "GET_DATA_RANGE inviato · attendo la risposta diagnostica."
            if dataRangeProbeSequence != nil { armDataRangeProbeTimeout() }
        case .historyRequest:
            whoopHistorySyncStatus = "SEND_HISTORICAL_DATA inviato · in attesa dei pacchetti storici."
        case .historyAcknowledgement:
            acknowledgedHistoricalChunks += 1
            whoopHistorySyncStatus = "ACK storico \(acknowledgedHistoricalChunks) confermato a livello GATT."
        }
        pumpCommandWriteQueue()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        guard error == nil, let value = characteristic.value else {
            if characteristic.uuid == Self.firmwareRevisionStringUUID ||
               characteristic.uuid == Self.hardwareRevisionStringUUID {
                requiresDeviceInformationBeforeHandshake = false
                maybeStartWhoopClientHello()
            }
            if let error {
                status = "Lettura GATT non riuscita: \(error.localizedDescription)"
            }
            return
        }

        let deviceInfoUUIDs: [CBUUID] = [
            Self.modelNumberStringUUID,
            Self.firmwareRevisionStringUUID,
            Self.hardwareRevisionStringUUID,
            Self.manufacturerNameStringUUID
        ]
        if deviceInfoUUIDs.contains(characteristic.uuid) {
            guard let text = String(data: value, encoding: .utf8)?
                .trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines)),
                  !text.isEmpty else {
                if characteristic.uuid == Self.firmwareRevisionStringUUID ||
                   characteristic.uuid == Self.hardwareRevisionStringUUID {
                    requiresDeviceInformationBeforeHandshake = false
                    maybeStartWhoopClientHello()
                }
                return
            }
            switch characteristic.uuid {
            case Self.modelNumberStringUUID:
                deviceModelNumber = text
                if text.localizedCaseInsensitiveContains("MG") {
                    connectedPeripheralUsesWhoop5RR = true
                    UserDefaults.standard.set(true, forKey: Self.preferredPeripheralIsWhoop5Key)
                }
            case Self.firmwareRevisionStringUUID:
                firmwareRevision = text
            case Self.hardwareRevisionStringUUID:
                hardwareRevision = text
                if text.localizedCaseInsensitiveContains("WG50") {
                    connectedPeripheralUsesWhoop5RR = true
                    UserDefaults.standard.set(true, forKey: Self.preferredPeripheralIsWhoop5Key)
                }
            case Self.manufacturerNameStringUUID:
                manufacturerName = text
            default:
                break
            }
            if firmwareRevision != nil && hardwareRevision != nil {
                requiresDeviceInformationBeforeHandshake = false
            }
            maybeStartWhoopClientHello()
            return
        }

        if characteristic.uuid == Self.heartRateMeasurementUUID {
            do {
                let resolvedRRUnit = standardHeartRateRRUnit
                // The fallback is used only to parse the enclosing packet. For an
                // unidentified WHOOP 5 profile, RR values are withheld from analytics.
                let measurement = try StandardHeartRateParser.parse(
                    Array(value),
                    rrIntervalUnit: resolvedRRUnit ?? .bluetoothSIG1024HzTicks
                )
                guard measurement.sensorContactDetected != false else {
                    heartRateBPM = nil
                    latestRRIntervals = []
                    status = "Sensore non a contatto: lettura ignorata."
                    return
                }
                let acceptedRRIntervals = resolvedRRUnit == nil
                    ? []
                    : measurement.rrIntervalsMilliseconds
                heartRateBPM = measurement.heartRateBPM
                latestRRIntervals = acceptedRRIntervals
                latestHeartRateEvent = HeartRateNotificationEvent(
                    timestamp: .now,
                    deviceIdentifier: peripheral.identifier.uuidString,
                    heartRateBPM: measurement.heartRateBPM,
                    rrIntervalsMilliseconds: acceptedRRIntervals,
                    rawPayload: value
                )
                if let resolvedRRUnit {
                    let unitDescription = resolvedRRUnit == .bluetoothSIG1024HzTicks
                        ? "tick SIG 1/1024 s convertiti in ms"
                        : "millisecondi"
                    status = connectedPeripheralUsesWhoop5RR
                        ? "WHOOP 5: HR/RR live ricevuti · unità RR \(unitDescription)."
                        : "Collegato: HR/RR live ricevuti tramite Bluetooth standard · unità \(unitDescription)."
                } else {
                    status = "WHOOP 5: HR live ricevuta; RR raw conservati ma esclusi finché il firmware non ha un profilo validato."
                }
            } catch {
                status = "Misurazione HR ricevuta ma non decodificabile."
            }
        } else if characteristic.uuid == Self.batteryLevelUUID {
            guard let first = value.first, first <= 100 else {
                status = "Valore batteria non valido."
                return
            }
            batteryPercentage = Int(first)
        } else if Whoop5GATTProfile.isNotificationCharacteristic(characteristic.uuid.uuidString) {
            receiveWhoopNotification(value, characteristicUUID: characteristic.uuid.uuidString, peripheral: peripheral)
        }
    }

    private func notificationChannelLabel(_ characteristicUUID: String) -> String {
        characteristicUUID.split(separator: "-").first.map { String($0).uppercased() }
            ?? characteristicUUID.uppercased()
    }

    private func receiveWhoopNotification(_ value: Data, characteristicUUID: String, peripheral: CBPeripheral) {
        guard !value.isEmpty else { return }
        whoopNotificationsReceived += 1
        let channelID = characteristicUUID.lowercased()
        whoopNotificationsByChannel[channelID, default: 0] += 1
        whoopLastNotificationByChannel[channelID] = .now
        latestWhoopRawNotification = WhoopRawNotificationEvent(
            timestamp: .now,
            deviceIdentifier: peripheral.identifier.uuidString,
            serviceUUID: Whoop5GATTProfile.serviceUUID,
            characteristicUUID: characteristicUUID,
            payload: value
        )

        let results = notificationPipeline.append(Array(value), characteristicUUID: characteristicUUID)
        var receivedLiveHeartRate = false
        var receivedHistoricalRecord = false
        for result in results {
            switch result {
            case .success(let frame):
                whoopFramesDecoded += 1
                handleWhoopCommandResponse(frame)
                if frame.packetType == 40 {
                    do {
                        let measurement = try Whoop5RealtimeHeartRateParser.parse(frame)
                        guard (25...240).contains(measurement.heartRateBPM) else {
                            latestWhoopFrameSummary = "Packet 40 ricevuto ma HR fuori dall'intervallo plausibile."
                            continue
                        }

                        heartRateBPM = measurement.heartRateBPM
                        latestRRIntervals = measurement.rrIntervalsMilliseconds
                        latestHeartRateEvent = HeartRateNotificationEvent(
                            timestamp: measurement.timestamp,
                            receivedAt: .now,
                            deviceIdentifier: peripheral.identifier.uuidString,
                            heartRateBPM: measurement.heartRateBPM,
                            rrIntervalsMilliseconds: measurement.rrIntervalsMilliseconds,
                            rawPayload: Data(frame.rawBytes),
                            serviceUUID: Whoop5GATTProfile.serviceUUID,
                            characteristicUUID: characteristicUUID
                        )
                        receivedLiveHeartRate = true
                        latestWhoopFrameSummary = "WHOOP type 40 · HR \(measurement.heartRateBPM) bpm · \(measurement.rrIntervalsMilliseconds.count) RR · timestamp \(measurement.rawTimestampSeconds)"
                        status = "WHOOP 5: HR/RR proprietari decodificati dal packet 40."
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Frame type 40 valido come envelope, ma record HR/RR non decodificabile: \(error)"
                    }
                } else if frame.packetType == 47 {
                    receivedHistoricalRecord = true
                    if isWhoopHistorySyncActive { armHistoryWatchdog() }
                    do {
                        // This profile has physical R18 and R26 captures. R26 remains raw-only.
                        // All other layouts and all other firmware profiles remain opaque.
                        let isValidatedR18R26Profile =
                            firmwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines) == "50.44.1.0" &&
                            hardwareRevision?.trimmingCharacters(in: .whitespacesAndNewlines) == "WG50_r45"
                        let decodingPolicy: Whoop5HistoricalDecodingPolicy =
                            isValidatedR18R26Profile ? .firmware504410R18R26 : .opaqueOnly
                        let record = try Whoop5HistoricalRecordParser.parse(frame, policy: decodingPolicy)
                        let recordID = record.header.map { "#\($0.recordIndex)" } ?? "indice non disponibile"
                        historicalRecordEvents.send(
                            WhoopHistoricalRecordNotificationEvent(
                                deviceIdentifier: peripheral.identifier.uuidString,
                                serviceUUID: Whoop5GATTProfile.serviceUUID,
                                characteristicUUID: characteristicUUID,
                                receivedAt: .now,
                                record: record
                            )
                        )
                        switch record.payload {
                        case .r18(let summary):
                            latestWhoopFrameSummary = "Storico R18 · \(recordID) · campo HR \(summary.heartRateBPM) · \(summary.rrRawWords.count) RR raw"
                        case .r20(let blocks):
                            let sampleCount = blocks.reduce(0) { $0 + $1.samplesA.count + $1.samplesB.count }
                            latestWhoopFrameSummary = "Storico R20 · \(recordID) · 5 blocchi · \(sampleCount) codici ottici raw"
                        case .r21(let inertial):
                            latestWhoopFrameSummary = "Storico R21 · \(recordID) · accel \(inertial.accelerometerSamples.count) · gyro \(inertial.gyroscopeSamples.count)"
                        case .r26(let optical):
                            latestWhoopFrameSummary = "Storico R26 · \(recordID) · \(optical.reconstructedRawSamples.count) codici ottici raw"
                        case .ecg, .r22:
                            // These reference-only layouts are never decoded on the live path.
                            latestWhoopFrameSummary = "Storico type 47 · layout raw \(record.layout) · schema in attesa di fixture firmware · frame conservato"
                        case .opaque:
                            latestWhoopFrameSummary = "Storico type 47 · layout raw \(record.layout) · schema in attesa di fixture firmware · frame conservato"
                        }
                        if isValidatedR18R26Profile && record.header != nil && record.layout == 18 {
                            status = "WHOOP R18 50.44.1.0 decodificato in modalità diagnostica; RR storici esclusi da PRV e Readiness."
                        } else if isValidatedR18R26Profile && record.header != nil && record.layout == 26 {
                            status = "WHOOP R26 50.44.1.0 decodificato strutturalmente; codici ottici raw, senza SpO2 o uso clinico."
                        } else {
                            status = "Frame storico WHOOP verificato CRC e conservato raw; layout non validato per questo firmware."
                        }
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Record storico type 47 non decodificabile: \(error)"
                        status = "Record storico conservato come notifica raw; schema non valido."
                    }
                } else if frame.packetType == 49 {
                    do {
                        // WHOOP 5 history boundaries are type-49 START/END/COMPLETE.
                        // The END token is extracted from the exact raw frame and bounded before CRC32.
                        let metadata = try Whoop5HistoricalMetadataParser.parse(frame, policy: .referenceBaseline)
                        historicalMetadataEvents.send(
                            WhoopHistoricalMetadataNotificationEvent(
                                deviceIdentifier: peripheral.identifier.uuidString,
                                serviceUUID: Whoop5GATTProfile.serviceUUID,
                                characteristicUUID: characteristicUUID,
                                receivedAt: .now,
                                metadata: metadata
                            )
                        )
                        switch metadata.kind {
                        case .historyStart:
                            isWhoopHistorySyncActive = true
                            armHistoryWatchdog()
                            whoopHistorySyncStatus = "HISTORY_START ricevuto · accumulo chunk attivo."
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_START · seq \(metadata.sequence)"
                        case .historyEnd:
                            armHistoryWatchdog()
                            whoopHistorySyncStatus = metadata.endAcknowledgementToken == nil
                                ? "HISTORY_END senza token completo: ACK disabilitato."
                                : "HISTORY_END ricevuto · commit SQLite in corso prima dell'ACK."
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_END · token \(metadata.endAcknowledgementToken?.count ?? 0)/8 B"
                        case .historyComplete:
                            isWhoopHistorySyncActive = false
                            historyWatchdogTask?.cancel()
                            historyWatchdogTask = nil
                            whoopHistorySyncStatus = "HISTORY_COMPLETE · trasferimento storico concluso."
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_COMPLETE · seq \(metadata.sequence)"
                        case .unknown(let raw):
                            latestWhoopFrameSummary = "Metadata WHOOP sconosciuto · cmd \(raw) · payload raw \(metadata.rawPayload.count) B"
                        }
                        status = "Metadata type 49 verificato CRC · gestione chunk e ACK differito attivi."
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Metadata type 49 non decodificabile: \(error)"
                    }
                } else {
                    latestWhoopFrameSummary = "Canale \(notificationChannelLabel(characteristicUUID)) · type \(frame.packetType) · seq \(frame.sequence) · cmd 0x\(String(frame.command, radix: 16, uppercase: true)) · \(frame.payload.count) B"
                }
            case .failure(let frameError):
                whoopFrameErrors += 1
                latestWhoopFrameSummary = "Frame non valido su \(notificationChannelLabel(characteristicUUID)): \(frameError)"
            }
        }

        if !results.isEmpty && !receivedLiveHeartRate && !receivedHistoricalRecord {
            status = "Notifiche WHOOP ricevute: \(whoopNotificationsReceived) · frame validi: \(whoopFramesDecoded) · errori: \(whoopFrameErrors)."
        }
    }
}
