import SwiftUI
import UIKit

/// Versuch, nur für Admin-Konten: Werte eines Xiaomi-Scooters anzeigen. Keine Steuerung.
struct XiaomiScooterView: View {
    @StateObject private var session = XiaomiScooterSession()
    @State private var storedKey: Data? = XiaomiKeyStore.load()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                Text(featureText("Versuch mit dem Xiaomi Scooter 5: Es werden nur Werte angezeigt, am Scooter wird nichts verstellt. Trenne vorher Xiaomi Home. Ob es bei deinem Modell klappt, ist noch offen.",
                                 "Experiment with the Xiaomi Scooter 5: values are only displayed, nothing is changed on the scooter. Disconnect Xiaomi Home first. It is not yet known whether your model works."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                if let storedKey {
                    XiaomiConnectionPanel(session: session, scooterKey: storedKey) {
                        session.stop()
                        XiaomiKeyStore.delete()
                        self.storedKey = nil
                    }
                    if !session.log.isEmpty { XiaomiLogPanel(lines: session.log) }
                } else {
                    XiaomiKeyForm { key in
                        guard XiaomiKeyStore.save(key) else { return false }
                        storedKey = key
                        return true
                    }
                }
            }
            .padding(.vertical, RVSpacing.m)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Xiaomi-Werte", "Xiaomi values"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { session.stop() }
    }
}

private struct XiaomiKeyForm: View {
    let save: (Data) -> Bool
    @State private var keyText = ""
    @State private var pin = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            RVSectionHeader(title: featureText("Bluetooth-Schlüssel", "Bluetooth key"))
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                SecureField(featureText("Schlüssel (64 Zeichen)", "Key (64 characters)"), text: $keyText)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                RVDivider(inset: 0)
                SecureField(featureText("Scooter-PIN (falls der Schlüssel verschlüsselt ist)", "Scooter PIN (if the key is encrypted)"), text: $pin)
                    .keyboardType(.numberPad)
                RVDivider(inset: 0)
                Button(featureText("Auf diesem iPhone speichern", "Save on this iPhone")) { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(keyText.isEmpty)
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                Text(featureText("Der Schlüssel bleibt im Schlüsselbund dieses iPhones. Die PIN wird nicht gespeichert. Gib hier niemals dein Xiaomi-Passwort ein.",
                                 "The key stays in this iPhone's keychain. The PIN is not saved. Never enter your Xiaomi password here."))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    private func submit() {
        guard var key = XiaomiKeyInput.parse(keyText) else {
            error = featureText("Der Schlüssel muss aus 64 Zeichen (0–9, a–f) bestehen.", "The key must be 64 characters (0–9, a–f).")
            return
        }
        if !pin.isEmpty {
            guard let decrypted = XiaomiCrypto.decryptKey(key, pin: pin) else {
                error = featureText("Der Schlüssel konnte nicht entschlüsselt werden.", "The key could not be decrypted.")
                return
            }
            key = decrypted
        }
        if save(key) { keyText = ""; pin = ""; error = nil }
        else { error = featureText("Speichern fehlgeschlagen.", "Saving failed.") }
    }
}

private struct XiaomiConnectionPanel: View {
    @ObservedObject var session: XiaomiScooterSession
    let scooterKey: Data
    let removeKey: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            switch session.stage {
            case .idle:
                search(featureText("Scooter suchen", "Search for scooter"))
            case .scanning:
                XiaomiScanList(session: session, scooterKey: scooterKey)
            case .connecting:
                progress(featureText("Verbinde …", "Connecting …"))
            case .loggingIn:
                progress(featureText("Melde an …", "Signing in …"))
            case .reading, .ready:
                if session.stage == .reading { progress(featureText("Lese Werte …", "Reading values …")) }
                XiaomiValueList(values: session.values)
                HStack(spacing: RVSpacing.m) {
                    Button(featureText("Neu abfragen", "Read again")) { session.refresh() }
                        .buttonStyle(.borderedProminent).disabled(session.stage != .ready)
                    Button(featureText("Trennen", "Disconnect")) { session.stop() }
                }
                .padding(.horizontal, RVSpacing.l)
                if let updated = session.updated {
                    Text(updated, style: .time).font(.caption).foregroundColor(AppColor.textSecondary)
                        .padding(.horizontal, RVSpacing.l)
                }
            case .failed:
                Text(message(session.failure)).foregroundColor(AppColor.error).padding(.horizontal, RVSpacing.l)
                search(featureText("Erneut suchen", "Search again"))
            }
            Button(featureText("Schlüssel entfernen", "Remove key"), role: .destructive, action: removeKey)
                .font(.footnote).padding(.horizontal, RVSpacing.l)
        }
    }

    private func search(_ title: String) -> some View {
        Button(title) { session.scan() }.buttonStyle(.borderedProminent).padding(.horizontal, RVSpacing.l)
    }

    private func progress(_ title: String) -> some View {
        HStack { ProgressView(); Text(title) }.padding(.horizontal, RVSpacing.l)
    }

    private func message(_ error: XiaomiScooterError?) -> String {
        switch error {
        case .bluetoothOff: return featureText("Bluetooth ist aus oder für RideVerse nicht erlaubt.", "Bluetooth is off or not allowed for RideVerse.")
        case .connection: return featureText("Verbindung fehlgeschlagen. Ist der Scooter an und Xiaomi Home getrennt?", "Connection failed. Is the scooter on and Xiaomi Home disconnected?")
        case .unsupported: return featureText("Dieses Gerät hat nicht die erwarteten Kanäle.", "This device does not have the expected channels.")
        case .handshake: return featureText("Die Anmeldung ist nicht wie erwartet abgelaufen.", "Sign-in did not proceed as expected.")
        case .rejected: return featureText("Der Scooter hat den Schlüssel abgelehnt.", "The scooter rejected the key.")
        case .noAnswer: return featureText("Angemeldet, aber keine Antwort auf die Abfrage.", "Signed in, but no answer to the request.")
        case .disconnected, .none: return featureText("Die Verbindung wurde getrennt.", "The connection was lost.")
        }
    }
}

