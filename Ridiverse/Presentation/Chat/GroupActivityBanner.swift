import SwiftUI

/// Schmale Leiste über der ganzen App, solange Funk oder Gruppenfahrt außerhalb des Gruppenchats weiterlaufen:
/// Mikrofon und Standort sind nie unbemerkt an und lassen sich von überall beenden. Eingebunden in `RootView`.
struct GroupActivityBanner: View {
    @ObservedObject private var ride = GroupRideCenter.shared
    @ObservedObject private var session = GroupVoiceSession.shared
    @ObservedObject private var openChat = GroupChatPresence.shared
    @State private var showMap = false

    private var showsRide: Bool { ride.isRiding && openChat.groupId != ride.groupId }
    private var showsVoice: Bool { session.phase == .connected && openChat.groupId != session.groupId }

    var body: some View {
        VStack(spacing: 0) {
            if showsRide || showsVoice {
                HStack(spacing: RVSpacing.s) {
                    Image(systemName: showsRide ? "location.fill" : "mic.fill")
                    Text(label).font(.footnote.weight(.semibold)).lineLimit(2)
                    Spacer(minLength: RVSpacing.s)
                    if showsVoice { voiceButtons }
                    if showsRide { button(icon: "map.fill", label: featureText("Karte der Gruppenfahrt", "Group ride map")) { showMap = true } }
                }
                .foregroundColor(AppColor.onBrand)
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xs)
                .background(AppColor.pulse.ignoresSafeArea(edges: .top))
            }
        }
        .fullScreenCover(isPresented: $showMap) {
            if let id = ride.groupId { GroupRideView(groupId: id, groupName: ride.groupName) }
        }
    }

    private var label: String {
        if showsRide && showsVoice { return featureText("Gruppenfahrt und Funk laufen", "Group ride and voice chat are on") }
        if showsRide { return featureText("Gruppenfahrt läuft – Mitfahrer sehen dich", "Group ride is on – riders can see you") }
        return featureText("Funk läuft · ", "Voice chat is on · ") + session.groupName
    }

    @ViewBuilder private var voiceButtons: some View {
        // Einschalten geht im Chat oder auf der Karte (dort wird auch das Mikrofonrecht erklärt); hier nur stummschalten und beenden.
        if session.micOn { button(icon: "mic.slash.fill", label: featureText("Stummschalten", "Mute")) { Task { await session.setMicrophone(false) } } }
        button(icon: "phone.down.fill", label: featureText("Funk verlassen", "Leave voice chat")) { Task { await session.leave() } }
    }

    private func button(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.footnote.weight(.bold))
                .frame(width: 44, height: 36)
                .background(AppColor.onBrand.opacity(0.15), in: Capsule())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(label)
    }
}

/// Welcher Gruppenchat gerade offen ist (dort stehen Funk und Fahrt schon in der eigenen Leiste).
@MainActor final class GroupChatPresence: ObservableObject {
    static let shared = GroupChatPresence()
    @Published private(set) var groupId: String?
    func opened(_ id: String) { if groupId != id { groupId = id } }
    func closed(_ id: String) { if groupId == id { groupId = nil } }
}
