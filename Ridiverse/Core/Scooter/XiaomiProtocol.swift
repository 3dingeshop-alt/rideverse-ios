// Nachrichten und Werte für das Auslesen eines Xiaomi-Scooters. Reine Funktionen, ohne Bluetooth.
// Angelehnt an mehesbalazs/xiaomi-scooter-4-pro-2, MIT License, Copyright (c) 2026 mehesbalazs
// (Lizenztext: THIRD_PARTY_NOTICES.md in diesem Ordner).
//
// WICHTIG: Es gibt hier absichtlich nur „Wert abfragen“ (GET). Ein Schreibbefehl (SET) ist nicht
// programmiert, damit die App am Fahrzeug nichts verändern kann.
// Die Vorlage ist am 4 Pro (2. Gen) geprüft, nicht am Scooter 5.

import Foundation

struct XiaomiSessionKeys {
    let deviceKey: Data, appKey: Data, deviceIV: Data, appIV: Data
    init?(derived: Data) {
        let b = [UInt8](derived)
        guard b.count >= 40 else { return nil }
        deviceKey = Data(b[0..<16])
        appKey = Data(b[16..<32])
        deviceIV = Data(b[32..<36])
        appIV = Data(b[36..<40])
    }
}

enum XiaomiFrame {
    /// Abfrage eines Werts: [Länge|0x2000][tid][op=2][Anzahl=1][siid][piid].
    static func get(siid: Int, piid: Int) -> Data {
        let total = 9
        let flagged = total | 0x2000
        return Data([UInt8(flagged & 0xff), UInt8(flagged >> 8), 1, 0, 2, 1,
                     UInt8(siid), UInt8(piid & 0xff), UInt8(piid >> 8)])
    }

    private static func nonce(_ iv: Data, _ counter: Int) -> Data {
        iv + Data(count: 4) + Data((0..<4).map { UInt8((counter >> ($0 * 8)) & 0xff) })
    }

    static func encrypt(_ frame: Data, keys: XiaomiSessionKeys, counter: Int) -> Data? {
        guard let sealed = XiaomiCrypto.seal(key: keys.appKey, nonce: nonce(keys.appIV, counter), plaintext: frame) else { return nil }
        return Data([UInt8(counter & 0xff), UInt8((counter >> 8) & 0xff)]) + sealed
    }

    static func decrypt(_ payload: Data, keys: XiaomiSessionKeys) -> Data? {
        let b = [UInt8](payload)
        guard b.count >= 6 else { return nil }
        let counter = Int(b[0]) | Int(b[1]) << 8
        return XiaomiCrypto.open(key: keys.deviceKey, nonce: nonce(keys.deviceIV, counter), sealed: Data(b[2...]))
    }

    /// Antwort auf eine Abfrage: [Kopf 6][siid][piid 2][Status 2][Typ/Länge 2][Wert].
    /// `nil`, wenn die Antwort nicht zur Frage passt, einen Fehlerstatus hat oder unvollständig ist.
    static func value(in response: Data, siid: Int, piid: Int) -> Data? {
        let b = [UInt8](response)
        guard b.count >= 13, b[4] == 3, Int(b[6]) == siid,
              Int(b[7]) | Int(b[8]) << 8 == piid,
              b[9] == 0, b[10] == 0 else { return nil }
        let length = (Int(b[11]) | Int(b[12]) << 8) & 0x0fff
        guard length > 0, b.count >= 13 + length else { return nil }
        return Data(b[13..<(13 + length)])
    }
}

/// Die angezeigten Werte. Bewusst ohne Seriennummern und Sperrstatus.
enum XiaomiProperty: String, CaseIterable, Identifiable {
    case battery, range, charging, health, cycles, batteryTemperature
    case totalDistance, tripDistance, ridingTime, averageSpeed, highestSpeed
    case scooterTemperature, fault

    enum Group: CaseIterable { case battery, ride, vehicle }
    enum Kind { case unsigned, signed, float, flag }

    var id: String { rawValue }

    var group: Group {
        switch self {
        case .battery, .range, .charging, .health, .cycles, .batteryTemperature: return .battery
        case .totalDistance, .tripDistance, .ridingTime, .averageSpeed, .highestSpeed: return .ride
        case .scooterTemperature, .fault: return .vehicle
        }
    }

    var address: (siid: Int, piid: Int) {
        switch self {
        case .battery: return (1, 2)
        case .range: return (1, 7)
        case .charging: return (3, 10)
        case .health: return (3, 12)
        case .cycles: return (3, 11)
        case .batteryTemperature: return (3, 2)
        case .totalDistance: return (2, 6)
        case .tripDistance: return (1, 9)
        case .ridingTime: return (2, 8)
        case .averageSpeed: return (2, 1)
        case .highestSpeed: return (2, 9)
        case .scooterTemperature: return (3, 3)
        case .fault: return (1, 8)
        }
    }

    private var kind: Kind {
        switch self {
        case .range, .totalDistance, .tripDistance, .ridingTime, .averageSpeed, .highestSpeed: return .float
        case .batteryTemperature, .scooterTemperature: return .signed
        case .charging: return .flag
        case .battery, .health, .cycles, .fault: return .unsigned
        }
    }

    var unit: String {
        switch self {
        case .battery, .health: return "%"
        case .range, .totalDistance, .tripDistance: return "km"
        case .averageSpeed, .highestSpeed: return "km/h"
        case .batteryTemperature, .scooterTemperature: return "°C"
        case .ridingTime: return "min"
        case .charging, .cycles, .fault: return ""
        }
    }

    var isFlag: Bool { kind == .flag }
    var decimals: Int {
        switch self {
        case .range, .totalDistance, .tripDistance, .averageSpeed, .highestSpeed: return 1
        default: return 0
        }
    }

    /// Zahl aus den Rohbytes; `nil` bei falscher Länge oder unsinnigem Wert.
    func number(from raw: Data) -> Double? {
        let b = [UInt8](raw)
        switch kind {
        case .signed:
            return b.count == 1 ? Double(Int8(bitPattern: b[0])) : nil
        case .flag:
            return b.count == 1 && b[0] <= 1 ? Double(b[0]) : nil
        case .unsigned:
            guard (1...4).contains(b.count) else { return nil }
            let n = b.enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
            if unit == "%" && n > 100 { return nil }
            return Double(n)
        case .float:
            guard b.count == 4 else { return nil }
            let bits = b.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << UInt32($1.offset * 8) }
            let value = Double(Float(bitPattern: bits))
            // Strecken und Tempo kommen in Hundertsteln, die Fahrzeit schon in Minuten.
            let scaled = self == .ridingTime ? value : value * 0.01
            return scaled.isFinite && scaled >= 0 && scaled < 1_000_000 ? scaled : nil
        }
    }
}

enum XiaomiKeyInput {
    /// 64 Hex-Zeichen (32 Byte), Leerzeichen und Zeilenumbrüche werden ignoriert.
    static func parse(_ text: String) -> Data? {
        let clean = text.filter { !$0.isWhitespace }
        guard clean.count == 64, clean.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        var data = Data()
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }
}
