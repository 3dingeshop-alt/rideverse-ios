import SwiftUI
import UIKit

enum AppIconGuard {
    /// Nach dem Abmelden oder ohne Plus wieder das normale Symbol.
    @MainActor static func reset() {
        guard UIApplication.shared.alternateIconName != nil else { return }
        UIApplication.shared.setAlternateIconName(nil)
    }
}

/// App-Symbol wählen. Das Original bekommt jeder, die fünf weiteren gibt es mit Plus.
struct AppIconPickerView: View {
    let isPlus: Bool

    private struct Choice: Identifiable {
        let alternate: String?
        let preview: String
        let title: String
        var id: String { preview }
    }

    private var choices: [Choice] {
        [
            Choice(alternate: nil, preview: "IconPreview-Original", title: "Original"),
            Choice(alternate: "AppIcon-Nacht", preview: "IconPreview-Nacht", title: featureText("Nachtblau", "Midnight")),
            Choice(alternate: "AppIcon-Zweitakt", preview: "IconPreview-Zweitakt", title: "Zweitakt"),
            Choice(alternate: "AppIcon-Violett", preview: "IconPreview-Violett", title: featureText("Violett", "Violet")),
            Choice(alternate: "AppIcon-Rot", preview: "IconPreview-Rot", title: featureText("Rennrot", "Racing red")),
            Choice(alternate: "AppIcon-Chrom", preview: "IconPreview-Chrom", title: featureText("Chrom", "Chrome")),
        ]
    }

    @State private var current: String?
    @State private var showUpsell = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RVSpacing.l), count: 3), spacing: RVSpacing.xl) {
                ForEach(choices) { choice in
                    Button { select(choice) } label: {
                        VStack(spacing: RVSpacing.s) {
                            Image(choice.preview).resizable().scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous)
                                    .stroke(current == choice.alternate ? AppColor.pulse : AppColor.separator, lineWidth: current == choice.alternate ? 3 : 0.5))
                                .overlay(alignment: .topTrailing) {
                                    if choice.alternate != nil && !isPlus {
                                        Image(systemName: "lock.fill").font(.caption.weight(.bold)).foregroundColor(.white)
                                            .padding(6).background(Color.black.opacity(0.6), in: Circle()).padding(4)
                                    }
                                }
                            Text(choice.title).font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(RVSpacing.l)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("App-Symbol", "App icon"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { current = UIApplication.shared.alternateIconName }
        .sheet(isPresented: $showUpsell) { PlusUpsellSheet(reason: .general) }
        .alert(featureText("App-Symbol", "App icon"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    @MainActor private func select(_ choice: Choice) {
        if choice.alternate != nil && !isPlus { showUpsell = true; return }
        guard choice.alternate != current else { return }
        UIApplication.shared.setAlternateIconName(choice.alternate) { error in
            DispatchQueue.main.async {
                if error == nil { current = choice.alternate }
                else { message = featureText("Das Symbol konnte nicht gewechselt werden.", "The icon could not be changed.") }
            }
        }
    }
}
