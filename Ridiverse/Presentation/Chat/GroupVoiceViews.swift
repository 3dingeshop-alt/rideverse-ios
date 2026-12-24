import SwiftUI

/// Laufender Funk im Gruppenchat: Status, Mikrofon, Verlassen und Teilnehmerliste.
struct GroupVoiceSessionPanel: View {
    @ObservedObject var voice: GroupVoiceViewModel
    @State private var showsParticipants = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RVSpacing.m) {
                Button { withAnimation(RVMotion.fade) { showsParticipants.toggle() } } label: {
                    HStack(spacing: RVSpacing.s) {
                        Image(systemName: "waveform").foregroundColor(AppColor.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(featureText("Funk", "Voice chat")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            Text(GroupVoiceStatus.text(voice.session)).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                        }
                        Image(systemName: showsParticipants ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VoiceMicButton(voice: voice, size: 44)
                VoiceLeaveButton(voice: voice, size: 44)
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            if showsParticipants { participantList }
            Rectangle().fill(AppColor.separator).frame(height: 0.5)
        }
    }

    private var participantList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(voice.session.participants) { VoiceParticipantRow(participant: $0) }
            }
        }
        .frame(maxHeight: RVSpacing.xxxl * 5)
    }
}

@MainActor enum GroupVoiceStatus {
    static func text(_ session: GroupVoiceSession) -> String {
        if session.interrupted { return featureText("Pausiert (Anruf)", "Paused (call)") }
        if session.reconnecting { return featureText("Verbindung wird wiederhergestellt …", "Reconnecting …") }
        let count = session.participants.count
        return count <= 1 ? featureText("Warte auf andere", "Waiting for others") : featureText("\(count) im Funk", "\(count) in voice chat")
    }
}

/// Mikrofon an/aus. `size` groß wählen, wo der Knopf mit Handschuhen getroffen werden muss.
struct VoiceMicButton: View {
    @ObservedObject var voice: GroupVoiceViewModel
    let size: CGFloat

    var body: some View {
        let on = voice.session.micOn
        Button { Task { await voice.toggleMicrophone() } } label: {
            Image(systemName: on ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundColor(on ? AppColor.onBrand : AppColor.textPrimary)
                .frame(width: size, height: size)
                .background(on ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceRaised), in: Circle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(on ? featureText("Stummschalten", "Mute") : featureText("Mikrofon einschalten", "Unmute"))
    }
}

struct VoiceLeaveButton: View {
    @ObservedObject var voice: GroupVoiceViewModel
    let size: CGFloat

    var body: some View {
        Button { Task { await voice.leave() } } label: {
            Image(systemName: "phone.down.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundColor(AppColor.onMedia)
                .frame(width: size, height: size)
                .background(AppColor.error, in: Circle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(featureText("Funk verlassen", "Leave voice chat"))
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
