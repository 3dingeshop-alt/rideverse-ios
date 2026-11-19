import CoreBluetooth

/// BETA – Diagnose-Verbindung für die eigene Roller-Verbindung (Xiaomi/Ninebot). Spiegelt
/// ScooterBleScanner.kt + ScooterGattInspector.kt (Android).
///
/// WICHTIG (ehrlich, siehe CLAUDE.md): Es gibt für Xiaomi M365/Pro/Essential und Ninebot ES/Max
/// KEIN offiziell veröffentlichtes Bluetooth-Protokoll. Community-Reverse-Engineering-Projekte
/// widersprechen sich sogar bei den Dienst-UUIDs, und mehrere Autoren schreiben selbst, ihr Code
/// sei nie an einem echten Gerät geprüft worden. Diese Klasse sucht deshalb OHNE Dienst-Filter
/// nach allen sichtbaren Bluetooth-LE-Geräten und zeigt nach dem Verbinden deren tatsächliche
/// Dienste/Werte – rein beobachtend, es wird NIE etwas geschrieben.
struct ScooterCharacteristicInfo: Identifiable {
    var id: String { characteristicUUID }
    let serviceUUID: String
    let characteristicUUID: String
    let canRead: Bool
    let canWrite: Bool
    let canNotify: Bool
}

enum ScooterConnectStage { case idle, scanning, connecting, connected, error }

@MainActor final class ScooterGattInspector: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var stage: ScooterConnectStage = .idle
    @Published var devices: [(name: String?, id: UUID, rssi: Int)] = []
    @Published var characteristics: [ScooterCharacteristicInfo] = []
    @Published var lastValues: [String: String] = [:]
    @Published var errorMessage: String?

    private var central: CBCentralManager?
    private var connectedPeripheral: CBPeripheral?

    func startScan() {
        stage = .scanning
        devices = []
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        if central?.state == .poweredOn { central?.scanForPeripherals(withServices: nil, options: nil) }
    }

    func stopScan() {
        central?.stopScan()
        if stage == .scanning { stage = .idle }
    }

    func connect(to peripheralId: UUID) {
        guard let central, let peripheral = central.retrievePeripherals(withIdentifiers: [peripheralId]).first else { return }
        central.stopScan()
        stage = .connecting
        characteristics = []
        lastValues = [:]
        errorMessage = nil
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        if let peripheral = connectedPeripheral { central?.cancelPeripheralConnection(peripheral) }
        connectedPeripheral = nil
        stage = .idle
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            if central.state != .poweredOn, self.stage == .scanning { self.stage = .error; self.errorMessage = featureText("Bluetooth ist nicht eingeschaltet.", "Bluetooth is turned off.") }
            else if central.state == .poweredOn, self.stage == .scanning { central.scanForPeripherals(withServices: nil, options: nil) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name
        let id = peripheral.identifier
        let rssi = RSSI.intValue
        Task { @MainActor in
            if let index = self.devices.firstIndex(where: { $0.id == id }) { self.devices[index] = (name, id, rssi) }
            else { self.devices.append((name, id, rssi)) }
            self.devices.sort { $0.rssi > $1.rssi }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in self.stage = .error; self.errorMessage = error?.localizedDescription ?? featureText("Verbindung fehlgeschlagen.", "Connection failed.") }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in if self.stage != .error { self.stage = .idle } }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { Task { @MainActor in self.stage = .error; self.errorMessage = error.localizedDescription }; return }
        peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let chars = service.characteristics else { return }
        let info = chars.map { characteristic in
            ScooterCharacteristicInfo(
                serviceUUID: service.uuid.uuidString,
                characteristicUUID: characteristic.uuid.uuidString,
                canRead: characteristic.properties.contains(.read),
                canWrite: characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse),
                canNotify: characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate)
            )
        }
        Task { @MainActor in
            self.characteristics.append(contentsOf: info)
            self.stage = .connected
        }
        // Read values and configure notifications; never send vehicle control commands.
        chars.filter { VehicleValueDecoder.decode(service.uuid.uuidString,$0.uuid.uuidString,nil) != nil && $0.properties.contains(.read) }.forEach { peripheral.readValue(for: $0) }
        chars.filter { VehicleValueDecoder.decode(service.uuid.uuidString,$0.uuid.uuidString,nil) != nil && ($0.properties.contains(.notify) || $0.properties.contains(.indicate)) }
            .forEach { peripheral.setNotifyValue(true, for: $0) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
        let uuid = characteristic.uuid.uuidString
        Task { @MainActor in self.lastValues[uuid] = hex }
    }
}
