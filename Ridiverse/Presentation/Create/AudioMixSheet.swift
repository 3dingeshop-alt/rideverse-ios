import SwiftUI

/// Ton abmischen: unabhängige Regler für Mikrofon bzw. Originalton, für die Musik und für die eigene Stimme (Nachvertonen).
struct AudioMixSheet: View {
    @Binding var micVolume: Double
    @Binding var soundVolume: Double
    @Binding var voiceVolume: Double
    /// Mit gewähltem Sound aufgenommene Videos haben keine eigene Tonspur.
    let hasOriginal: Bool
    let hasSound: Bool
    let hasVoice: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if hasOriginal { row(featureText("Mikrofon/Originalton", "Microphone/original audio"), icon: "waveform", $micVolume) }
                    if hasSound { row(featureText("Musik", "Music"), icon: "music.note", $soundVolume) }
                    if hasVoice { row(featureText("Deine Stimme", "Your voice"), icon: "mic.fill", $voiceVolume) }
                } footer: { Text(hint) }
            }
            .tint(AppColor.accent)
            .navigationTitle(featureText("Ton", "Audio"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private var hint: String {
        if hasVoice {
            return featureText("Jede Spur hat ihre eigene Lautstärke. Damit man dich versteht, sind die anderen beim Nachvertonen leiser gestellt.",
                               "Each track has its own volume. The others are turned down for your voiceover so you can be understood.")
        }
        if hasSound {
            return featureText("Mit gewähltem Sound nimmt die Kamera ohne Mikrofon auf. Deine Stimme kannst du mit „Nachvertonen“ dazusprechen.",
                               "With a sound selected, the camera records without the microphone. Use “Voiceover” to add your voice.")
        }
        return featureText("Mit „Nachvertonen“ sprichst du nachträglich über dein Video.", "Use “Voiceover” to speak over your video afterwards.")
    }

    private func row(_ title: String, icon: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded())) %").monospacedDigit().foregroundColor(AppColor.textSecondary)
            }
            .font(.subheadline)
            Slider(value: value, in: 0...1).accessibilityLabel(title)
        }
    }
}
