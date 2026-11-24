import SwiftUI

/// Zustand des Einladens: eigener Code samt Stand und das Einlösen eines fremden Codes. Entscheidungen trifft der Server.
@MainActor
final class InviteModel: ObservableObject {
    @Published private(set) var info: InviteInfo?
    @Published private(set) var busy = false
    @Published private(set) var loadFailed = false
    @Published var message: String?
    private let repository = InviteRepository.shared

    func load() async {
        loadFailed = false
        do { info = try await repository.info(deviceHash: InviteDeviceSignals.deviceHash(), cell: InviteDeviceSignals.locationCell()) }
        catch { loadFailed = true }
    }

    func redeem(_ code: String) async {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !clean.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await repository.redeem(code: clean, deviceHash: InviteDeviceSignals.deviceHash(), cell: InviteDeviceSignals.locationCell())
            message = result.plusGranted
                ? featureText("Geschafft! Du hast 24 Stunden Plus.", "Done! You have 24 hours of Plus.")
                : featureText("Code eingelöst. Du hast schon Plus, dein Freund bekommt seine 24 Stunden.", "Code redeemed. You already have Plus, your friend gets their 24 hours.")
            await load()
        } catch let error as InviteError {
            message = Self.text(for: error.reason)
        } catch {
            message = Self.text(for: nil)
        }
    }

    private static func text(for reason: String?) -> String {
        switch reason {
        case "CODE_UNKNOWN": return featureText("Diesen Code gibt es nicht.", "That code doesn't exist.")
        case "OWN_CODE": return featureText("Du kannst deinen eigenen Code nicht einlösen.", "You can't redeem your own code.")
        case "ALREADY_REDEEMED": return featureText("Du hast schon einen Einladungscode eingelöst.", "You have already redeemed an invite code.")
        case "ACCOUNT_OLD": return featureText("Einladungen gelten nur für neue Konten.", "Invites only work for new accounts.")
        case "INVITER_LIMIT": return featureText("Dieser Code wurde heute schon dreimal eingelöst. Morgen geht es weiter.", "This code was already redeemed three times today. Try again tomorrow.")
        case "SAME_DEVICE": return featureText("Einladungen auf demselben Gerät sind nicht möglich.", "Invites on the same device aren't possible.")
        case "DEVICE_USED": return featureText("Mit diesem Gerät wurde schon eine Einladung eingelöst.", "An invite was already redeemed on this device.")
        case "DEVICE_UNVERIFIED": return featureText("Das Gerät konnte nicht geprüft werden.", "The device couldn't be verified.")
        default: return featureText("Das hat gerade nicht geklappt. Bitte später erneut versuchen.", "That didn't work. Please try again later.")
        }
    }
}

