import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFunctions

/// Handywechsel: lokale Daten per Bluetooth (iPhone und Android, in jede Richtung) oder über einen Internet-Code.
struct DeviceTransferView: View {
    @State private var entry = ""
    @State private var bleCode = ""
    @State private var serverCode = ""
    @State private var status: TransferStatus?
    @State private var busy = false
    @State private var message: String?
    @State private var sender: TransferSender?
    @State private var receiver: TransferReceiver?
    /// Darstellung und Sprache werden erst auf Knopfdruck (oder beim Verlassen) angewendet, sonst verschwindet diese Seite.
    @State private var pendingLook: (() -> Void)?
    private let functions = Functions.functions(region: "europe-west3")

    private var running: Bool { status?.running ?? false }
    private var uid: String? { Auth.auth().currentUser?.uid }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Videos, Chats, Follower und Garage hängen an deinem Konto. Hier überträgst du, was nur auf dem Handy liegt: Fahrten, Fortschritt, Pflegeplan, private Zone und Einstellungen. Geht zwischen iPhone und Android, mit demselben Konto.",
                                 "Videos, chats, followers and garage belong to your account. This transfers what only lives on the phone: rides, progress, care plan, private zone and settings. Works between iPhone and Android with the same account."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                FeatureCard(title: featureText("Auf dem alten Handy", "On the old phone")) {
                    Button(featureText("Per Bluetooth senden", "Send via Bluetooth")) { send() }.buttonStyle(SafetyPrimaryStyle()).disabled(running)
                    if !bleCode.isEmpty {
                        Text(bleCode).font(.largeTitle.monospacedDigit().weight(.bold)).textSelection(.enabled)
                        Text(featureText("Gib diesen Code auf dem neuen Handy ein.", "Enter this code on the new phone."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
                FeatureCard(title: featureText("Auf dem neuen Handy", "On the new phone")) {
                    TextField(featureText("8-stelliger Code", "8-digit code"), text: $entry).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    Button(featureText("Per Bluetooth empfangen", "Receive via Bluetooth")) { receive() }
                        .buttonStyle(SafetyPrimaryStyle()).disabled(running || entry.count != 8)
                }
                if let status { statusView(status) }
                FeatureCard(title: featureText("Ohne Bluetooth, über das Internet", "Without Bluetooth, over the internet")) {
                    if serverCode.isEmpty {
                        Button(featureText("Altes Handy: Internet-Code erzeugen", "Old phone: create internet code")) { Task { await create() } }
                            .foregroundColor(AppColor.accent).disabled(busy || running)
                    } else {
                        Text(serverCode).font(.title2.monospacedDigit().weight(.bold)).textSelection(.enabled)
                        Text(featureText("Gilt 10 Minuten. Gib ihn auf dem neuen Handy ein (gleiches Konto).", "Valid for 10 minutes. Enter it on the new phone (same account)."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                    Button(featureText("Neues Handy: mit Internet-Code holen", "New phone: get with internet code")) { Task { await redeem() } }
                        .foregroundColor(AppColor.accent).disabled(busy || running || entry.count != 8)
                }
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Handy wechseln", "Switch phone")).navigationBarTitleDisplayMode(.inline)
        .toast($message)
        .onChange(of: entry) { value in
            let digits = String(value.filter { "0123456789".contains($0) }.prefix(8))
            if digits != value { entry = digits }
        }
        .onDisappear {
            stopBluetooth()
            pendingLook?()
            pendingLook = nil
        }
    }

    @ViewBuilder private func statusView(_ status: TransferStatus) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            if let progress = status.progress { ProgressView(value: min(1, max(0, progress))).tint(AppColor.accent) }
            Text(status.text).font(.footnote).foregroundColor(status.failed ? AppColor.error : AppColor.accent)
            if status.running {
                Button(featureText("Abbrechen", "Cancel")) { stopBluetooth(); self.status = nil }.foregroundColor(AppColor.accent)
            }
            if status.finished, pendingLook != nil {
                Button(featureText("Darstellung übernehmen", "Apply appearance")) {
                    let look = pendingLook
                    pendingLook = nil
                    look?()
                }.buttonStyle(SafetyPrimaryStyle())
            }
        }
    }

    private func stopBluetooth() {
        sender?.stop()
        receiver?.stop()
        sender = nil
        receiver = nil
        bleCode = ""
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func update(_ next: TransferStatus) {
        status = next
        if !next.running {
            bleCode = ""
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func failed(_ text: String) { update(TransferStatus(text: text, failed: true)) }

    private var signInText: String { featureText("Bitte melde dich an.", "Please sign in.") }

    private func send() {
        stopBluetooth()
        guard let uid else { failed(signInText); return }
        do {
            let code = TransferCrypto.newCode()
            let salt = TransferCrypto.random(TransferBle.saltSize)
            let text = try TransferMapping.export(uid: uid)
            guard let keys = TransferCrypto.derive(code: code, uid: uid, salt: salt) else {
                failed(featureText("Die Verschlüsselung ging nicht.", "Encryption failed.")); return
            }
            let sealed = try TransferCrypto.seal(keys, text: text)
            let next = TransferSender(salt: salt, keys: keys, sealed: sealed) { update($0) }
            sender = next
            bleCode = code
            UIApplication.shared.isIdleTimerDisabled = true
            next.start()
        } catch { failed(error.localizedDescription) }
    }

    private func receive() {
        stopBluetooth()
        guard let uid else { failed(signInText); return }
        let next = TransferReceiver(code: entry, uid: uid, onStatus: { update($0) }, onPayload: { payload in
            do {
                try take(payload, uid: uid)
                update(TransferStatus(text: featureText("Übertragen. Starte die App einmal neu.", "Transferred. Restart the app once."), progress: 1, finished: true))
            } catch { failed(error.localizedDescription) }
        })
        receiver = next
        UIApplication.shared.isIdleTimerDisabled = true
        next.start()
    }

    private func take(_ payload: String, uid: String) throws {
        pendingLook = try TransferMapping.apply(payload, uid: uid)
        LiveShare.shared.restore()
        entry = ""
    }

    private func create() async {
        busy = true; defer { busy = false }
        guard let uid else { message = signInText; return }
        do {
            let payload = try TransferMapping.export(uid: uid)
            let result = try await functions.httpsCallable("createDeviceTransfer").call(["payload": payload])
            serverCode = (result.data as? [String: Any])?["code"] as? String ?? ""
        } catch { message = error.localizedDescription }
    }

    private func redeem() async {
        busy = true; defer { busy = false }
        guard let uid else { message = signInText; return }
        do {
            let result = try await functions.httpsCallable("redeemDeviceTransfer").call(["code": entry])
            try take((result.data as? [String: Any])?["payload"] as? String ?? "", uid: uid)
            status = TransferStatus(text: featureText("Übertragen. Starte die App einmal neu.", "Transferred. Restart the app once."), finished: true)
        } catch { message = error.localizedDescription }
    }
}
