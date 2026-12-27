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

/// Anzeige mitten in einer Liste: Sie steht nur da, wenn sie beim Heranrollen schon geladen war.
/// So schiebt sie nie einen Termin unter dem Finger weg. Geladen wird vorher über `preloadsInlineAd`.
struct InlineAdListSlot: View {
    let place: InlineAdPlace
    @EnvironmentObject private var auth: AuthViewModel
    @State private var shown: GADNativeAd?

    var body: some View {
        Group {
            if let shown, let user = auth.currentUser, InlineAdStore.isOn(place, for: user) { InlineAdCard(ad: shown) } else { Color.clear.frame(height: 0) }
        }
        .onAppear { if let user = auth.currentUser { shown = InlineAdStore.shared.ad(place, for: user) } }
    }
}

extension View {
    @MainActor func preloadsInlineAd(_ place: InlineAdPlace, for user: User?) -> some View {
        onAppear { if let user { InlineAdStore.shared.load(place, for: user) } }
    }
}
