import Foundation
import CoreBluetooth
import Combine
import VITALCore

struct NearbyDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
}

@MainActor
final class WhoopBLEScanner: NSObject, ObservableObject {
    // WHOOP 5.0/MG custom GATT service documented by community protocol research.
    static let whoopServiceUUID = "fd4b0001-cce1-4033-93ce-002d5875f58a"
    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private static let batteryServiceUUID = CBUUID(string: "180F")
    private static let batteryLevelUUID = CBUUID(string: "2A19")

    @Published private(set) var status = "Inizializzazione Bluetooth…"
    @Published private(set) var devices: [NearbyDevice] = []
    @Published private(set) var isScanning = false
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var heartRateBPM: Int?
    @Published private(set) var latestRRIntervals: [Double] = []
    @Published private(set) var latestHeartRateEvent: HeartRateNotificationEvent?
    @Published private(set) var batteryPercentage: Int?
    @Published private(set) var whoopCharacteristics: [String] = []

    private var central: CBCentralManager!
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var pendingConnectionID: UUID?
    private var timedOutConnectionID: UUID?
    private var scanTimeoutTask: Task<Void, Never>?
    private var connectionTimeoutTask: Task<Void, Never>?

    private static let scanTimeoutNanoseconds: UInt64 = 20_000_000_000
    private static let connectionTimeoutNanoseconds: UInt64 = 15_000_000_000

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func startScan() {
        guard central.state == .poweredOn else {
            status = "Attiva il Bluetooth e autorizza VITAL nelle impostazioni."
            return
        }
        if connectedPeripheral != nil {
            status = "Disconnetti prima il dispositivo già collegato."
            return
        }
        devices.removeAll()
        discoveredPeripherals.removeAll()
        central.scanForPeripherals(
            withServices: [CBUUID(string: Self.whoopServiceUUID)],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        isScanning = true
        status = "Ricerca WHOOP 5.0 in corso…"
        scheduleScanTimeout()
    }

    func stopScan() {
        scanTimeoutTask?.cancel()
        scanTimeoutTask = nil
        central.stopScan()
        isScanning = false
        if connectedPeripheral == nil {
            status = devices.isEmpty ? "Nessun dispositivo rilevato." : "Ricerca terminata. Seleziona il tuo WHOOP."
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
            self.status = self.devices.isEmpty
                ? "Ricerca terminata: nessun dispositivo WHOOP rilevato."
                : "Ricerca terminata. Seleziona il tuo WHOOP."
        }
    }

    func connect(to id: UUID) {
        guard central.state == .poweredOn,
              let peripheral = discoveredPeripherals[id] else {
            status = "Dispositivo non più disponibile. Ripeti la ricerca."
            return
        }
        stopScan()
        connectionTimeoutTask?.cancel()
        pendingConnectionID = peripheral.identifier
        timedOutConnectionID = nil
        status = "Connessione a \(peripheral.name ?? "WHOOP")…"
        central.connect(peripheral, options: nil)
        scheduleConnectionTimeout(for: peripheral)
    }

    private func scheduleConnectionTimeout(for peripheral: CBPeripheral) {
        connectionTimeoutTask?.cancel()
        let identifier = peripheral.identifier
        connectionTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.connectionTimeoutNanoseconds)
            } catch {
                return
            }
            guard let self,
                  self.connectedPeripheral == nil,
                  self.pendingConnectionID == identifier else { return }

            self.pendingConnectionID = nil
            self.timedOutConnectionID = identifier
            self.connectionTimeoutTask = nil
            self.status = "Connessione scaduta. Avvicina il WHOOP e riprova."
            self.central.cancelPeripheralConnection(peripheral)
        }
    }

    func disconnect() {
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = nil
        guard let connectedPeripheral else { return }
        status = "Disconnessione…"
        central.cancelPeripheralConnection(connectedPeripheral)
    }
}

extension WhoopBLEScanner: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            scanTimeoutTask?.cancel()
            scanTimeoutTask = nil
            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            isScanning = false
        }
        switch central.state {
        case .poweredOn:
            status = "Bluetooth pronto. Premi Scansiona per cercare il bracciale."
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
        let item = NearbyDevice(id: peripheral.identifier,
                                name: peripheral.name ?? "WHOOP non nominato",
                                rssi: RSSI.intValue)
        if let index = devices.firstIndex(where: { $0.id == item.id }) {
            devices[index] = item
        } else {
            devices.append(item)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = nil
        timedOutConnectionID = nil
        connectedPeripheral = peripheral
        peripheral.delegate = self
        connectedDeviceName = peripheral.name ?? "WHOOP"
        status = "Collegato. Ispezione dei servizi WHOOP, HR e batteria…"
        peripheral.discoverServices([
            CBUUID(string: Self.whoopServiceUUID),
            Self.heartRateServiceUUID,
            Self.batteryServiceUUID
        ])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = nil
        connectedPeripheral = nil
        connectedDeviceName = nil
        if timedOutConnectionID == peripheral.identifier {
            timedOutConnectionID = nil
            status = "Connessione scaduta. Avvicina il WHOOP e riprova."
        } else {
            status = "Connessione non riuscita: \(error?.localizedDescription ?? "errore Bluetooth")"
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil
        pendingConnectionID = nil
        connectedPeripheral = nil
        connectedDeviceName = nil
        heartRateBPM = nil
        latestRRIntervals = []
        latestHeartRateEvent = nil
        batteryPercentage = nil
        whoopCharacteristics = []
        if timedOutConnectionID == peripheral.identifier {
            timedOutConnectionID = nil
            status = "Connessione scaduta. Avvicina il WHOOP e riprova."
        } else {
            status = error == nil ? "Dispositivo disconnesso." : "Disconnessione: \(error!.localizedDescription)"
        }
    }
}

extension WhoopBLEScanner: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else {
            status = "Errore durante la lettura dei servizi Bluetooth."
            return
        }
        for service in services {
            if service.uuid == CBUUID(string: Self.whoopServiceUUID) {
                // Read-only GATT inspection for this milestone. No proprietary commands are sent.
                peripheral.discoverCharacteristics(nil, for: service)
            } else if service.uuid == Self.heartRateServiceUUID {
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            } else if service.uuid == Self.batteryServiceUUID {
                peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else {
            status = "Errore durante la lettura delle caratteristiche."
            return
        }
        if service.uuid == CBUUID(string: Self.whoopServiceUUID) {
            whoopCharacteristics = characteristics.map { $0.uuid.uuidString }.sorted()
            status = "Servizio WHOOP 5 rilevato: \(whoopCharacteristics.count) caratteristiche. Nessun comando proprietario inviato."
        }

        for characteristic in characteristics {
            if characteristic.uuid == Self.heartRateMeasurementUUID {
                peripheral.setNotifyValue(true, for: characteristic)
            } else if characteristic.uuid == Self.batteryLevelUUID {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        if characteristic.uuid == Self.heartRateMeasurementUUID {
            do {
                let measurement = try StandardHeartRateParser.parse(Array(value))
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
                status = "Collegato: HR/RR live ricevuti tramite servizio Bluetooth standard."
            } catch {
                status = "Misurazione HR ricevuta ma non decodificabile."
            }
        } else if characteristic.uuid == Self.batteryLevelUUID, let first = value.first {
            batteryPercentage = Int(first)
        }
    }
}