private struct XiaomiScanList: View {
    @ObservedObject var session: XiaomiScooterSession
    let scooterKey: Data

    /// Xiaomi zuerst, dann benannte Geräte; nach Name statt Signal, damit die Zeilen nicht springen.
    private var sorted: [XiaomiScooterCandidate] {
        session.candidates.sorted { a, b in
            if a.isXiaomi != b.isXiaomi { return a.isXiaomi }
            if (a.name == nil) != (b.name == nil) { return a.name != nil }
            return (a.name ?? a.id.uuidString) < (b.name ?? b.id.uuidString)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            RVSectionHeader(title: featureText("Bluetooth-Geräte in der Nähe", "Nearby Bluetooth devices"))
            if session.candidates.isEmpty { ProgressView().padding(.horizontal, RVSpacing.l) }
            ForEach(sorted) { device in
                Button { session.connect(device.id, scooterKey: scooterKey) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(device.name ?? featureText("Unbenanntes Gerät", "Unnamed device"))
                            if device.isXiaomi { Text("Xiaomi").font(.caption).foregroundColor(AppColor.accent) }
                            if let product = device.productId {
                                Text(String(format: "ID 0x%04X", product)).font(.caption).foregroundColor(AppColor.textSecondary)
                            }
                        }
                        Spacer()
                        Text("\(device.signal) dBm").font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                }
                .buttonStyle(.plain)
                RVDivider(inset: RVSpacing.l)
            }
            Button(featureText("Suche beenden", "Stop search")) { session.stop() }.padding(.horizontal, RVSpacing.l)
        }
    }
}

private struct XiaomiValueList: View {
    let values: [XiaomiProperty: Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(XiaomiProperty.Group.allCases, id: \.self) { group in
                RVSectionHeader(title: title(group))
                ForEach(XiaomiProperty.allCases.filter { $0.group == group }) { property in
                    HStack {
                        Text(title(property))
                        Spacer()
                        Text(text(property)).foregroundColor(AppColor.textSecondary).monospacedDigit()
                    }
                    .font(.subheadline)
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                    RVDivider(inset: RVSpacing.l)
                }
            }
        }
    }

    private func text(_ property: XiaomiProperty) -> String {
        guard let value = values[property] else { return "–" }
        if property.isFlag { return value == 1 ? featureText("Ja", "Yes") : featureText("Nein", "No") }
        let number = value.formatted(.number.precision(.fractionLength(property.decimals)))
        return property.unit.isEmpty ? number : "\(number) \(property.unit)"
    }

    private func title(_ group: XiaomiProperty.Group) -> String {
        switch group {
        case .battery: return featureText("Akku", "Battery")
        case .ride: return featureText("Fahrt", "Ride")
        case .vehicle: return "Scooter"
        }
    }

    private func title(_ property: XiaomiProperty) -> String {
        switch property {
        case .battery: return featureText("Ladestand", "Charge")
        case .range: return featureText("Restreichweite", "Remaining range")
        case .charging: return featureText("Lädt", "Charging")
        case .health: return featureText("Akkuzustand", "Battery health")
        case .cycles: return featureText("Ladezyklen", "Charge cycles")
        case .batteryTemperature: return featureText("Akkutemperatur", "Battery temperature")
        case .totalDistance: return featureText("Gesamtkilometer", "Total distance")
        case .tripDistance: return featureText("Tageskilometer", "Trip distance")
        case .ridingTime: return featureText("Fahrzeit", "Riding time")
        case .averageSpeed: return featureText("Durchschnittstempo", "Average speed")
        case .highestSpeed: return featureText("Höchsttempo", "Top speed")
        case .scooterTemperature: return featureText("Scooter-Temperatur", "Scooter temperature")
        case .fault: return featureText("Fehlercode", "Fault code")
        }
    }
}

private struct XiaomiLogPanel: View {
    let lines: [String]
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Button(featureText("Technisches Protokoll", "Technical log")) { open.toggle() }
            if open {
                Button(featureText("Kopieren", "Copy")) { UIPasteboard.general.string = lines.joined(separator: "\n") }
                Text(lines.joined(separator: "\n")).font(.caption.monospaced())
                    .foregroundColor(AppColor.textSecondary).textSelection(.enabled)
            }
        }
        .padding(.horizontal, RVSpacing.l)
    }
}
