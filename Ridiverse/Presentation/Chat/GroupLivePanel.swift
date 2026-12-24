import SwiftUI

/// Leiste unter der Kopfzeile eines Gruppenchats: „Funk“ und „Fahrt starten“ als zwei kompakte Knöpfe, darunter eine laufende
/// Gruppenfahrt und der laufende Funk. Ob etwas möglich ist, entscheidet der Server.
struct GroupLivePanel: View {
    let groupId: String
    let groupName: String
    @ObservedObject var voice: GroupVoiceViewModel
    /// Letzte Nachricht des Chats: Kündigt sie eine Fahrt an, wird der Stand neu geladen (statt ständig abzufragen).
    let lastMessage: String
    /// Schickt die Ankündigung als normale Nachricht; die anderen bekommen sie als Mitteilung.
    let announce: (String) -> Void

    @ObservedObject private var center = GroupRideCenter.shared
    @State private var ride: GroupRide?
    @State private var rideKnown = false
    @State private var busy = false
    @State private var confirmsJoin = false
    @State private var showMap = false
    @Environment(\.scenePhase) private var scenePhase

    /// Gemeinsamer Anfang der Ankündigung in beiden Sprachen.
    private static let marker = "🏁"
    private var isRiding: Bool { center.groupId == groupId }
    private var current: GroupRide? { isRiding ? center.ride : ride }

    var body: some View {
        VStack(spacing: 0) {
            if showsButtons { buttons }
            if case .limit(let reason) = voice.availability, !voice.isConnected { hint(GroupVoiceError(reason: reason).errorDescription ?? "") }
            if let current { rideRow(current) }
            if voice.isConnected { GroupVoiceSessionPanel(voice: voice) }
        }
        .task(id: groupId) { await loadRide() }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await loadRide(); await voice.load() } } }
        .onChange(of: lastMessage) { text in if text.hasPrefix(Self.marker) { Task { await loadRide() } } }
        .onChange(of: center.groupId) { id in
            guard id != groupId else { return }
            // Gerade verlassen: kurz warten, bis der Server es weiß, sonst stünde hier noch der alte Stand.
            ride = nil
            rideKnown = false
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await loadRide()
            }
        }
        .confirmationDialog(featureText("Standort mit den Mitfahrern teilen?", "Share your location with the other riders?"), isPresented: $confirmsJoin, titleVisibility: .visible) {
            Button(ride == nil ? featureText("Fahrt starten", "Start ride") : featureText("Mitfahren", "Join ride")) { Task { await join() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Nur wer mitfährt, sieht deinen genauen Standort – auch bei ausgeschaltetem Bildschirm, bis du verlässt oder die Fahrt endet (spätestens nach 6 Stunden). In deiner privaten Zone wird nichts geteilt.",
                             "Only people on this ride see your exact location – even with the screen off, until you leave or the ride ends (after 6 hours at most). Nothing is shared inside your private zone."))
        }
        .fullScreenCover(isPresented: $showMap) { GroupRideView(groupId: groupId, groupName: groupName) }
    }

    // MARK: Knöpfe

    private var showsVoiceButton: Bool {
        switch voice.availability {
        case .ready: return !voice.isConnected
        case .comingSoon: return true
        case .checking, .hidden, .limit: return false
        }
    }
    private var showsButtons: Bool { showsVoiceButton || (rideKnown && current == nil) }

    private var buttons: some View {
        HStack(spacing: RVSpacing.s) {
            if showsVoiceButton {
                let ready = voice.availability == .ready
                chip(icon: "mic.fill", title: ready ? featureText("Funk", "Voice chat") : featureText("Funk – bald", "Voice – soon"), loading: voice.isJoining) {
                    Task { await voice.join(groupName: groupName) }
                }
                .disabled(!ready || voice.isJoining)
                .opacity(ready ? 1 : 0.6)
                .accessibilityLabel(ready ? featureText("Funk beitreten", "Join voice chat") : featureText("Funk, bald verfügbar", "Voice chat, coming soon"))
            }
            if rideKnown && current == nil {
                chip(icon: "flag.checkered", title: featureText("Fahrt starten", "Start ride"), loading: busy) { confirmsJoin = true }
                    .disabled(busy)
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }

    private func chip(icon: String, title: String, loading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: RVSpacing.s) {
                if loading { ProgressView().tint(AppColor.accent) } else { Image(systemName: icon).foregroundColor(AppColor.accent) }
                Text(title).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(AppColor.surfaceRaised, in: Capsule())
        }
        .buttonStyle(RVPressStyle())
    }

    private func hint(_ text: String) -> some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: "mic.slash")
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.footnote).foregroundColor(AppColor.textSecondary)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }

    // MARK: Laufende Fahrt

    private func rideRow(_ ride: GroupRide) -> some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: "flag.checkered").foregroundColor(AppColor.success)
            VStack(alignment: .leading, spacing: 2) {
                Text(featureText("Gruppenfahrt", "Group ride")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text(names(ride)).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: RVSpacing.s)
            Button {
                if isRiding { showMap = true }
                else if ride.joined { Task { await join() } }   // schon zugestimmt, z. B. nach einem Neustart der App
                else { confirmsJoin = true }
            } label: {
                ZStack {
                    if busy { ProgressView().tint(AppColor.onBrand) }
                    else { Text(buttonTitle(ride)).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onBrand).lineLimit(1) }
                }
                .padding(.horizontal, RVSpacing.l).frame(minWidth: 96, minHeight: 40)
                .background(AppColor.brandGradient, in: Capsule())
            }
            .buttonStyle(RVPressStyle())
            .disabled(busy)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }

    private func buttonTitle(_ ride: GroupRide) -> String {
        if isRiding { return featureText("Karte", "Map") }
        return ride.joined ? featureText("Weiterfahren", "Resume") : featureText("Mitfahren", "Join")
    }

    private func names(_ ride: GroupRide) -> String {
        let shown = ride.riders.prefix(2).map(\.displayName)
        let all = (ride.joined ? [featureText("Du", "You")] : []) + shown
        let rest = ride.riderCount - all.count
        return all.joined(separator: ", ") + (rest > 0 ? " +\(rest)" : "")
    }

    private func loadRide() async {
        // Bei einem Fehler (z. B. noch nicht deployt oder kein Netz) bleibt die Fahrt ausgeblendet bzw. wie zuletzt bekannt.
        do {
            ride = try await GroupRideRepository.shared.ride(groupId: groupId)
            rideKnown = true
        } catch {}
    }

    private func join() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        guard let joined = await center.join(groupId: groupId, groupName: groupName, start: ride == nil) else { await loadRide(); return }
        if ride == nil && joined.isStarter && joined.riderCount == 1 {
            announce(Self.marker + featureText(" Gruppenfahrt gestartet – tippe oben im Chat auf „Mitfahren“.", " Group ride started – tap “Join” at the top of the chat."))
        }
        ride = joined
        showMap = true
    }
}
