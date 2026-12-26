import SwiftUI

/// Liegt in `RootView` über den Tabs. Bewusst kein `sheet`: Der SOS-Countdown ist ein Vollbild derselben Ansicht und muss
/// jederzeit darüber erscheinen können.
struct CoffeeLayer: View {
    let isAdmin: Bool
    /// Während einer Fahrt oder eines Alarms bleibt der Kaffee weg; ein ausstehendes Dankeschön kommt danach.
    let blocked: Bool

    @ObservedObject private var store = CoffeeStore.shared
    @State private var preview: CoffeeSize?

    var body: some View {
        ZStack {
            if store.isOpen && !blocked {
                CoffeeView(store: store, isAdmin: isAdmin, onPreview: { size in withAnimation(RVMotion.fade) { preview = size } })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
            }
            if let size = store.thanks, !blocked {
                CoffeeThanksView(coffee: size) {
                    withAnimation(RVMotion.fade) { store.thanks = nil }
                    store.close()
                }
                .transition(.opacity)
                .zIndex(2)
            } else if let size = preview, !blocked {
                CoffeeThanksView(coffee: size, preview: true) { withAnimation(RVMotion.fade) { preview = nil } }
                    .id(size)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(RVMotion.settle, value: store.isOpen)
        .animation(RVMotion.fade, value: store.thanks)
        .onChange(of: blocked) { now in if now { store.close(); preview = nil } }
    }
}
