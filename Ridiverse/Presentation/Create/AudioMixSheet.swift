import SwiftUI

/// Ton abmischen: Mikrofon an/aus und Lautstärke von Mikrofon und gewähltem Sound.
struct AudioMixSheet: View {
    @Binding var micOn: Bool
    @Binding var micVolume: Double
    @Binding var soundVolume: Double
    let hasSound: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Toggle(featureText("Mikrofonton", "Microphone audio"), isOn: $micOn)
                if micOn { row(featureText("Mikrofon", "Microphone"), $micVolume) }
                if hasSound { row("Sound", $soundVolume) }
            }
            .tint(AppColor.accent)
            .navigationTitle(featureText("Ton", "Audio"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private func row(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            Text("\(title): \(Int((value.wrappedValue * 100).rounded())) %").font(.subheadline)
            Slider(value: value, in: 0...1).accessibilityLabel(title)
        }
    }
}
