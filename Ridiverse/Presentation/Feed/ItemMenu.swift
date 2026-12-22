import SwiftUI

/// Dreipunkt-Menü je Beitrag: eigene Beiträge -> "Beitrag löschen", fremde Beiträge ->
/// "Nutzer blockieren" (Admins sehen bei fremden Beiträgen zusätzlich "Beitrag löschen").
struct ItemMenu<Label: View>: View {
    let isOwn: Bool
    let canDelete: Bool
    let canModerate: Bool
    let isModeratorHidden: Bool
    let onDelete: () -> Void
    let onModerate: () -> Void
    let onBlock: () -> Void
    let onReport: () -> Void
    var onMore:(()->Void)? = nil
    var onLess:(()->Void)? = nil
    /// Nur im Video-Feed für fremde Videos: Video sofort ausblenden.
    var onNotInterested: (() -> Void)? = nil
    /// Nur im Video-Pager: nach Videoende automatisch zum nächsten wischen.
    var autoAdvance: Binding<Bool>? = nil
    /// „Diesen Sound verwenden“ (#73): nur gesetzt, wenn es sich um ein Video handelt, dessen Autor die
    /// Wiederverwendung nicht ausgeschaltet hat.
    var onUseSound: (() -> Void)? = nil
    /// Nur für eigene Videos: Sound-Wiederverwendung (#73) nachträglich an-/ausschalten.
    var allowSoundReuse: Bool? = nil
    var onToggleSoundReuse: (() -> Void)? = nil
    let authorName: String
    @ViewBuilder let label: () -> Label

    @State private var confirmDelete = false
    @State private var confirmBlock = false
    @State private var confirmModeration = false

    var body: some View {
        Menu {
            if let autoAdvance {Toggle(isOn:autoAdvance){SwiftUI.Label(featureText("Automatisch weiter","Auto-scroll"),systemImage:"arrow.down.circle")}}
            if !isOwn,let onNotInterested {Button(action:onNotInterested){SwiftUI.Label(featureText("Nicht interessiert","Not interested"),systemImage:"eye.slash")}}
            if let onUseSound {Button(action:onUseSound){SwiftUI.Label(featureText("Diesen Sound verwenden","Use this sound"),systemImage:"music.note")}}
            if let onToggleSoundReuse,let allowSoundReuse {
                Button(action:onToggleSoundReuse){SwiftUI.Label(allowSoundReuse
                    ? featureText("Sound-Wiederverwendung ausschalten","Turn off sound reuse")
                    : featureText("Sound-Wiederverwendung einschalten","Turn on sound reuse"),systemImage:allowSoundReuse ? "music.note.list" : "music.note")}
            }
            if !isOwn,let onMore {Button(action:onMore){SwiftUI.Label(featureText("Mehr davon","More like this"),systemImage:"hand.thumbsup")}}
            if !isOwn,let onLess {Button(action:onLess){SwiftUI.Label(featureText("Weniger davon","Less like this"),systemImage:"hand.thumbsdown")}}

            if canDelete {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    SwiftUI.Label("Beitrag löschen", systemImage: "trash")
                }
            }
            if canModerate && !isOwn {
                Button {
                    confirmModeration = true
                } label: {
                    SwiftUI.Label(isModeratorHidden ? "Beitrag freigeben" : "Beitrag sperren", systemImage: isModeratorHidden ? "eye" : "eye.slash")
                }
            }
            if !isOwn {
                Button(role: .destructive, action: onReport) {
                    SwiftUI.Label("Beitrag melden", systemImage: "exclamationmark.bubble")
                }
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
        .confirmationDialog(isModeratorHidden ? "Beitrag freigeben?" : "Beitrag sperren?", isPresented: $confirmModeration, titleVisibility: .visible) {
            Button(isModeratorHidden ? "Freigeben" : "Sperren", role: isModeratorHidden ? nil : .destructive, action: onModerate)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(isModeratorHidden ? "Der Beitrag erscheint wieder für alle Nutzer." : "Der Beitrag wird im Feed anderer Nutzer ausgeblendet. Der Autor sieht den Sperrhinweis weiterhin.")
        }
    }
}
