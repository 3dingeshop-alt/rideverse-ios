import Foundation
import CoreBluetooth

/// Altes Handy: bietet die verschlüsselten Daten per Bluetooth an, bis sie abgeholt sind, höchstens 10 Minuten.
/// Läuft vollständig auf der Hauptwarteschlange.
final class TransferSender: NSObject, CBPeripheralManagerDelegate {
    private struct Peer {
        let challenge: Data
        var authorized = false
        var offset = 0
        var length = 20
    }

    private let salt: Data
    private let keys: TransferCrypto.Keys
    private let sealed: Data
    private let onStatus: (TransferStatus) -> Void
    private var manager: CBPeripheralManager?
    private var peers: [UUID: Peer] = [:]
    private var failures = 0
    private var closed = false
    private var expiry: DispatchWorkItem?
    private var stall: DispatchWorkItem?

    init(salt: Data, keys: TransferCrypto.Keys, sealed: Data, onStatus: @escaping (TransferStatus) -> Void) {
        self.salt = salt
        self.keys = keys
        self.sealed = sealed
        self.onStatus = onStatus
        super.init()
    }

    private var waiting: String { featureText("Warte auf das neue Handy … Lass diese Seite offen.", "Waiting for the new phone … Keep this page open.") }

    func start() {
        manager = CBPeripheralManager(delegate: self, queue: .main)
        let item = DispatchWorkItem { [weak self] in self?.fail(featureText("Die Zeit ist abgelaufen. Starte neu.", "Time is up. Start again.")) }
        expiry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + TransferBle.lifetime, execute: item)
        onStatus(TransferStatus(text: waiting))
    }

    func stop() {
        closed = true
        expiry?.cancel()
        stall?.cancel()
        if manager?.state == .poweredOn {
            manager?.stopAdvertising()
            manager?.removeAllServices()
        }
        manager?.delegate = nil
        manager = nil
        peers = [:]
    }

    private func fail(_ text: String) {
        guard !closed else { return }
        stop()
        onStatus(TransferStatus(text: text, failed: true))
    }

    private func done() {
        guard !closed else { return }
        expiry?.cancel()
        stall?.cancel()
        onStatus(TransferStatus(text: featureText("Übertragen. Du kannst das neue Handy benutzen.", "Transferred. You can use the new phone."), progress: 1, finished: true))
        // Kurz warten, damit die letzte Antwort noch ankommt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.stop() }
    }

    /// Nach einem Abbruch meldet iOS nichts: Bleiben Anfragen aus, wird wieder „Warte“ angezeigt.
    private func restartStall() {
        stall?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.closed else { return }
            self.onStatus(TransferStatus(text: self.waiting))
        }
        stall = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: item)
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn: publish(peripheral)
        case .poweredOff: onStatus(TransferStatus(text: featureText("Schalte Bluetooth ein.", "Turn on Bluetooth.")))
        case .unauthorized:
            fail(featureText("Erlaube Bluetooth für RideVerse in den iPhone-Einstellungen oder nutze den Internet-Code.", "Allow Bluetooth for RideVerse in the iPhone settings or use the internet code."))
        case .unsupported:
            fail(featureText("Dieses Handy kann nicht per Bluetooth senden. Nutze den Internet-Code.", "This phone cannot send via Bluetooth. Use the internet code."))
        default: break
        }
    }

    private func publish(_ peripheral: CBPeripheralManager) {
        peripheral.removeAllServices()
        let service = CBMutableService(type: TransferBle.service, primary: true)
        service.characteristics = [
            CBMutableCharacteristic(type: TransferBle.info, properties: .read, value: nil, permissions: .readable),
            CBMutableCharacteristic(type: TransferBle.data, properties: .read, value: nil, permissions: .readable),
            CBMutableCharacteristic(type: TransferBle.auth, properties: .write, value: nil, permissions: .writeable),
            CBMutableCharacteristic(type: TransferBle.request, properties: .write, value: nil, permissions: .writeable),
        ]
        peripheral.add(service)
        onStatus(TransferStatus(text: waiting))
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard !closed else { return }
        if error != nil {
            fail(featureText("Bluetooth konnte nicht starten.", "Bluetooth could not start."))
        } else {
            peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [TransferBle.service]])
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if error != nil { fail(featureText("Bluetooth konnte nicht starten.", "Bluetooth could not start.")) }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        let id = request.central.identifier
        var value: Data?
        if request.characteristic.uuid == TransferBle.info {
            let peer = peers[id] ?? Peer(challenge: TransferCrypto.random(TransferBle.challengeSize))
            peers[id] = peer
            value = TransferBle.infoValue(salt: salt, challenge: peer.challenge, length: sealed.count)
        } else if request.characteristic.uuid == TransferBle.data, let peer = peers[id], peer.authorized {
            value = sealed.subdata(in: peer.offset..<min(sealed.count, peer.offset + peer.length))
        }
        guard let value else { peripheral.respond(to: request, withResult: .readNotPermitted); return }
        guard request.offset <= value.count else { peripheral.respond(to: request, withResult: .invalidOffset); return }
        request.value = value.subdata(in: request.offset..<value.count)
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        var accepted = true
        var completed = false
        for request in requests { accepted = handle(request, completed: &completed) && accepted }
        peripheral.respond(to: first, withResult: accepted ? .success : .writeNotPermitted)
        if completed { done() }
        if failures >= TransferBle.maxAttempts {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.fail(featureText("Zu viele falsche Codes. Starte neu.", "Too many wrong codes. Start again."))
            }
        }
    }

    private func handle(_ request: CBATTRequest, completed: inout Bool) -> Bool {
        let id = request.central.identifier
        guard !closed, request.offset == 0, let value = request.value, var peer = peers[id] else { return false }
        if request.characteristic.uuid == TransferBle.auth, failures < TransferBle.maxAttempts {
            guard value == TransferCrypto.proof(keys, challenge: peer.challenge) else { failures += 1; return false }
            peer.authorized = true
            peers[id] = peer
            return true
        }
        guard request.characteristic.uuid == TransferBle.request, peer.authorized, let parsed = TransferBle.parseRequest(value) else { return false }
        if parsed.offset == TransferBle.done {
            completed = true
            return true
        }
        let offset = Int(parsed.offset)
        guard offset < sealed.count, parsed.length > 0, parsed.length <= TransferBle.maxChunk else { return false }
        peer.offset = offset
        peer.length = parsed.length
        peers[id] = peer
        onStatus(TransferStatus(text: featureText("Wird gesendet …", "Sending …"), progress: Double(offset) / Double(sealed.count)))
        restartStall()
        return true
    }
}
