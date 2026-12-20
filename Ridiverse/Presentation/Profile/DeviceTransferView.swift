import SwiftUI
import FirebaseAuth
import FirebaseFunctions

/// Handywechsel: lokale Daten (Fahrten, private Zone, Darstellung) mit einem Code auf das neue Gerät holen.
struct DeviceTransferView: View {
    @State private var code = ""
    @State private var entry = ""
    @State private var busy = false
    @State private var message: String?
    private let functions = Functions.functions(region: "europe-west3")

    private static func keys() -> [String] {
        let uid = Auth.auth().currentUser?.uid ?? "guest"
        return ["rideverse.rideLog", "rideverse.fuel", "rideverse.language", "rideverse.appearance", "rideverse.palette", "rideverse.palette.customBrand"]
            + ["lat", "lon", "radius"].map { "liveshare-\(uid)-\($0)" }
            + ["auto", "count", "average"].map { "local-rides-\(uid)-\($0)" }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Videos, Chats, Follower und Garage hängen an deinem Konto und sind nach dem Anmelden sofort da. Handy wechseln überträgt nur lokal gespeicherte Daten: Fahrten, private Zone und Darstellung.",
                                 "Videos, chats, followers and garage belong to your account. Switch phone transfers only locally stored data: rides, private zone and appearance."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                FeatureCard(title: featureText("Auf dem alten Handy", "On the old phone")) {
                    if code.isEmpty {
                        Button(featureText("Code erzeugen", "Create code")) { Task { await create() } }.buttonStyle(SafetyPrimaryStyle()).disabled(busy)
                    } else {
                        Text(code).font(.largeTitle.monospacedDigit().weight(.bold)).textSelection(.enabled)
                        Text(featureText("Gilt 10 Minuten. Gib ihn auf dem neuen Handy ein (gleiches Konto).", "Valid for 10 minutes. Enter it on the new phone (same account)."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
                FeatureCard(title: featureText("Auf dem neuen Handy", "On the new phone")) {
                    TextField(featureText("8-stelliger Code", "8-digit code"), text: $entry).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    Button(featureText("Daten holen", "Get data")) { Task { await redeem() } }.buttonStyle(SafetyPrimaryStyle()).disabled(busy || entry.count < 8)
                }
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Handy wechseln", "Switch phone")).navigationBarTitleDisplayMode(.inline)
        .toast($message)
    }

    private func create() async {
        busy = true; defer { busy = false }
        var values: [String: Any] = [:]
        for key in Self.keys() { if let value = UserDefaults.standard.object(forKey: key) { values[key] = value } }
        do {
            let data = try JSONSerialization.data(withJSONObject: values)
            let result = try await functions.httpsCallable("createDeviceTransfer").call(["payload": String(decoding: data, as: UTF8.self)])
            code = (result.data as? [String: Any])?["code"] as? String ?? ""
        } catch { message = error.localizedDescription }
    }

    private func redeem() async {
        busy = true; defer { busy = false }
        do {
            let result = try await functions.httpsCallable("redeemDeviceTransfer").call(["code": entry])
            let text = (result.data as? [String: Any])?["payload"] as? String ?? ""
            guard let values = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
            let allowed = Set(Self.keys())
            for (key, value) in values where allowed.contains(key) { UserDefaults.standard.set(value, forKey: key) }
            LiveShare.shared.restore()
            entry = ""
            message = featureText("Übertragen. Starte die App einmal neu.", "Transferred. Restart the app once.")
        } catch { message = error.localizedDescription }
    }
}
