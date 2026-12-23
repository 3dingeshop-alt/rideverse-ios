import Foundation
import CoreBluetooth

/// Neues Handy: sucht das alte, weist den Code nach und holt die Daten in Stücken. Läuft auf der Hauptwarteschlange.
final class TransferReceiver: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let code: String
    private let uid: String
    private let onStatus: (TransferStatus) -> Void
    private let onPayload: (String) -> Void
    private var central: CBCentralManager?
    private var remote: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var keys: TransferCrypto.Keys?
    private var info: TransferBle.Info?
    private var received = Data()
    private var payload: String?
    private var closed = false
    private var timeout: DispatchWorkItem?

    init(code: String, uid: String, onStatus: @escaping (TransferStatus) -> Void, onPayload: @escaping (String) -> Void) {
        self.code = code
        self.uid = uid
        self.onStatus = onStatus
        self.onPayload = onPayload
        super.init()
    }

    private var lost: String { featureText("Verbindung verloren. Versuche es noch einmal.", "Connection lost. Please try again.") }

    func start() {
        onStatus(TransferStatus(text: featureText("Suche das alte Handy …", "Looking for the old phone …")))
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        closed = true
        timeout?.cancel()
        if central?.state == .poweredOn {
            central?.stopScan()
            if let remote { central?.cancelPeripheralConnection(remote) }
        }
        central?.delegate = nil
        remote?.delegate = nil
        central = nil
        remote = nil
        characteristics = [:]
    }

    private func fail(_ text: String) {
        guard !closed else { return }
        stop()
        onStatus(TransferStatus(text: text, failed: true))
    }

    /// Daten sind vollständig und entschlüsselt: übernehmen, auch wenn die Abschlussmeldung nicht mehr ankommt.
    private func finish() {
        guard !closed, let payload else { return }
        stop()
        onPayload(payload)
    }

    private func wait(_ seconds: TimeInterval, _ text: String) {
        timeout?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.payload != nil { self.finish() } else { self.fail(text) }
        }
        timeout = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            central.scanForPeripherals(withServices: [TransferBle.service])
            wait(40, featureText("Kein altes Handy gefunden. Starte dort das Senden und halte beide nah zusammen.", "No old phone found. Start sending there and keep both close together."))
        case .poweredOff:
            onStatus(TransferStatus(text: featureText("Schalte Bluetooth ein.", "Turn on Bluetooth.")))
        case .unauthorized:
            fail(featureText("Erlaube Bluetooth für RideVerse in den iPhone-Einstellungen oder nutze den Internet-Code.", "Allow Bluetooth for RideVerse in the iPhone settings or use the internet code."))
        case .unsupported:
            fail(featureText("Bluetooth ist nicht verfügbar.", "Bluetooth is not available."))
        default: break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard remote == nil else { return }
        remote = peripheral
        peripheral.delegate = self
        central.stopScan()
        onStatus(TransferStatus(text: featureText("Verbinde …", "Connecting …")))
        wait(20, lost)
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        wait(20, lost)
        peripheral.discoverServices([TransferBle.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { fail(lost) }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if payload != nil { finish() } else { fail(lost) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == TransferBle.service }) else { fail(lost); return }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] { characteristics[characteristic.uuid] = characteristic }
        guard [TransferBle.info, TransferBle.auth, TransferBle.request, TransferBle.data].allSatisfy({ characteristics[$0] != nil }) else { fail(lost); return }
        read(TransferBle.info)
    }

    private func read(_ id: CBUUID) {
        guard let characteristic = characteristics[id] else { fail(lost); return }
        remote?.readValue(for: characteristic)
    }

    private func write(_ id: CBUUID, _ value: Data) {
        guard let characteristic = characteristics[id] else { fail(lost); return }
        remote?.writeValue(value, for: characteristic, type: .withResponse)
    }

    private func requestChunk() {
        // MTU - 2: so passt jedes Stück in eine Antwort und es folgt kein zweiter Lesezugriff.
        let room = (remote?.maximumWriteValueLength(for: .withoutResponse) ?? 20) + 1
        write(TransferBle.request, TransferBle.requestValue(offset: UInt32(received.count), length: min(TransferBle.maxChunk, max(20, room))))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !closed else { return }
        guard error == nil, let value = characteristic.value else { fail(lost); return }
        wait(20, lost)
        if characteristic.uuid == TransferBle.info {
            guard let parsed = TransferBle.parseInfo(value), let derived = TransferCrypto.derive(code: code, uid: uid, salt: parsed.salt) else {
                fail(featureText("Aktualisiere RideVerse auf beiden Handys.", "Update RideVerse on both phones.")); return
            }
            info = parsed
            keys = derived
            write(TransferBle.auth, TransferCrypto.proof(derived, challenge: parsed.challenge))
        } else if characteristic.uuid == TransferBle.data {
            guard let total = info?.length, let keys, !value.isEmpty, received.count + value.count <= total else { fail(lost); return }
            received.append(value)
            onStatus(TransferStatus(text: featureText("Wird empfangen …", "Receiving …"), progress: Double(received.count) / Double(total)))
            if received.count < total { requestChunk(); return }
            guard let text = try? TransferCrypto.open(keys, data: received) else {
                fail(featureText("Die Daten konnten nicht gelesen werden. Gleiches Konto und richtiger Code?", "The data could not be read. Same account and correct code?")); return
            }
            payload = text
            write(TransferBle.request, TransferBle.requestValue(offset: TransferBle.done, length: 0))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !closed else { return }
        if payload != nil { finish(); return }
        wait(20, lost)
        if error != nil {
            fail(characteristic.uuid == TransferBle.auth ? featureText("Falscher Code oder anderes Konto.", "Wrong code or different account.") : lost)
        } else if characteristic.uuid == TransferBle.auth {
            requestChunk()
        } else {
            read(TransferBle.data)
        }
    }
}
