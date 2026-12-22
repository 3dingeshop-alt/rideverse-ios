import Foundation
import CoreBluetooth
import CryptoKit
import Security
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import FirebaseRemoteConfig
import Network
import UIKit

/// Bluetooth relay: receiving is always on once the feature is enabled, sending is asked during SOS setup.
/// Received locations remain encrypted for the server.
/// iOS may suspend Bluetooth in the background; no promise of delivery or permanent scanning.
@MainActor final class OfflineSOS: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate, CBPeripheralDelegate {
    static let shared = OfflineSOS()
    @Published private(set) var enabled = false
    @Published private(set) var sendEnabled = false
    @Published private(set) var receiveEnabled = false
    /// Noch nicht gefragt, ob das eigene SOS ohne Empfang gesendet werden soll.
    @Published private(set) var needsSendChoice = false
    private var keepingAwake = false
    @Published private(set) var message: String?
    @Published private(set) var bluetoothReady = false
    @Published private(set) var broadcasting = false
    @Published private(set) var busy = false
    @Published private(set) var cachedEligible = false
    private let defaults = UserDefaults.standard
    private let functions = Functions.functions(region: "europe-west3")
    private var uid: String?
    private var central: CBCentralManager?
    private var peripheral: CBPeripheralManager?
    private var served: CBMutableCharacteristic?
    private var publishing = false
    private var serving = Data([0])
    private var wanted = Data([0])
    private var peers: [UUID: CBPeripheral] = [:]
    private var visited: [UUID: Date] = [:]
    private var queue = RelayTransport.Queue()
    private var own: Data?
    private var ownStarted: Date?
    private var usedForAlert = false
    private var rideActive = false
    private var monitor: NWPathMonitor?
    private var maintenance: Task<Void, Never>?
    private var flushing = false
    private var networkAvailable = true
    private var permissionProbe: CBCentralManager?
    private let serviceID = CBUUID(string: RelayTransport.service)
    private let packetsID = CBUUID(string: RelayTransport.characteristic)
    private func key(_ suffix: String, owner: String? = nil) -> String { "sos-relay.\(owner ?? uid ?? "signed-out").\(suffix)" }
    var testMode: Bool { !RemoteConfig.remoteConfig()["sos_relay_enabled"].boolValue }
    var canStartOffline: Bool {
        enabled && sendEnabled && cachedEligible && uid == Auth.auth().currentUser?.uid && uid != nil &&
        defaults.data(forKey: key("keyID")) != nil && defaults.data(forKey: key("serverKey")) != nil && defaults.double(forKey: key("cancel")) == 0
    }
    /// Only cache eligibility returned by the server; never copy names or contact addresses.
    func rememberEligibility(_ state: [String: Any]) {
        guard uid != nil, uid == Auth.auth().currentUser?.uid else { return }
        cachedEligible = state.featureBool("enabled") && state.featureBool("profileReady") && state.featureBool("consentAccepted") && state.featureRows("contacts").contains { $0.featureString("status") == "CONFIRMED" }
        defaults.set(cachedEligible, forKey: key("eligible"))
    }
    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func refresh() async {
        let current = Auth.auth().currentUser?.uid
        if current != uid {
            stopBluetooth(); own = nil; ownStarted = nil; usedForAlert = false; rideActive = false
            queue = RelayTransport.Queue(); visited = [:]; enabled = false; cachedEligible = false; uid = current
            if let data = defaults.data(forKey: key("queue")), let saved = try? JSONDecoder().decode(RelayTransport.Queue.self, from: data) { queue = saved }
        }
        guard let owner = uid else { sendEnabled = false; receiveEnabled = false; needsSendChoice = false; return }
        // Empfang ist aus Sicherheitsgründen immer an.
        sendEnabled = defaults.bool(forKey: key("send")); receiveEnabled = true
        needsSendChoice = defaults.object(forKey: key("send")) == nil
        cachedEligible = defaults.bool(forKey: key("eligible"))
        // Keep the last fetched feature flag usable offline; refresh it below when possible.
        enabled = RemoteConfig.remoteConfig()["sos_relay_enabled"].boolValue || defaults.bool(forKey: key("adminTester"))
        sync()
        let config = RemoteConfig.remoteConfig()
        config.setDefaults(["sos_relay_enabled": false as NSNumber])
        _ = try? await config.fetchAndActivate()
        var admin = defaults.bool(forKey: key("adminTester"))
        if let document = try? await Firestore.firestore().collection("users").document(owner).getDocument() { admin = document.data()?["role"] as? String == "ADMIN" }
        guard Auth.auth().currentUser?.uid == owner, uid == owner else { return }
        defaults.set(admin, forKey: key("adminTester"))
        enabled = config["sos_relay_enabled"].boolValue || admin
        sync()
        await maintain()
    }

