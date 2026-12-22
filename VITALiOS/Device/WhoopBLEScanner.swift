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
    private static let serviceUUID = CBUUID(string: Whoop5GATTProfile.serviceUUID)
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
    @Published private(set) var whoopFramesDecoded = 0
    @Published private(set) var whoopFrameErrors = 0
    @Published private(set) var latestWhoopFrameSummary: String?
    let historicalRecordEvents = PassthroughSubject<WhoopHistoricalRecordNotificationEvent, Never>()
    let historicalMetadataEvents = PassthroughSubject<WhoopHistoricalMetadataNotificationEvent, Never>()

    private var central: CBCentralManager!
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var pendingConnectionID: UUID?
    private var timedOutConnectionID: UUID?
    private var userRequestedDisconnect = false
    private var connectedPeripheralUsesWhoop5RR = false
    private var reconnectAttempt = 0
    private var scanTimeoutTask: Task<Void, Never>?
    private var connectionTimeoutTask: Task<Void, Never>?
    private var serviceDiscoveryTimeoutTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var notificationPipeline = Whoop5NotificationPipeline()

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
            status = "Errore durante la lettura delle caratteristiche: \(error?.localizedDescription ?? "risposta non valida")."
            return
        }

        if service.uuid == Self.deviceInformationServiceUUID {
            for characteristic in characteristics where characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
        }

        if service.uuid == Self.serviceUUID {
            whoopCharacteristics = characteristics.map { $0.uuid.uuidString.lowercased() }.sorted()
            var supportedChannels: [String] = []
            for characteristic in characteristics {
                let uuid = characteristic.uuid.uuidString.lowercased()
                guard Whoop5GATTProfile.isNotificationCharacteristic(uuid) else { continue }
                if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                    supportedChannels.append(uuid)
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
            status = supportedChannels.isEmpty
                ? "Servizio WHOOP trovato, ma nessun canale di notifica documentato è abilitato."
                : "Servizio WHOOP trovato. Richiesta sottoscrizione passiva a \(supportedChannels.count) canali."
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
            status = "Canali WHOOP passivi attivi: \(activeNotificationChannels.count) sottoscrizioni."
        } else {
            activeNotificationChannels.removeAll { $0 == uuid }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        guard error == nil, let value = characteristic.value else {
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
                  !text.isEmpty else { return }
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
            return
        }

        if characteristic.uuid == Self.heartRateMeasurementUUID {
            do {
                let rrUnit: StandardHeartRateRRUnit = connectedPeripheralUsesWhoop5RR
                    ? .whoop5Milliseconds
                    : .bluetoothSIG1024HzTicks
                let measurement = try StandardHeartRateParser.parse(Array(value), rrIntervalUnit: rrUnit)
                guard measurement.sensorContactDetected != false else {
                    heartRateBPM = nil
                    latestRRIntervals = []
                    status = "Sensore non a contatto: lettura ignorata."
                    return
                }
                heartRateBPM = measurement.heartRateBPM
                latestRRIntervals = measurement.rrIntervalsMilliseconds
                latestHeartRateEvent = HeartRateNotificationEvent(
                    timestamp: .now,
                    deviceIdentifier: peripheral.identifier.uuidString,
                    heartRateBPM: measurement.heartRateBPM,
                    rrIntervalsMilliseconds: measurement.rrIntervalsMilliseconds,
                    rawPayload: value
                )
                status = connectedPeripheralUsesWhoop5RR
                    ? "WHOOP 5: HR/RR live ricevuti. Gli RR grezzi sono interpretati in millisecondi."
                    : "Collegato: HR/RR live ricevuti tramite servizio Bluetooth standard (unità SIG)."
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

    private func receiveWhoopNotification(_ value: Data, characteristicUUID: String, peripheral: CBPeripheral) {
        guard !value.isEmpty else { return }
        whoopNotificationsReceived += 1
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
                        status = "WHOOP 5: HR/RR proprietari decodificati dal packet 40. Nessun comando inviato."
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Frame type 40 valido come envelope, ma record HR/RR non decodificabile: \(error)"
                    }
                } else if frame.packetType == 47 {
                    receivedHistoricalRecord = true
                    do {
                        // Firmware 50.41.1.0 is not yet correlated with real type-47 captures.
                        // Preserve the complete frame and layout byte without applying the 50.42 reference schema.
                        let record = try Whoop5HistoricalRecordParser.parse(frame, policy: .opaqueOnly)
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
                            latestWhoopFrameSummary = "Storico R18 · \(recordID) · HR \(summary.heartRateBPM) bpm · \(summary.rrRawWords.count) RR raw"
                        case .r20(let blocks):
                            let sampleCount = blocks.reduce(0) { $0 + $1.samplesA.count + $1.samplesB.count }
                            latestWhoopFrameSummary = "Storico R20 · \(recordID) · 5 blocchi · \(sampleCount) codici ottici raw"
                        case .r21(let inertial):
                            latestWhoopFrameSummary = "Storico R21 · \(recordID) · accel \(inertial.accelerometerSamples.count) · gyro \(inertial.gyroscopeSamples.count)"
                        case .r26(let optical):
                            latestWhoopFrameSummary = "Storico R26 · \(recordID) · \(optical.reconstructedRawSamples.count) codici ottici raw"
                        case .opaque:
                            latestWhoopFrameSummary = "Storico type 47 · layout raw \(record.layout) · schema in attesa di fixture firmware · frame conservato"
                        }
                        status = "Frame storico WHOOP verificato CRC e conservato raw. Decodifica del layout disattivata finché il firmware non è validato."
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Record storico type 47 non decodificabile: \(error)"
                        status = "Record storico conservato come notifica raw; schema non valido."
                    }
                } else if frame.packetType == 49 {
                    do {
                        // Type-49 command meanings come from a different reference baseline.
                        // Until target captures exist, treat every command as opaque metadata.
                        let metadata = try Whoop5HistoricalMetadataParser.parse(frame, policy: .opaqueOnly)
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
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_START · seq \(metadata.sequence)"
                        case .historyEnd:
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_END · payload raw \(metadata.rawPayload.count) B · nessun ACK inviato"
                        case .historyComplete:
                            latestWhoopFrameSummary = "Storico WHOOP · HISTORY_COMPLETE · seq \(metadata.sequence)"
                        case .unknown(let raw):
                            latestWhoopFrameSummary = "Metadata WHOOP sconosciuto · cmd \(raw) · payload raw \(metadata.rawPayload.count) B"
                        }
                        status = "Metadata type 49 verificato CRC e archiviato raw. Semantica non attivata sul firmware target."
                    } catch {
                        whoopFrameErrors += 1
                        latestWhoopFrameSummary = "Metadata type 49 non decodificabile: \(error)"
                    }
                } else {
                    latestWhoopFrameSummary = "Canale \(characteristicUUID.suffix(4)) · type \(frame.packetType) · seq \(frame.sequence) · cmd 0x\(String(frame.command, radix: 16, uppercase: true)) · \(frame.payload.count) B"
                }
            case .failure(let frameError):
                whoopFrameErrors += 1
                latestWhoopFrameSummary = "Frame non valido su \(characteristicUUID.suffix(4)): \(frameError)"
            }
        }

        if !results.isEmpty && !receivedLiveHeartRate && !receivedHistoricalRecord {
            status = "Notifiche WHOOP ricevute: \(whoopNotificationsReceived) · frame validi: \(whoopFramesDecoded) · errori: \(whoopFrameErrors). Nessun comando inviato."
        }
    }
}
