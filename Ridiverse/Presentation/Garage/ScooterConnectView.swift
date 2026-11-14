import SwiftUI

/// BETA – Roller verbinden: sucht nahe Bluetooth-Geräte und zeigt nach dem Verbinden deren
/// tatsächliche Dienste/Werte. Es wird NIE etwas an den Roller geschrieben. Spiegelt
/// ScooterConnectScreen.kt (Android) – siehe dort den Hintergrund zum unsicheren Protokoll.
struct ScooterConnectView: View {
    @StateObject private var model = ScooterGattInspector()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                RVGroup {
                    Text(featureText(
                        "Experimentell: Für Xiaomi- und Ninebot-Roller gibt es kein offiziell veröffentlichtes Bluetooth-Protokoll. Diese Seite verbindet sich nur zum Testen mit deinem eigenen Roller und zeigt seine technischen Daten – es wird nichts gesendet oder verändert.",
                        "Experimental: Xiaomi and Ninebot scooters have no officially published Bluetooth protocol. This page connects to your own scooter for testing only and shows its technical data – nothing is sent or changed."
                    ))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                    .padding(RVSpacing.m)
                }

                switch model.stage {
                case .idle:
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Suche starten", "Start search"))) { model.startScan() }
                case .scanning:
                    RVSectionHeader(title: featureText("Gefundene Geräte", "Devices found"))
                    if model.devices.isEmpty {
                        HStack(spacing: 10) { ProgressView().tint(AppColor.accent); Text(featureText("Suche läuft …", "Searching …")).foregroundColor(AppColor.textSecondary) }
                            .padding(RVSpacing.m)
                    } else {
                        RVGroup {
                            ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                                if index > 0 { RVDivider() }
                                Button { model.connect(to: device.id) } label: {
                                    HStack {
                                        Text(device.name?.isEmpty == false ? device.name! : device.id.uuidString).foregroundColor(AppColor.textPrimary)
                                        Spacer()
                                        Text("\(device.rssi) dBm").font(.caption).foregroundColor(AppColor.textSecondary)
                                    }
                                    .padding(RVSpacing.m)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Button(featureText("Suche beenden", "Stop search")) { model.stopScan() }.foregroundColor(AppColor.textSecondary)
                case .connecting:
                    HStack(spacing: 10) { ProgressView().tint(AppColor.accent); Text(featureText("Verbinde …", "Connecting …")).foregroundColor(AppColor.textSecondary) }
                        .padding(RVSpacing.m)
                case .connected:
                    RVSectionHeader(title: featureText("Gefundene Dienste", "Services found"))
                    if model.characteristics.isEmpty {
                        Text(featureText("Keine Dienste gefunden.", "No services found.")).foregroundColor(AppColor.textSecondary).padding(RVSpacing.m)
                    } else {
                        RVGroup {
                            ForEach(Array(model.characteristics.enumerated()), id: \.element.id) { index, c in
                                if index > 0 { RVDivider() }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.characteristicUUID).font(.footnote).foregroundColor(AppColor.textPrimary)
                                    let caps = [c.canRead ? "R" : nil, c.canWrite ? "W" : nil, c.canNotify ? "N" : nil].compactMap { $0 }.joined(separator: "·")
                                    let value = model.lastValues[c.characteristicUUID]
                                    Text(featureText("Fähigkeiten: ", "Capabilities: ") + (caps.isEmpty ? "–" : caps) + (value.map { " · " + featureText("Letzter Wert: ", "Last value: ") + $0 } ?? ""))
                                        .font(.caption).foregroundColor(AppColor.textSecondary)
                                }
                                .padding(RVSpacing.m)
                            }
                        }
                    }
                    Button(featureText("Trennen", "Disconnect")) { model.disconnect() }.foregroundColor(AppColor.textSecondary)
                case .error:
                    Text(model.errorMessage ?? featureText("Unbekannter Fehler.", "Unknown error.")).foregroundColor(.red).padding(RVSpacing.m)
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Erneut versuchen", "Try again"))) { model.startScan() }
                }
            }
            .padding(.vertical, RVSpacing.m)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Roller verbinden (Beta)", "Connect scooter (Beta)"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.disconnect() }
    }
}
