// Bluetooth-Ablauf: Verbinden, Anmelden, Werte abfragen. Es wird nichts am Fahrzeug verändert –
// gesendet werden nur Anmelde-, Bestätigungs- und Abfragenachrichten.
// Angelehnt an mehesbalazs/xiaomi-scooter-4-pro-2, MIT License, Copyright (c) 2026 mehesbalazs
// (Lizenztext: THIRD_PARTY_NOTICES.md in diesem Ordner).

import CoreBluetooth
import CryptoKit
import Foundation

enum XiaomiScooterError: Error {
    case bluetoothOff, connection, unsupported, handshake, rejected, noAnswer, disconnected
}

struct XiaomiScooterCandidate: Identifiable, Equatable {
    let id: UUID
    let name: String?
    let productId: Int?
    /// Kündigt den Xiaomi-Dienst FE95 an.
    let isXiaomi: Bool
    let signal: Int
}

/// Wartet auf Nachrichten eines Kanals, mit Zeitlimit.
@MainActor private final class XiaomiInbox {
    private var items: [Data] = []
    private var waiter: CheckedContinuation<Data?, Never>?
    private var ticket = 0
    private var closed = false

    func put(_ data: Data) {
        if let waiter { self.waiter = nil; ticket += 1; waiter.resume(returning: data) }
        else if !closed, items.count < 256 { items.append(data) }
    }

    func next(_ timeout: TimeInterval) async -> Data? {
        if !items.isEmpty { return items.removeFirst() }
        if closed || waiter != nil { return nil }
        ticket += 1
        let mine = ticket
        return await withCheckedContinuation { continuation in
            waiter = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.expire(mine)
            }
        }
    }

    private func expire(_ expired: Int) {
        guard expired == ticket, let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: nil)
    }

    func drain() { items = [] }
    func reopen() { close(); closed = false }
    func close() {
        closed = true
        items = []
        ticket += 1
        let pending = waiter
        waiter = nil
        pending?.resume(returning: nil)
    }
}