    /// Zeigt einmal die Bluetooth-Abfrage des Systems, ohne schon zu senden oder zu empfangen.
    func askBluetoothPermission() {
        guard central == nil, CBCentralManager.authorization == .notDetermined else { return }
        permissionProbe = CBCentralManager(delegate: nil, queue: .main)
    }

    func setSending(_ send: Bool) async {
        guard !busy, let owner = uid, enabled else { return }
        busy = true; message = nil; defer { busy = false }
        let wasSending = sendEnabled
        sendEnabled = send; needsSendChoice = false
        defaults.set(send, forKey: key("send"))
        if !send { own = nil; ownStarted = nil }
        if wasSending && !send { defaults.set(Date().timeIntervalSince1970, forKey: key("cancel")) }
        sync()
        do {
            try await settleCancel(owner)
            if send { try await enroll(owner) }
        } catch { message = featureText("Offline-SOS konnte noch nicht eingerichtet werden. Bitte mit Internet erneut versuchen.", "Offline SOS could not be set up yet. Please try again with an internet connection.") }
    }

    private func signingKey(_ owner: String) throws -> P256.Signing.PrivateKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "RideVerse.SOSRelay", kSecAttrAccount as String: owner]
        var item: CFTypeRef?
        let result = SecItemCopyMatching(query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { _, new in new } as CFDictionary, &item)
        if result == errSecSuccess, let data = item as? Data { return try P256.Signing.PrivateKey(rawRepresentation: data) }
        guard result == errSecItemNotFound else { throw RelayPacket.PacketError.invalidInput }
        let created = P256.Signing.PrivateKey()
        var insert = query
        insert[kSecValueData as String] = created.rawRepresentation
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(insert as CFDictionary, nil) == errSecSuccess else { throw RelayPacket.PacketError.invalidInput }
        return created
    }
    private func enroll(_ owner: String) async throws {
        guard uid == owner, Auth.auth().currentUser?.uid == owner else { return }
        if defaults.data(forKey: key("keyID", owner: owner)) != nil && defaults.data(forKey: key("serverKey", owner: owner)) != nil { return }
        let privateKey = try signingKey(owner)
        let result = try await call("registerSafetyRelayKey", ["publicKey": privateKey.publicKey.x963Representation.base64EncodedString()])
        guard uid == owner, Auth.auth().currentUser?.uid == owner else { return }
        let hex = result["keyId"] as? String ?? ""
        let bytes = stride(from: 0, to: hex.count, by: 2).compactMap { index -> UInt8? in
            guard index + 2 <= hex.count else { return nil }
            let start = hex.index(hex.startIndex, offsetBy: index)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)
        }
        guard bytes.count == 8, let server = Data(base64Encoded: result["serverPublicKey"] as? String ?? ""), server.count == 65 else { throw RelayPacket.PacketError.invalidInput }
        defaults.set(Data(bytes), forKey: key("keyID", owner: owner)); defaults.set(server, forKey: key("serverKey", owner: owner))
    }
    private func settleCancel(_ owner: String) async throws {
        let at = defaults.double(forKey: key("cancel", owner: owner))
        guard at > 0, uid == owner, Auth.auth().currentUser?.uid == owner else { return }
        _ = try await call("unregisterSafetyRelayKeys")
        defaults.removeObject(forKey: key("keyID", owner: owner)); defaults.removeObject(forKey: key("serverKey", owner: owner))
        guard uid == owner, Auth.auth().currentUser?.uid == owner else { return }
        let state = try await call("getSafetyStatus"), incident = state["incident"] as? [String: Any] ?? [:]
        if !RideSafetyMonitor.shared.hasAlert, incident["relayed"] as? Bool == true,
           ((incident["createdAt"] as? NSNumber)?.doubleValue ?? 0) >= (at - RelayPacket.ttl) * 1000 {
            _ = try await call("stopSafetyAlert", ["incidentId": incident["id"] as? String ?? ""])
        }
        defaults.removeObject(forKey: key("cancel", owner: owner))
    }

    func updateAlert(due: Bool, automatic: Bool, location: RelayPacket.Location?, riding: Bool) {
        rideActive = riding
        guard enabled, sendEnabled, let owner = uid, Auth.auth().currentUser?.uid == owner else { own = nil; sync(); return }
        if !due { own = nil; ownStarted = nil }
        else if defaults.double(forKey: key("cancel")) == 0, own == nil || Date().timeIntervalSince(ownStarted ?? .distantPast) > 1200 {
            if let id = defaults.data(forKey: key("keyID")), let server = defaults.data(forKey: key("serverKey")), let signer = try? signingKey(owner) {
                own = try? RelayPacket.build(keyId: id, createdAt: Date(), automatic: automatic, location: location, serverPublicKey: server) { try signer.signature(for: $0).rawRepresentation }
                if own != nil { ownStarted = Date(); usedForAlert = true }
            }
        }
        sync()
    }
    func cancelOwnAlert() {
        own = nil; ownStarted = nil
        if usedForAlert { defaults.set(Date().timeIntervalSince1970, forKey: key("cancel")); usedForAlert = false }
        sync()
        Task { await maintain() }
    }
    func clearOwnAlert() { own = nil; ownStarted = nil; sync() }

    private func persistQueue() {
        queue.prune()
        if let data = try? JSONEncoder().encode(queue) { defaults.set(data, forKey: key("queue")) }
    }
    private func maintain() async {
        guard !flushing, networkAvailable, let owner = uid, Auth.auth().currentUser?.uid == owner else { return }
        flushing = true; defer { flushing = false }
        do {
            try await settleCancel(owner)
            if enabled && sendEnabled { try await enroll(owner) }
            queue.prune()
            if enabled && receiveEnabled {
                for packet in queue.entries {
                    guard uid == owner, Auth.auth().currentUser?.uid == owner, receiveEnabled else { return }
                    do { _ = try await call("relaySafetyAlert", ["packet": packet.base64EncodedString()]) }
                    catch {
                        let error = error as NSError
                        if error.domain != FunctionsErrorDomain || [FunctionsErrorCode.unavailable.rawValue, FunctionsErrorCode.deadlineExceeded.rawValue, FunctionsErrorCode.internal.rawValue, FunctionsErrorCode.unauthenticated.rawValue, FunctionsErrorCode.resourceExhausted.rawValue].contains(error.code) { break }
                    }
                    guard uid == owner else { return }
                    queue.entries.removeAll { $0 == packet }; persistQueue()
                }
            }
        } catch { /* Retry on connectivity changes and the maintenance timer. */ }
        sync()
    }
    private func sync() {
        guard uid != nil, Auth.auth().currentUser?.uid == uid, enabled, sendEnabled || receiveEnabled else { stopBluetooth(); return }
        // Creating the managers shows the system's Bluetooth permission prompt once.
        if central == nil { central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionRestoreIdentifierKey: "RideVerse.SOS.central"]) }
        if peripheral == nil { peripheral = CBPeripheralManager(delegate: self, queue: .main, options: [CBPeripheralManagerOptionRestoreIdentifierKey: "RideVerse.SOS.peripheral"]) }
        if monitor == nil {
            let path = NWPathMonitor(); monitor = path
            path.pathUpdateHandler = { [weak self] path in let available = path.status == .satisfied; Task { @MainActor in self?.networkAvailable = available; if available { await self?.maintain() } } }
            path.start(queue: DispatchQueue(label: "RideVerse.SOS.network"))
        }
        if maintenance == nil {
            maintenance = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    guard !Task.isCancelled else { break }
                    // Rediscover updated packets even when this relay itself has no network.
                    self?.central?.stopScan(); self?.sync(); self?.persistQueue()
                    await self?.maintain()
                }
            }
        }
        if central?.state == .poweredOn {
            if receiveEnabled { if central?.isScanning != true { central?.scanForPeripherals(withServices: [serviceID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]) } }
            else { central?.stopScan(); for peer in peers.values { central?.cancelPeripheralConnection(peer) }; peers.removeAll() }
        }
        queue.prune()
        let packets = (own.map { [$0] } ?? []) + (receiveEnabled && (rideActive || own != nil) ? queue.entries : [])
        wanted = RelayTransport.encode(packets)
        keepAwake(own != nil)
        publish()
    }
    /// Gesperrt oder im Hintergrund ist das iPhone für Android nicht auffindbar.
    private func keepAwake(_ awake: Bool) {
        guard awake != keepingAwake else { return }
        keepingAwake = awake
        UIApplication.shared.isIdleTimerDisabled = awake
    }
    private func publish() {
        guard let manager = peripheral, manager.state == .poweredOn else { return }
        if wanted == Data([0]) { manager.stopAdvertising(); broadcasting = false; return }
        serving = wanted // Dynamic read values support updates without disconnecting readers.
        if served == nil && !publishing {
            publishing = true
            let service = CBMutableService(type: serviceID, primary: true)
            let value = CBMutableCharacteristic(type: packetsID, properties: [.read], value: nil, permissions: [.readable])
            service.characteristics = [value]; served = value; manager.add(service)
        } else if served != nil && !publishing && !manager.isAdvertising { manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceID]]) }
    }
    private func stopBluetooth() {
        central?.stopScan(); for peer in peers.values { central?.cancelPeripheralConnection(peer) }; peers.removeAll()
        peripheral?.stopAdvertising(); broadcasting = false; wanted = Data([0]); serving = wanted
        monitor?.cancel(); monitor = nil; maintenance?.cancel(); maintenance = nil
        keepAwake(false)
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothReady = central.state == .poweredOn
        if central.state == .unauthorized { message = featureText("Bluetooth-Berechtigung fehlt. Bitte in den Einstellungen erlauben.", "Bluetooth permission is missing. Please allow it in Settings.") }
        if central.state == .poweredOn { sync() }
    }
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state != .poweredOn { served = nil; publishing = false; broadcasting = false }
        else { sync() }
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        publishing = false
        if error != nil { served = nil; return }
        publish()
    }
    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) { broadcasting = error == nil && peripheral.isAdvertising }
    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == packetsID, enabled, sendEnabled || receiveEnabled else { peripheral.respond(to: request, withResult: .readNotPermitted); return }
        guard request.offset <= serving.count else { peripheral.respond(to: request, withResult: .invalidOffset); return }
        request.value = serving.subdata(in: request.offset..<serving.count); peripheral.respond(to: request, withResult: .success)
    }
    func centralManager(_ central: CBCentralManager, didDiscover peer: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard enabled, receiveEnabled, peers.count < 2, peers[peer.identifier] == nil, Date().timeIntervalSince(visited[peer.identifier] ?? .distantPast) >= 60 else { return }
        visited = visited.filter { Date().timeIntervalSince($0.value) < 600 }; visited[peer.identifier] = Date()
        peers[peer.identifier] = peer; peer.delegate = self; central.connect(peer)
        Task { [weak self, weak peer] in try? await Task.sleep(nanoseconds: 12_000_000_000); guard let self, let peer, self.peers[peer.identifier] != nil else { return }; self.central?.cancelPeripheralConnection(peer); self.peers.removeValue(forKey: peer.identifier) }
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { peripheral.discoverServices([serviceID]) }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { peers.removeValue(forKey: peripheral.identifier) }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) { peers.removeValue(forKey: peripheral.identifier) }
    func peripheral(_ peer: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peer.services?.first(where: { $0.uuid == serviceID }) else { central?.cancelPeripheralConnection(peer); return }
        peer.discoverCharacteristics([packetsID], for: service)
    }
    func peripheral(_ peer: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let value = service.characteristics?.first(where: { $0.uuid == packetsID }) else { central?.cancelPeripheralConnection(peer); return }
        peer.readValue(for: value)
    }
    func peripheral(_ peer: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        defer { central?.cancelPeripheralConnection(peer) }
        guard enabled, receiveEnabled, error == nil, characteristic.uuid == packetsID, let data = characteristic.value else { return }
        for packet in RelayTransport.decode(data) { _ = queue.offer(packet) }
        persistQueue(); sync(); Task { await maintain() }
    }
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        for peer in dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? [] { central.cancelPeripheralConnection(peer) }
        Task { await refresh() }
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        peripheral.stopAdvertising(); peripheral.removeAllServices(); served = nil; publishing = false
        Task { await refresh() }
    }
}
