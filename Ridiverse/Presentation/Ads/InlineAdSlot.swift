import SwiftUI
import GoogleMobileAds

/// Platz für eine kleine Anzeige am Ende einer Seite. Ohne Anzeige bleibt er leer und unsichtbar.
struct InlineAdSlot: View {
    let place: InlineAdPlace
    @EnvironmentObject private var auth: AuthViewModel
    @ObservedObject private var store = InlineAdStore.shared

    var body: some View {
        if let user = auth.currentUser {
            Group {
                if let ad = store.ad(place, for: user) { InlineAdCard(ad: ad) } else { Color.clear.frame(height: 0) }
            }
            .onAppear { store.load(place, for: user) }
        }
    }
}
