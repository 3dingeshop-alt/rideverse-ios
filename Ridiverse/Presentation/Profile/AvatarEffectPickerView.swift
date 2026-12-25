import SwiftUI
import FirebaseFunctions

/// Auswahl im Profil: Animationen mit Live-Vorschau an- und ausschalten. Die Wahl gilt sofort, der Server bestätigt im Hintergrund.
struct AvatarEffectPickerView: View {
    let uid: String
    let username: String
    let avatarUrl: String?
    /// Die freien Animationen gehen immer; nur 2026/27 schaltet der Server frei.
    @State private var unlocked: [String] = AvatarEffect.allCases.filter { $0 != .newyear2627 }.map(\.rawValue)
    @State private var active = ""
    /// Zuletzt vom Server bestätigte Wahl – dahin geht es zurück, wenn das Speichern scheitert.
    @State private var confirmed = ""
    @State private var revision = 0
    @State private var pending: Task<Void, Never>?
    @State private var message: String?
    /// Besondere Animation, für die gerade nach dem Video gefragt wird.
    @State private var offered: AvatarEffect?
    @State private var watching = false
    @EnvironmentObject private var auth: AuthViewModel
    private let functions = Functions.functions(region: "europe-west3")
    private let columns = Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 3)

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                preview
                LazyVGrid(columns: columns, spacing: RVSpacing.s) {
                    tile(nil)
                    ForEach(AvatarEffect.allCases) { effect in tile(effect) }
                }
                .padding(.horizontal, RVSpacing.l)
                Text(featureText("Alle Animationen sind kostenlos. „2026 → 2027“ bekommt nur, wer zwischen dem 31.12. um 20 Uhr und dem 1.1. um 4 Uhr die App geöffnet hat.",
                                 "All animations are free. “2026 → 2027” is only for people who opened the app between 8 pm on 31 Dec and 4 am on 1 Jan."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                if EffectAdGate.isOn(for: auth.currentUser) {
                    Label(featureText("Animationen mit diesem Zeichen schaltest du mit einem kurzen Werbevideo für 7 Tage frei. Was du trägst, behältst du.",
                                      "Unlock animations with this symbol for 7 days by watching a short video ad. You keep the one you are wearing."),
                          systemImage: "play.rectangle.fill")
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                }
            }
            .padding(.vertical, RVSpacing.l)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Profil-Animation", "Profile animation")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .confirmationDialog(offered?.title ?? "", isPresented: Binding(get: { offered != nil }, set: { if !$0 { offered = nil } }),
                            titleVisibility: .visible, presenting: offered) { effect in
            Button(featureText("Werbevideo ansehen", "Watch video ad")) { Task { await watch(effect) } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(featureText("Ein kurzes Werbevideo schaltet diese Animation für 7 Tage frei.", "A short video ad unlocks this animation for 7 days."))
        }
        .overlay { if watching { ProgressView().tint(AppColor.accent) } }
        .toast($message, isError: true)
    }

    private var preview: some View {
        VStack(spacing: RVSpacing.s) {
            ZStack {
                AuthorAvatar(avatarUrl: avatarUrl, username: username, size: 120)
                if let effect = AvatarEffect(rawValue: active) { AvatarEffectView(effect: effect, size: 120) }
            }
            .frame(height: 220)
            Text(AvatarEffect(rawValue: active)?.title ?? featureText("Keine Animation", "No animation"))
                .font(RVType.section)
        }
    }

    private func tile(_ effect: AvatarEffect?) -> some View {
        let id = effect?.rawValue ?? ""
        let locked = effect != nil && !unlocked.contains(id)
        let selected = active == id
        let needsAd = !locked && EffectAdGate.needsAd(id, active: active, user: auth.currentUser)
        return Button { if needsAd { offered = effect } else { choose(id) } } label: {
            VStack(spacing: RVSpacing.xs) {
                ZStack {
                    AuthorAvatar(avatarUrl: avatarUrl, username: username, size: 52)
                        .opacity(locked ? 0.35 : 1)
                    if let effect, !locked { AvatarEffectView(effect: effect, size: 52) }
                    if locked { Image(systemName: "lock.fill").font(.title3).foregroundColor(AppColor.textPrimary) }
                }
                .frame(height: 94)
                Text(effect?.title ?? featureText("Keine", "None"))
                    .font(.caption.weight(selected ? .bold : .medium))
                    .foregroundColor(selected ? AppColor.textPrimary : AppColor.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, RVSpacing.s)
            .background(AppColor.surfaceElevated.opacity(selected ? 1 : 0.55), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(selected ? AppColor.accent : AppColor.glassBorder, lineWidth: selected ? 2 : 0.5))
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if needsAd {
                    Image(systemName: "play.rectangle.fill").font(.caption).foregroundColor(AppColor.accent).padding(RVSpacing.s)
                        .accessibilityLabel(featureText("Mit Werbevideo freischalten", "Unlock with a video ad"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
        .disabled(locked || watching)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @MainActor private func load() async {
        active = AvatarEffectStore.shared.value(uid)
        confirmed = active
        let before = revision
        do {
            let data = try await functions.httpsCallable("getAvatarEffects").call().data as? [String: Any] ?? [:]
            let server = data["unlocked"] as? [String] ?? []
            unlocked = Array(Set(unlocked).union(server))
            // Hat der Nutzer inzwischen selbst gewählt, gilt seine Wahl.
            guard before == revision, let current = data["active"] as? String else { return }
            active = current
            confirmed = current
            AvatarEffectStore.shared.set(uid, current)
        } catch { message = error.localizedDescription }
    }

    @MainActor private func watch(_ effect: AvatarEffect) async {
        guard let user = auth.currentUser, !watching else { return }
        watching = true
        defer { watching = false }
        switch await EffectAdGate.watch(for: effect.rawValue, user: user) {
        // Hat Google gerade keine Anzeige, soll niemand leer ausgehen.
        case .unlocked, .unavailable: choose(effect.rawValue)
        case .cancelled: break
        }
    }

    @MainActor private func choose(_ id: String) {
        guard id != active else { return }
        revision += 1
        let mine = revision
        withAnimation(RVMotion.settle) { active = id }
        AvatarEffectStore.shared.set(uid, id)
        RVHaptic.light()
        let previous = pending
        // Nacheinander senden, damit beim schnellen Durchprobieren die letzte Wahl auch auf dem Server die letzte ist.
        pending = Task { @MainActor in
            await previous?.value
            do {
                _ = try await functions.httpsCallable("setAvatarEffect").call(["effect": id])
                confirmed = id
            } catch {
                guard mine == revision else { return }
                active = confirmed
                AvatarEffectStore.shared.set(uid, confirmed)
                message = error.localizedDescription
            }
        }
    }
}
