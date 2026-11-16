import SwiftUI

/// Bio bearbeiten (V2): mehrzeiliges Feld mit Zeichenzähler und klaren Knöpfen – statt eines schmalen Systemdialogs mit
/// Einzeilen-Feld. Gespeichert wird über `AuthViewModel.updateBio`. Spiegel zu Android `BioEditorDialog`.
struct BioEditorSheet: View {
    @Binding var text: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    private let limit = 150

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            HStack {
                Button(featureText("Abbrechen", "Cancel")) { dismiss() }.foregroundColor(AppColor.textSecondary)
                Spacer()
                Text(featureText("Bio bearbeiten", "Edit bio")).font(.headline)
                Spacer()
                Button(featureText("Speichern", "Save")) { onSave(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                    .font(.headline).foregroundColor(AppColor.accent)
            }
            Text(featureText("Erzähl kurz etwas über dich und dein Fahrzeug. Alle sehen deine Bio auf deinem Profil.", "Tell people a bit about you and your ride. Everyone can see your bio on your profile."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(featureText("Bis 150 Zeichen", "Up to 150 characters")).foregroundColor(AppColor.textSecondary).padding(.horizontal, 5).padding(.vertical, 8)
                }
                TextEditor(text: $text).focused($focused).scrollContentBackground(.hidden)
                    .onChange(of: text) { value in if value.count > limit { text = String(value.prefix(limit)) } }
            }
            .padding(RVSpacing.s)
            .frame(minHeight: 120)
            .background(AppColor.textPrimary.opacity(0.07), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(AppColor.separator, lineWidth: 0.5))
            Text("\(text.count)/\(limit)").font(.caption).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
        .background(RVBackdrop())
        .onAppear { focused = true }
    }
}