/// „Freunde einladen“: eigener Code teilen, Code eines Freundes einlösen. Beide Seiten bekommen 24 Stunden Plus; pro Konto und Tag
/// höchstens drei Einladungen. Prüfungen und Vergabe macht der Server. Spiegel zu Android `InviteFriendsScreen`.
struct InviteFriendsView: View {
    /// Code aus einem Einladungs-Link (`https://cellystudio.de/rideverse/share/invite/<CODE>`); wird vorab eingetragen, eingelöst wird erst auf Tipp.
    var prefill: String? = nil
    @StateObject private var model = InviteModel()
    @State private var input = ""
    private var shareText: String {
        let code = model.info?.code ?? ""
        let link = "https://cellystudio.de/rideverse/share/invite/\(code)"
        return featureText(
            "Komm zu RideVerse! Mit meinem Link bekommen wir beide 24 Stunden Plus:\n\(link)\nOder gib den Code \(code) unter Profil ☰ → Freunde einladen ein.",
            "Join RideVerse! With my link we both get 24 hours of Plus:\n\(link)\nOr enter the code \(code) under Profile ☰ → Invite friends.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(featureText("Du und dein Freund bekommt je 24 Stunden Plus. Lädst du an einem Tag zwei Freunde ein, sind es zwei Tage. Pro Tag zählen bis zu drei Einladungen.",
                                 "You and your friend each get 24 hours of Plus. Invite two friends in a day and you get two days. Up to three invites count per day."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                if let message = model.message {
                    Text(message).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                }
                if let info = model.info {
                    RVSectionHeader(title: featureText("Dein Code", "Your code"))
                    VStack(spacing: RVSpacing.s) {
                        Text(info.code).font(.system(size: 34, weight: .bold, design: .monospaced)).foregroundColor(AppColor.textPrimary)
                            .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.s)
                        ShareLink(item: shareText) {
                            Text(featureText("Teilen", "Share")).font(.headline).foregroundColor(AppColor.onBrand)
                                .frame(maxWidth: .infinity).frame(height: 52)
                                .background(AppColor.brandGradient).clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                        }
                        Button(featureText("Code kopieren", "Copy code")) { UIPasteboard.general.string = info.code }
                            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).padding(.vertical, RVSpacing.xs)
                        Text(featureText("Heute eingeladen: \(info.usedToday) von \(info.dailyLimit) · Insgesamt: \(info.invitedTotal)", "Invited today: \(info.usedToday) of \(info.dailyLimit) · Total: \(info.invitedTotal)"))
                            .font(.footnote).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                        if let until = info.plusUntil {
                            Text(featureText("Dein Einladungs-Plus läuft bis \(until.formatted(date: .abbreviated, time: .shortened)).", "Your invite Plus runs until \(until.formatted(date: .abbreviated, time: .shortened))."))
                                .font(.footnote).foregroundColor(AppColor.accent).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, RVSpacing.l)
                    RVSectionHeader(title: featureText("Code von einem Freund?", "Got a friend's code?"))
                    if info.canRedeem {
                        VStack(spacing: RVSpacing.s) {
                            RidiverseTextField(label: LocalizedStringKey(featureText("Einladungscode", "Invite code")), text: $input, capitalization: .characters)
                                .onChange(of: input) { value in
                                    let cleaned = String(value.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12))
                                    if cleaned != value { input = cleaned }
                                }
                            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Einlösen", "Redeem")), isLoading: model.busy, isEnabled: input.count >= 6) {
                                Task { await model.redeem(input) }
                            }
                        }
                        .padding(.horizontal, RVSpacing.l)
                    } else {
                        // Das Feld bleibt sichtbar, damit klar ist, warum man hier nichts eingeben kann.
                        Text(info.redeemed ? featureText("Du hast schon einen Einladungscode eingelöst.", "You have already redeemed an invite code.")
                                           : featureText("Einladungscodes können nur neue Konten einlösen (in den ersten 14 Tagen).", "Invite codes can only be redeemed by new accounts (within the first 14 days)."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                    }
                } else {
                    Text(model.loadFailed ? featureText("Der Code konnte nicht geladen werden.", "The code couldn't be loaded.") : featureText("Einen Moment …", "One moment …"))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                    if model.loadFailed {
                        Button(featureText("Erneut versuchen", "Try again")) { Task { await model.load() } }
                            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.s)
                    }
                }
                Text(featureText(
                    "Zum Schutz vor Missbrauch prüfen wir beim Einlösen, ob zwei Konten dasselbe Gerät nutzen. Dafür sendet die App eine verschlüsselte Gerätekennung und – nur wenn du den Standort ohnehin erlaubt hast – ein auf etwa 100 m gerundetes Ortsfeld. Der Server speichert nur unlesbare Prüfwerte, keine Koordinaten. Ist der Ort gleich, zählt die Gerätekennung.",
                    "To prevent abuse we check on redeeming whether two accounts use the same device. The app sends an encrypted device ID and – only if you have already allowed location – a location field rounded to about 100 m. The server stores only unreadable check values, no coordinates. If the place matches, the device ID decides."))
                    .font(.caption).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Freunde einladen", "Invite friends"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let prefill, input.isEmpty { input = String(prefill.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12)) }
            await model.load()
        }
    }
}
