import SwiftUI

/// Dreipunkt-Menü je Beitrag: eigene Beiträge -> "Beitrag löschen", fremde Beiträge ->
/// "Nutzer blockieren" (Admins sehen bei fremden Beiträgen zusätzlich "Beitrag löschen").
struct ItemMenu<Label: View>: View {
    let isOwn: Bool
    let canDelete: Bool
    let onDelete: () -> Void
    let onBlock: () -> Void
    let authorName: String
    @ViewBuilder let label: () -> Label

    @State private var confirmDelete = false
    @State private var confirmBlock = false

    var body: some View {
        Menu {
            if canDelete {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    SwiftUI.Label("Beitrag löschen", systemImage: "trash")
                }
            }
            if !isOwn {
                Button {
                    confirmBlock = true
                } label: {
                    SwiftUI.Label("Nutzer blockieren", systemImage: "nosign")
                }
            }
        } label: {
            label()
        }
        .confirmationDialog("Beitrag löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: onDelete)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das kann nicht rückgängig gemacht werden.")
        }
        .confirmationDialog("@\(authorName) blockieren?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Blockieren", role: .destructive, action: onBlock)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Beiträge und Kommentare dieses Nutzers werden dir nicht mehr angezeigt. Du kannst die Blockierung auf seiner Profilseite aufheben.")
        }
    }
}
