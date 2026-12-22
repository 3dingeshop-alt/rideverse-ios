import SwiftUI

/// Einmalige Einführung „Storys sind jetzt im Postfach“: die App ist abgedunkelt und gesperrt, nur die
/// Story-Reihe bleibt hell. Weiter führt durch drei Schritte; eine Story muss niemand erstellen.
struct StoryIntroOverlay: View {
    let done: () -> Void
    @ObservedObject private var stories = StorySeenStore.shared
    @State private var step = 0

    /// 23.12.2026 00:00 UTC; später angelegte Konten sehen die Einführung nicht.
    static let movedAtEpochMillis: Int64 = 1_797_984_000_000
    static func key(_ uid: String) -> String { "rideverse.storyIntro.\(uid)" }

    private var steps: [(title: String, text: String)] {[
        (featureText("Die Storys sind umgezogen", "Stories have moved"),
         featureText("Du findest sie jetzt oben in deinem Postfach.", "You now find them at the top of your inbox.")),
        (featureText("Deine Story", "Your story"),
         featureText("Über „Deine Story“ teilst du ein Bild für 24 Stunden. Du musst nichts erstellen.", "Use “Your story” to share a picture for 24 hours. You do not have to create one.")),
        (featureText("Neue Storys erkennen", "Spot new stories"),
         featureText("Gibt es eine neue Story, steht am Nachrichten-Knopf eine Zahl. Es kommt keine Mitteilung.", "When there is a new story, the message button shows a number. No notification is sent.")),
    ]}

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let hole = stories.rowFrame.offsetBy(dx: -origin.x, dy: -origin.y)
            ZStack(alignment: .bottom) {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.78)
                    if stories.rowFrame.height > 0 {
                        RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous)
                            .frame(width: hole.width, height: hole.height)
                            .offset(x: hole.minX, y: hole.minY)
                            .blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
                .contentShape(Rectangle())
                .onTapGesture {}
                card.padding(RVSpacing.l).padding(.bottom, RVSpacing.xxl)
            }
        }
        .ignoresSafeArea()
        .accessibilityAddTraits(.isModal)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            Text("\(step + 1) / \(steps.count)").font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            Text(steps[step].title).font(.title3.bold()).foregroundColor(AppColor.textPrimary)
            Text(steps[step].text).font(.body).foregroundColor(AppColor.textSecondary)
            Button {
                if step + 1 < steps.count { withAnimation { step += 1 } } else { done() }
            } label: {
                Text(step + 1 < steps.count ? featureText("Weiter", "Next") : featureText("Verstanden", "Got it"))
            }.buttonStyle(SafetyPrimaryStyle())
        }
        .padding(RVSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
    }
}
