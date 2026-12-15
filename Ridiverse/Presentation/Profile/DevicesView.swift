import SwiftUI

/// Konto → „Geräte & Sitzungen“: alle Geräte, auf denen das Konto angemeldet war; ein Gerät lässt sich abmelden.
/// Das abgemeldete Gerät erfährt es beim nächsten Start der App.
struct DevicesView: View {
    @State private var devices: [DeviceSession] = []
    @State private var loading = true
    @State private var error: String?
    @State private var pending: DeviceSession?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Hier siehst du die Geräte, auf denen du angemeldet bist. Ein abgemeldetes Gerät wird beim nächsten Öffnen der App ausgeloggt.",
                                 "These are the devices you are signed in on. A signed-out device is logged out the next time it opens the app."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if loading { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
                RVGroup {
                    ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                        if index > 0 { RVDivider() }
                        HStack(spacing: RVSpacing.m) {
                            Image(systemName: device.platform == "android" ? "smartphone" : "iphone").foregroundColor(AppColor.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name + (device.isThisDevice ? " · " + featureText("dieses Gerät", "this device") : ""))
                                    .font(.subheadline).foregroundColor(AppColor.textPrimary)
                                Text(device.revoked ? featureText("Abgemeldet", "Signed out")
                                                     : featureText("Zuletzt aktiv: ", "Last active: ") + device.lastActive.formatted(date: .abbreviated, time: .shortened))
                                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                            }
                            Spacer(minLength: 0)
                            if !device.isThisDevice && !device.revoked {
                                Button(featureText("Abmelden", "Sign out")) { pending = device }
                                    .font(.footnote.weight(.semibold)).foregroundColor(AppColor.error)
                            }
                        }
                        .padding(RVSpacing.l)
                    }
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Geräte & Sitzungen", "Devices & sessions"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
        .confirmationDialog(featureText("Dieses Gerät abmelden?", "Sign out this device?"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button(featureText("Abmelden", "Sign out"), role: .destructive) {
                if let device = pending { Task { await revoke(device) } }
            }
        }
    }

    private func reload() async {
        // Dieses Gerät zuerst anmelden, damit es sicher in der Liste steht (auch wenn die Anmeldung beim Start nicht geklappt hat).
        _ = await DeviceSessions.register()
        do { devices = try await DeviceSessionRepository.load(); error = nil } catch { self.error = featureText("Die Geräte konnten nicht geladen werden.", "Could not load the devices.") + " (\(error.localizedDescription))" }
        loading = false
    }

    private func revoke(_ device: DeviceSession) async {
        do { try await DeviceSessionRepository.revoke(device.id); await reload() } catch { self.error = featureText("Das hat nicht geklappt.", "That did not work.") }
    }
}
