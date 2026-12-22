import SwiftUI

/// Ton abmischen: zwei unabhängige Regler für Mikrofon bzw. Originalton und für die Musik.
struct AudioMixSheet: View {
    @Binding var micVolume: Double
    @Binding var soundVolume: Double
    let hasSound: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row(featureText("Mikrofon/Originalton", "Microphone/original audio"), icon: "mic.fill", $micVolume)
                    if hasSound { row(featureText("Musik", "Music"), icon: "music.note", $soundVolume) }
                } footer: {
                    if hasSound {
                        Text(featureText("Die Musik wird als eigene Spur dazugemischt. Hörst du sie beim Aufdrehen des Mikrofons doppelt, wurde sie über den Lautsprecher mit aufgenommen. Mit Kopfhörern passiert das nicht.",
                                         "Music is mixed in as its own track. If you hear it twice when raising the microphone, it was picked up from the speaker. That does not happen with headphones."))
                    }
                }
            }
            .tint(AppColor.accent)
            .navigationTitle(featureText("Ton", "Audio"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
        }
        .presentationDetents([.medium])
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