@MainActor final class XiaomiScooterSession: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum Stage: Equatable { case idle, scanning, connecting, loggingIn, reading, ready, failed }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var candidates: [XiaomiScooterCandidate] = []
    @Published private(set) var values: [XiaomiProperty: Double] = [:]
    @Published private(set) var updated: Date?
    @Published private(set) var failure: XiaomiScooterError?
    /// Technisches Protokoll für die Fehlersuche. Enthält nie Schlüssel, PIN oder Sitzungswerte.
    @Published private(set) var log: [String] = []

    private static let service = CBUUID(string: "FE95")
    private static let control = CBUUID(string: "0010")
    private static let loginChannel = CBUUID(string: "0016")
    private static let requestChannel = CBUUID(string: "001A")
    private static let responseChannel = CBUUID(string: "001B")
    private static let mcuChannel = CBUUID(string: "001C")
    private static let channels = ["0010", "0016", "001A", "001B", "001C", "0017", "0018"].map { CBUUID(string: $0) }
    private static let chunkSize = 18
    private static let ready = Data([0, 0, 1, 1])
    private static let done = Data([0, 0, 1, 0])

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var pendingSubscriptions = 0
    private var keys: XiaomiSessionKeys?
    private var counter = 0
    /// Nutzdaten je Paket beim Schlüsseltausch; größer, sobald die Paketgröße ausgehandelt ist.
    private var parcelSize = 18
    private var work: Task<Void, Never>?
    private var started = Date()

    private let events = XiaomiInbox()
    private let controlInbox = XiaomiInbox()
    private let loginInbox = XiaomiInbox()
    private let dataInbox = XiaomiInbox()
    private let mcuInbox = XiaomiInbox()

    // MARK: - Bedienung

    func scan() {
        stop()
        candidates = []
        failure = nil
        stage = .scanning
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        else { startScanIfPossible() }
    }

    func connect(_ id: UUID, scooterKey: Data) {
        guard let central, let target = peripherals[id] else { return }
        central.stopScan()
        work?.cancel()
        reset()
        log = []
        started = Date()
        failure = nil
        values = [:]
        updated = nil
        stage = .connecting
        peripheral = target
        target.delegate = self
        work = Task { [weak self] in await self?.run(target, scooterKey: scooterKey) }
    }

    func refresh() {
        guard stage == .ready else { return }
        stage = .reading
        work = Task { [weak self] in
            guard let self else { return }
            do { try await self.readAll() } catch { self.fail(error) }
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        reset()
        closeInboxes()
        stage = .idle
    }

    // MARK: - Ablauf

    private func run(_ target: CBPeripheral, scooterKey: Data) async {
        do {
            central?.connect(target, options: nil)
            guard await events.next(10) != nil else { throw XiaomiScooterError.connection }
            try Task.checkCancellation()
            note("verbunden")
            target.discoverServices([Self.service])
            // Zweites Ereignis: alle Benachrichtigungen sind eingerichtet.
            guard await events.next(10) != nil else { throw XiaomiScooterError.unsupported }
            try Task.checkCancellation()
            try await pause(0.4)
            stage = .loggingIn
            try await login(scooterKey: scooterKey)
            stage = .reading
            try await readAll()
        } catch {
            fail(error)
        }
    }

    private func login(scooterKey: Data) async throws {
        note("Schritt: Begrüßung")
        try send(Data([0xa4]), to: Self.control)
        guard let hello = await loginInbox.next(4), hello.count >= 6,
              [UInt8](hello.prefix(3)) == [0, 0, 4] else { throw XiaomiScooterError.handshake }
        // Der Scooter prüft danach die Paketgröße und schickt weitere Begrüßungspakete (beim Scooter 5
        // ein langes mit Füllbytes). Jedes wird mit Kennung 05 statt 04 zurückgeschickt; erst wenn
        // 0,6 s nichts mehr kommt, beginnt die Anmeldung.
        if let peripheral { note("Größte Paketlänge: \(peripheral.maximumWriteValueLength(for: .withoutResponse)) Byte") }
        parcelSize = Self.chunkSize
        var greeting = hello
        for _ in 0..<8 {
            var reply = [UInt8](greeting)
            reply[2] = 5
            try send(Data(reply), to: Self.loginChannel)
            guard let following = await loginInbox.next(0.6), following.count >= 4,
                  [UInt8](following.prefix(3)) == [0, 0, 4] else { break }
            greeting = following
            // Das lange Prüfpaket wurde beantwortet: ab jetzt gilt die Größe aus der ersten Begrüßung.
            if let peripheral {
                let offered = Int([UInt8](hello)[5])
                let possible = peripheral.maximumWriteValueLength(for: .withoutResponse) - 2
                parcelSize = max(Self.chunkSize, min(offered, possible))
            }
        }
        note("Paketgröße beim Schlüsseltausch: \(parcelSize) Byte")
        try Task.checkCancellation()
        loginInbox.drain()
        controlInbox.drain()

        note("Schritt: Anmeldung starten, eigenen Schlüsselteil senden")
        let own = P256.KeyAgreement.PrivateKey()
        let ownPublic = Data(own.publicKey.x963Representation.dropFirst())
        try send(Data([0x20, 0, 0]), to: Self.control)
        try await sendParcel(type: 3, ownPublic)
        note("Schritt: Scooter-Schlüsselteil empfangen")
        let remote = try await receiveParcel()
        note("Scooter-Schlüsselteil: \(remote.count) Byte")
        guard remote.count == 64,
              let peer = try? P256.KeyAgreement.PublicKey(x963Representation: Data([0x04]) + remote),
              let secret = try? own.sharedSecretFromKeyAgreement(with: peer) else { throw XiaomiScooterError.handshake }
        let derived = XiaomiCrypto.derive(shared: secret.withUnsafeBytes { Data($0) }, scooterKey: scooterKey)
        guard let proof = XiaomiCrypto.loginProof(derived: derived, scooterPublicKey: remote) else {
            throw XiaomiScooterError.handshake
        }
        note("Schritt: Nachweis senden")
        try await sendParcel(type: 5, proof)
        note("Schritt: Ergebnis abwarten")

        guard let result = await controlInbox.next(8), let code = result.first else { throw XiaomiScooterError.handshake }
        if code == 0x22 || code == 0x23 { throw XiaomiScooterError.rejected }
        guard code == 0x21, let session = XiaomiSessionKeys(derived: derived) else { throw XiaomiScooterError.handshake }
        keys = session
        counter = 0

        // Vor der ersten Abfrage wird die Controller-Info gelesen (Teil des Ablaufs).
        for first: UInt8 in [0, 1] {
            try send(Data([first, 0]), to: Self.mcuChannel)
            _ = await mcuInbox.next(3)
            try Task.checkCancellation()
        }
    }

    private func sendParcel(type: UInt8, _ payload: Data) async throws {
        let parts = split(payload, size: parcelSize)
        try send(Data([0, 0, 0, type, UInt8(parts.count), 0]), to: Self.loginChannel)
        guard await nextLogin() == Self.ready else { throw XiaomiScooterError.handshake }
        for (index, part) in parts.enumerated() {
            try send(Data([UInt8(index + 1), 0]) + part, to: Self.loginChannel)
        }
        guard await nextLogin() == Self.done else { throw XiaomiScooterError.handshake }
    }

    private func receiveParcel() async throws -> Data {
        guard let header = await nextLogin(), header.count >= 6 else { throw XiaomiScooterError.handshake }
        let b = [UInt8](header)
        // Kurzform: alles in einem Paket [00 00 02 Typ Daten], bestätigt mit [00 00 03 00].
        if b[0] == 0 && b[1] == 0 && b[2] == 2 {
            try send(Data([0, 0, 3, 0]), to: Self.loginChannel)
            return Data(b.dropFirst(4))
        }
        let count = Int(b[4]) | Int(b[5]) << 8
        guard (1...64).contains(count) else { throw XiaomiScooterError.handshake }
        try send(Self.ready, to: Self.loginChannel)
        var result = Data()
        for _ in 0..<count {
            guard let frame = await nextLogin(), frame.count > 2 else { throw XiaomiScooterError.handshake }
            result.append(Data(frame.dropFirst(2)))
        }
        try send(Self.done, to: Self.loginChannel)
        return result
    }

    /// Nächstes Anmelde-Paket; verspätete Begrüßungspakete werden übersprungen.
    private func nextLogin() async -> Data? {
        for _ in 0..<4 {
            guard let frame = await loginInbox.next(6) else { return nil }
            if [UInt8](frame.prefix(3)) != [0, 0, 4] { return frame }
        }
        return nil
    }

    private func readAll() async throws {
        var answered = 0
        for property in XiaomiProperty.allCases {
            try Task.checkCancellation()
            let (siid, piid) = property.address
            let frame = XiaomiFrame.get(siid: siid, piid: piid)
            var answer = try await request(frame)
            if answer == nil {
                try await pause(0.2)
                answer = try await request(frame)
            }
            // Gar keine Antwort: die Sitzung ist tot, weitere Fragen bringen nichts.
            guard let response = answer else { throw XiaomiScooterError.noAnswer }
            if let raw = XiaomiFrame.value(in: response, siid: siid, piid: piid), let number = property.number(from: raw) {
                values[property] = number
                answered += 1
            } else {
                values[property] = nil
                note("Wert \(siid).\(piid) nicht lesbar: \(hex(response.prefix(24)))")
            }
        }
        try Task.checkCancellation()
        note("\(answered) von \(XiaomiProperty.allCases.count) Werten gelesen")
        updated = Date()
        stage = .ready
    }

    /// Eine verschlüsselte Abfrage samt Bestätigungen; liefert die entschlüsselte Antwort.
    private func request(_ frame: Data) async throws -> Data? {
        guard let keys, let payload = XiaomiFrame.encrypt(frame, keys: keys, counter: counter) else {
            throw XiaomiScooterError.disconnected
        }
        counter += 1
        let parts = split(payload)
        dataInbox.drain()
        try send(Data([0, 0, 0, 0, UInt8(parts.count), 0]), to: Self.requestChannel)
        var sent = false
        var expected: Int?
        var received: [Int: Data] = [:]
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            try Task.checkCancellation()
            guard let message = await dataInbox.next(max(0.05, deadline.timeIntervalSinceNow)) else { break }
            // Erstes Byte: Kanal (0 = Anfragekanal 001A, 1 = Antwortkanal 001B), siehe didUpdateValueFor.
            let source = message.first == 0 ? Self.requestChannel : Self.responseChannel
            let b = [UInt8](message.dropFirst())
            let isControl = b.count >= 3 && b[0] == 0 && b[1] == 0
            if isControl && b[2] == 1 {
                let status = b.count > 3 ? b[3] : 0xff
                if status == 1 && !sent {
                    sent = true
                    for (index, part) in parts.enumerated() {
                        try send(Data([UInt8(index + 1), 0]) + part, to: Self.requestChannel)
                        try await pause(0.03)
                    }
                } else if status == 5 {
                    for offset in stride(from: 4, to: b.count - 1, by: 2) {
                        let sequence = Int(b[offset]) | Int(b[offset + 1]) << 8
                        guard (1...parts.count).contains(sequence) else { continue }
                        try send(Data([UInt8(sequence), 0]) + parts[sequence - 1], to: Self.requestChannel)
                        try await pause(0.03)
                    }
                }
            } else if isControl && b[2] == 0 && b.count >= 6 {
                expected = Int(b[4]) | Int(b[5]) << 8
                try send(Self.ready, to: source)
            } else if !isControl && b.count > 2 {
                let sequence = Int(b[0]) | Int(b[1]) << 8
                if sequence >= 1 && sequence <= 64 { received[sequence] = Data(b.dropFirst(2)) }
                if let expected, expected > 0, received.count >= expected {
                    try send(Self.done, to: source)
                    let assembled = received.keys.sorted().reduce(into: Data()) { $0.append(received[$1] ?? Data()) }
                    return XiaomiFrame.decrypt(assembled, keys: keys)
                }
            }
        }
        return nil
    }

    // MARK: - Hilfen

    private func split(_ data: Data, size: Int = 18) -> [Data] {
        let b = [UInt8](data)
        return stride(from: 0, to: b.count, by: size).map { Data(b[$0..<min($0 + size, b.count)]) }
    }

    private func send(_ data: Data, to uuid: CBUUID) throws {
        guard let peripheral, peripheral.state == .connected, let characteristic = characteristics[uuid] else {
            throw XiaomiScooterError.disconnected
        }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        // Lange Pakete nur mit Länge: darin stecken Nachweis bzw. verschlüsselte Abfragen.
        note("→ \(uuid.uuidString) \(data.count <= 6 ? hex(data) : "\(data.count) Byte")")
        peripheral.writeValue(data, for: characteristic, type: type)
    }

    private func pause(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func hex<D: Sequence>(_ data: D) -> String where D.Element == UInt8 {
        data.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private func note(_ line: String) {
        log.append(String(format: "%5.1fs ", Date().timeIntervalSince(started)) + line)
        if log.count > 250 { log.removeFirst(log.count - 250) }
    }

    /// Bei der Anmeldung vollständig (dort kommt nur Öffentliches), danach nur Steuerpakete.
    private func noteIncoming(_ data: Data, from uuid: CBUUID) {
        let isControl = [UInt8](data.prefix(2)) == [0, 0]
        let full = stage == .loggingIn || (isControl && data.count <= 20)
        let shown = data.count > 24 ? "\(hex(data.prefix(24))) … (\(data.count) Byte)" : hex(data)
        note("← \(uuid.uuidString) \(full ? shown : "\(data.count) Byte")")
    }

    private func describeChannels() -> String {
        characteristics.values.map { c -> String in
            var flags: [String] = []
            if c.properties.contains(.read) { flags.append("r") }
            if c.properties.contains(.write) { flags.append("w") }
            if c.properties.contains(.writeWithoutResponse) { flags.append("wn") }
            if c.properties.contains(.notify) { flags.append("n") }
            if c.properties.contains(.indicate) { flags.append("i") }
            return "\(c.uuid.uuidString)(\(flags.joined(separator: ",")))"
        }.sorted().joined(separator: " ")
    }

    private func fail(_ error: Error) {
        if error is CancellationError || Task.isCancelled { return }
        let reason = error as? XiaomiScooterError ?? .disconnected
        note("Abbruch: \(reason)")
        failure = reason
        stage = .failed
        // Zuerst den Ablauf abbrechen, damit sein Folgefehler die Ursache nicht überschreibt.
        work?.cancel()
        work = nil
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        reset()
        closeInboxes()
    }

    private func reset() {
        keys = nil
        counter = 0
        characteristics = [:]
        pendingSubscriptions = 0
        [events, controlInbox, loginInbox, dataInbox, mcuInbox].forEach { $0.reopen() }
    }

    private func closeInboxes() {
        [events, controlInbox, loginInbox, dataInbox, mcuInbox].forEach { $0.close() }
    }

    private func startScanIfPossible() {
        guard stage == .scanning, let central else { return }
        switch central.state {
        case .poweredOn:
            // Bereits mit dem iPhone verbundene Geräte werben nicht mehr und werden deshalb extra geholt.
            for known in central.retrieveConnectedPeripherals(withServices: [Self.service]) {
                add(known, name: known.name, productId: nil, isXiaomi: true, signal: nil)
            }
            // Duplikate zulassen: nach einem abgebrochenen Versuch muss eine neue Werbung des
            // Scooters sofort durchkommen statt durch einen gecachten Eintrag unterdrückt zu werden.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        case .poweredOff, .unauthorized, .unsupported:
            failure = .bluetoothOff
            stage = .failed
        default:
            break
        }
    }

    private func add(_ peripheral: CBPeripheral, name: String?, productId: Int?, isXiaomi: Bool, signal: Int?) {
        let index = candidates.firstIndex { $0.id == peripheral.identifier }
        let old = index.map { candidates[$0] }
        // Name und Xiaomi-Kennung kommen oft erst mit einem späteren Paket; Bekanntes bleibt erhalten.
        let candidate = XiaomiScooterCandidate(
            id: peripheral.identifier,
            name: name ?? old?.name,
            productId: productId ?? old?.productId,
            isXiaomi: isXiaomi || old?.isXiaomi == true,
            signal: signal ?? old?.signal ?? 0)
        peripherals[candidate.id] = peripheral
        if let index { candidates[index] = candidate }
        else if candidates.count < 150 { candidates.append(candidate) }
    }

    // MARK: - CoreBluetooth (läuft auf der Hauptwarteschlange)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state != .poweredOn, peripheral != nil { fail(XiaomiScooterError.bluetoothOff) }
            else { startScanIfPossible() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            // Alle Geräte anzeigen: nicht jeder Scooter kündigt den Xiaomi-Dienst FE95 an.
            let serviceData = (advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[Self.service]
            let advertised = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.contains(Self.service) ?? false
            let b = serviceData.map { [UInt8]($0) } ?? []
            add(peripheral,
                name: peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String,
                productId: b.count >= 4 ? Int(b[2]) | Int(b[3]) << 8 : nil,
                isXiaomi: serviceData != nil || advertised,
                signal: RSSI.intValue)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            events.put(Data([1]))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            fail(XiaomiScooterError.connection)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            fail(XiaomiScooterError.disconnected)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
                fail(XiaomiScooterError.unsupported)
                return
            }
            peripheral.discoverCharacteristics(Self.channels, for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            for characteristic in service.characteristics ?? [] { characteristics[characteristic.uuid] = characteristic }
            let required = [Self.control, Self.loginChannel, Self.requestChannel, Self.responseChannel, Self.mcuChannel]
            guard required.allSatisfy({ characteristics[$0] != nil }) else {
                fail(XiaomiScooterError.unsupported)
                return
            }
            let notifying = characteristics.values.filter { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }
            pendingSubscriptions = notifying.count
            note("Kanäle: \(describeChannels())")
            if notifying.isEmpty { fail(XiaomiScooterError.unsupported) }
            notifying.forEach { peripheral.setNotifyValue(true, for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, pendingSubscriptions > 0 else { return }
            pendingSubscriptions -= 1
            if pendingSubscriptions == 0 { events.put(Data([2])) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, error == nil, let value = characteristic.value else { return }
            noteIncoming(value, from: characteristic.uuid)
            switch characteristic.uuid {
            case Self.control: controlInbox.put(value)
            case Self.loginChannel: loginInbox.put(value)
            case Self.requestChannel: dataInbox.put(Data([0]) + value)
            case Self.responseChannel: dataInbox.put(Data([1]) + value)
            case Self.mcuChannel: mcuInbox.put(value)
            default: break
            }
        }
    }
}
