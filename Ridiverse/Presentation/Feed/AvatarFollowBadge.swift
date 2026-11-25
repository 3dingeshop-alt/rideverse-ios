import SwiftUI

/// Folgen-Plus am Profilbild im Video-Feed (Spiegel zu Android `AvatarFollowBadge.kt`).
/// - Folgst du der Person noch nicht: rotes „+“ (Tippen = Folgen, serverseitig über den bestehenden Weg).
/// - Sobald du folgst: das „+“ dreht sich zu einem Haken, bleibt kurz stehen und verschwindet.
/// - Folgst du schon beim Erscheinen des Videos, wird gar nichts angezeigt.
struct AvatarFollowBadge: View {
    let following: Bool
    let action: () -> Void

    @State private var visible: Bool
    @State private var wasFollowing: Bool

    init(following: Bool, action: @escaping () -> Void) {
        self.following = following
        self.action = action
        _visible = State(initialValue: !following)
        _wasFollowing = State(initialValue: following)
    }

    var body: some View {
        Group {
            if visible {
                Button(action: action) {
                    ZStack {
                        Circle().fill(AppColor.heart)
                        Circle().stroke(Color.white, lineWidth: 1.5)
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .opacity(following ? 0 : 1)
                        // Die Drehung um 180° stellt den Haken auf den Kopf – er wird darum mitgedreht.
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .rotationEffect(.degrees(180))
                            .opacity(following ? 1 : 0)
                    }
                    .foregroundColor(.white)
                    .frame(width: 24, height: 24)
                    .rotationEffect(.degrees(following ? 180 : 0))
                    // Größere Tippfläche als das sichtbare Symbol.
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(following)
                .accessibilityLabel(Text("Folgen"))
                .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.38), value: following)
        .task(id: following) {
            if following && !wasFollowing {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.22)) { visible = false } }
            } else if !following {
                withAnimation(.easeOut(duration: 0.22)) { visible = true }
            }
            wasFollowing = following
        }
    }
}
