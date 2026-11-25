import SwiftUI

private struct CaptionOverflowKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Beschreibung im Video-Feed (Spiegel zu Android `ExpandableCaption.kt`): eingeklappt eine Zeile
/// (Zeilenumbrüche werden zu Leerzeichen), dahinter „Mehr“. Tippen zeigt den vollständigen Text,
/// nochmal Tippen klappt ihn zu. „Mehr“ erscheint nur, wenn der ausgeklappte Text anders aussieht.
struct ExpandableCaption: View {
    let text: String

    @State private var expanded = false
    @State private var truncated = false

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var flat: String {
        trimmed.replacingOccurrences(of: "\\s*\\n+\\s*", with: "  ", options: .regularExpression)
    }
    private var expandable: Bool { truncated || flat != trimmed }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if expanded {
                chip(Text(trimmed).lineLimit(12))
            } else {
                chip(
                    Text(flat)
                        .lineLimit(1)
                        .background(
                            // Unsichtbare Vollbreite messen: ist sie größer als die sichtbare Zeile, wurde gekürzt.
                            GeometryReader { visible in
                                Text(flat).font(.subheadline).fixedSize().hidden()
                                    .background(GeometryReader { full in
                                        Color.clear.preference(key: CaptionOverflowKey.self, value: full.size.width - visible.size.width)
                                    })
                            }
                        )
                )
                .onPreferenceChange(CaptionOverflowKey.self) { truncated = $0 > 0.5 }
            }
            if expandable {
                Text(expanded ? "Weniger" : "Mehr")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.top, 3)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if expandable { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } } }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ content: some View) -> some View {
        content
            .font(.subheadline)
            .foregroundColor(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
