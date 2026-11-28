import SwiftUI

/// Voice-Leiste unter der Kopfzeile eines Gruppenchats. Zeigt je nach Serverzustand nichts, einen Plus-Hinweis,
/// den Beitreten-Knopf oder die laufende Sitzung mit Teilnehmerliste.
struct GroupVoicePanel: View {
    @ObservedObject var voice: GroupVoiceViewModel
    let isCreator: Bool
    let gates: PlusGates?

    @State private var showUpsell = false
    @State private var showsParticipants = true

    var body: some View {
        Group {
            switch voice.availability {
            case .checking, .hidden:
                EmptyView()
            case .comingSoon:
                comingSoonRow
            case .creatorNotPlus:
                plusHint
            case .ready:
                if voice.session.phase == .connected { activeSession } else { joinRow }
            }
        }
        .sheet(isPresented: $showUpsell) { PlusUpsellSheet(reason: .groupVoice, gates: gates) }
    }

    // MARK: Hinweis (Ersteller ohne Plus)

    private var plusHint: some View {
        let content = HStack(spacing: RVSpacing.m) {
            Image(systemName: "mic.slash").foregroundColor(AppColor.textSecondary)
            Text(featureText("Voice Chat gibt es in Gruppen, deren Ersteller Plus hat.", "Voice chat is available in groups whose creator has Plus."))
                .font(.footnote)
                .foregroundColor(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            PlusBadge()
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
        return Group {
            if isCreator { Button { showUpsell = true } label: { content }.buttonStyle(.plain) } else { content }
        }
    }

    // MARK: Bald verfügbar (nur Anzeige, kein Knopf)

    private var comingSoonRow: some View {
        let text = featureText("Voice Chat – bald verfügbar", "Voice chat – coming soon")
        return HStack(spacing: RVSpacing.s) {
            Image(systemName: "mic").font(.footnote).foregroundColor(AppColor.textSecondary)
            Text(text)
                .font(.footnote)
                .foregroundColor(AppColor.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    // MARK: Beitreten

    private var joinRow: some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: "mic.fill").foregroundColor(AppColor.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(featureText("Voice Chat", "Voice chat")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text(featureText("Sprich live mit der Gruppe", "Talk live with the group")).font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: RVSpacing.s)
            Button { Task { await voice.join() } } label: {
                ZStack {
                    if voice.isJoining { ProgressView().tint(AppColor.onBrand) }
                    else { Text(featureText("Beitreten", "Join")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onBrand).lineLimit(1) }
                }
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                .frame(minWidth: 96)
                .background(AppColor.brandGradient, in: Capsule())
            }
            .buttonStyle(RVPressStyle())
            .disabled(voice.isJoining)
            .accessibilityLabel(featureText("Voice Chat beitreten", "Join voice chat"))
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }

    // MARK: Laufende Sitzung

    private var activeSession: some View {
        VStack(spacing: 0) {
            HStack(spacing: RVSpacing.m) {
                Button { withAnimation(RVMotion.fade) { showsParticipants.toggle() } } label: {
                    HStack(spacing: RVSpacing.s) {
                        Image(systemName: "waveform").foregroundColor(AppColor.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(featureText("Voice Chat", "Voice chat")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            Text(statusLine).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                        }
                        Image(systemName: showsParticipants ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                micButton
                leaveButton
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            if showsParticipants { participantList }
            Rectangle().fill(AppColor.separator).frame(height: 0.5)
        }
    }

    private var statusLine: String {
        if voice.session.reconnecting { return featureText("Verbindung wird wiederhergestellt …", "Reconnecting …") }
        let count = voice.session.participants.count
        return featureText("\(count) im Gespräch", "\(count) in the call")
    }

    private var micButton: some View {
        let on = voice.session.micOn
        return Button { Task { await voice.toggleMicrophone() } } label: {
            Image(systemName: on ? "mic.fill" : "mic.slash.fill")
                .foregroundColor(on ? AppColor.onBrand : AppColor.textPrimary)
                .frame(width: 40, height: 40)
                .background(on ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceElevated), in: Circle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(on ? featureText("Stummschalten", "Mute") : featureText("Mikrofon einschalten", "Unmute"))
    }

    private var leaveButton: some View {
        Button { Task { await voice.leave() } } label: {
            Image(systemName: "phone.down.fill")
                .foregroundColor(AppColor.onMedia)
                .frame(width: 40, height: 40)
                .background(AppColor.error, in: Circle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(featureText("Voice Chat verlassen", "Leave voice chat"))
    }

    private var participantList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(voice.session.participants) { participant in
                    VoiceParticipantRow(participant: participant)
                }
            }
        }
        .frame(maxHeight: RVSpacing.xxxl * 5)
    }
}

/// Eine Zeile der Teilnehmerliste: Initiale mit Sprechring, Name, Stumm-Symbol.
private struct VoiceParticipantRow: View {
    let participant: VoiceParticipant

    private var displayName: String {
        let base = participant.name.isEmpty ? featureText("Nutzer", "User") : participant.name
        return participant.isLocal ? base + " (" + featureText("Du", "You") + ")" : base
    }

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            Text(String(displayName.prefix(1)).uppercased())
                .font(.footnote.weight(.bold))
                .foregroundColor(AppColor.accent)
                .frame(width: 32, height: 32)
                .background(AppColor.accentSoft, in: Circle())
                .overlay(Circle().stroke(AppColor.success, lineWidth: participant.isSpeaking ? 2 : 0))
                .animation(RVMotion.fade, value: participant.isSpeaking)
            Text(displayName).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
            Spacer(minLength: RVSpacing.s)
            if participant.isMuted {
                Image(systemName: "mic.slash.fill").font(.caption).foregroundColor(AppColor.textSecondary)
                    .accessibilityLabel(featureText("Stumm", "Muted"))
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xs)
        .accessibilityElement(children: .combine)
    }
}
