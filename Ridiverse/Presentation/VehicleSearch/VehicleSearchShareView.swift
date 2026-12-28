import SwiftUI
import UIKit

/// „Teilen & drucken“: Auswahl, was auf Post und Aushang steht. Kontaktdaten bleiben nur auf diesem Bildschirm.
@MainActor
struct VehicleSearchShareView: View {
    let detail: VehicleSearchDetail

    @Environment(\.dismiss) private var dismiss
    @State private var showCode = true
    @State private var showPhone = false
    @State private var showEmail = false
    @State private var phone = ""
    @State private var email = ""
    @State private var shared: SharedFile?
    @State private var toast: String?

    private struct SharedFile: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    /// Kontaktdaten nur für die eigene Suche und nur, wenn der Server das Alter bestätigt.
    private var contactPossible: Bool { detail.mine && detail.contactAllowed }

    private var content: VehicleSearchFlyerContent {
        VehicleSearchFlyerContent(
            detail: detail,
            showCode: showCode,
            phone: contactPossible && showPhone ? String(phone.trimmingCharacters(in: .whitespaces).prefix(30)) : "",
            email: contactPossible && showEmail ? String(email.trimmingCharacters(in: .whitespaces).prefix(60)) : ""
        )
    }

    private var ready: Bool { showCode || !content.phone.isEmpty || !content.email.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(featureText("QR-Code für Hinweise", "QR code for tips"), isOn: $showCode)
                    if contactPossible {
                        Toggle(featureText("Telefonnummer zeigen", "Show phone number"), isOn: $showPhone)
                        if showPhone {
                            TextField(featureText("Telefonnummer", "Phone number"), text: $phone).keyboardType(.phonePad)
                        }
                        Toggle(featureText("E-Mail zeigen", "Show email"), isOn: $showEmail)
                        if showEmail {
                            TextField(featureText("E-Mail", "Email"), text: $email)
                                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                    }
                } footer: {
                    if contactPossible {
                        Text(featureText("Deine Kontaktdaten kann jeder sehen. Zahle niemandem im Voraus Geld für einen „Hinweis“. Sie werden nicht gespeichert.",
                                         "Anyone can see your contact details. Never pay money in advance for a “tip”. They are not stored."))
                    } else if detail.mine {
                        Text(featureText("Telefonnummer und E-Mail sind für dein Konto nicht verfügbar. Hinweise kommen über den QR-Code sicher bei dir an.",
                                         "Phone number and email are not available for your account. Tips reach you safely via the QR code."))
                    }
                }
                Section {
                    Button {
                        export(VehicleSearchFlyerExport.socialPost(content))
                    } label: { Label(featureText("Als Instagram-Post teilen", "Share as Instagram post"), systemImage: "square.and.arrow.up") }
                    Button {
                        export(VehicleSearchFlyerExport.posterPDF(content))
                    } label: { Label(featureText("Zum Ausdrucken (PDF, A4)", "For printing (PDF, A4)"), systemImage: "printer") }
                } footer: {
                    Text(featureText("Ausgedruckt nur ans Schwarze Brett im Supermarkt – vorher dort fragen. Nicht an Laternen, Wände oder Autos. Nimm den Zettel wieder ab, wenn die Suche endet.",
                                     "Printed copies only on supermarket notice boards – ask there first. Not on lamp posts, walls or cars. Take the flyer down when the search ends."))
                }
                .disabled(!ready)
            }
            .navigationTitle(featureText("Teilen & drucken", "Share & print"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Fertig", "Done")) { dismiss() } }
            }
            .sheet(item: $shared) { RVShareSheet(items: [$0.url]) }
            .toast($toast, isError: true)
        }
    }

    private func export(_ url: URL?) {
        if let url { shared = SharedFile(url: url) }
        else { toast = featureText("Das Bild konnte nicht erstellt werden.", "The image could not be created.") }
    }
}
