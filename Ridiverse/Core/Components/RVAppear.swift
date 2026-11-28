import SwiftUI

/// V3: Inhalt gleitet beim ersten Anzeigen einmal sanft herein (Deckkraft 0 → 1, 12 pt von unten).
/// Spiegel zu Android `Modifier.rvAppear()` (gleiche Dauer und gleicher Weg). Nur Darstellung – das Layout ändert sich nie.
/// Bei „Bewegung reduzieren“ sofort sichtbar.
struct RVAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : RVSpacing.m)
            .onAppear {
                guard !shown else { return }
                withAnimation(.easeOut(duration: 0.32)) { shown = true }
            }
    }
}

extension View {
    func rvAppear() -> some View { modifier(RVAppear()) }
}
