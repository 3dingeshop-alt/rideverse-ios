import SwiftUI
import UIKit

/// Farben für Texte auf Video und Foto. Die Werte werden fest ins Medium gerendert, deshalb unabhängig vom App-Theme.
enum OverlayTextColor: String, CaseIterable, Identifiable {
    case white, black, yellow, orange, red, green, blue

    var id: String { rawValue }

    var uiColor: UIColor {
        switch self {
        case .white: return .white
        case .black: return .black
        case .yellow: return .systemYellow
        case .orange: return .systemOrange
        case .red: return .systemRed
        case .green: return .systemGreen
        case .blue: return .systemBlue
        }
    }

    /// Lesbare Schriftfarbe auf einem Kasten in dieser Farbe.
    var contrast: UIColor {
        switch self {
        case .white, .yellow, .orange, .green: return .black
        case .black, .red, .blue: return .white
        }
    }

    var title: String {
        switch self {
        case .white: return featureText("Weiß", "White")
        case .black: return featureText("Schwarz", "Black")
        case .yellow: return featureText("Gelb", "Yellow")
        case .orange: return featureText("Orange", "Orange")
        case .red: return featureText("Rot", "Red")
        case .green: return featureText("Grün", "Green")
        case .blue: return featureText("Blau", "Blue")
        }
    }
}

/// Zeichnet einen Text samt Schatten oder Kasten als Bild; Video und Foto verwenden dasselbe Ergebnis.
enum TextStamp {
    static func image(_ overlay: CreateOverlay, canvasWidth: CGFloat) -> UIImage {
        let fontSize = max(8, canvasWidth * overlay.scale)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        var attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: overlay.boxed ? overlay.color.contrast : overlay.color.uiColor,
            .paragraphStyle: style
        ]
        if !overlay.boxed {
            let shadow = NSShadow()
            shadow.shadowColor = (overlay.color == .black ? UIColor.white : UIColor.black).withAlphaComponent(0.85)
            shadow.shadowBlurRadius = fontSize * 0.15
            attributes[.shadow] = shadow
        }
        let string = overlay.text as NSString
        let bounds = string.boundingRect(with: CGSize(width: canvasWidth * 0.9, height: .greatestFiniteMagnitude),
                                         options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
        let padding = fontSize * 0.3
        let size = CGSize(width: ceil(bounds.width) + padding * 2, height: ceil(bounds.height) + padding * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            if overlay.boxed {
                overlay.color.uiColor.setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: fontSize * 0.25).fill()
            }
            string.draw(with: CGRect(x: padding, y: padding, width: ceil(bounds.width), height: ceil(bounds.height)),
                        options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
        }
    }
}

/// Text, der gerade eingegeben wird; `overlayId` ist gesetzt, wenn ein vorhandener Text geändert wird.
struct TextDraft: Identifiable {
    let id = UUID()
    var overlayId: UUID?
    var text = ""
    var color = OverlayTextColor.white
    var boxed = false
}

/// Texteingabe mit Live-Vorschau, Farbwahl und Kasten.
struct TextOverlaySheet: View {
    @State var draft: TextDraft
    let onDone: (TextDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private var trimmed: String { draft.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: RVSpacing.l) {
            HStack {
                Button(featureText("Abbrechen", "Cancel")) { dismiss() }
                    .frame(minHeight: 44)
                Spacer()
                Button(featureText("Fertig", "Done")) {
                    var result = draft
                    result.text = String(trimmed.prefix(80))
                    onDone(result)
                    dismiss()
                }
                .font(.headline)
                .frame(minHeight: 44)
                .disabled(trimmed.isEmpty)
            }
            .foregroundColor(AppColor.accent)

            TextField(featureText("Dein Text", "Your text"), text: $draft.text, axis: .vertical)
                .focused($focused)
                .font(.title.weight(.heavy))
                .multilineTextAlignment(.center)
                .lineLimit(1...4)
                .foregroundColor(Color(uiColor: draft.boxed ? draft.color.contrast : draft.color.uiColor))
                .padding(RVSpacing.m)
                .background(draft.boxed ? Color(uiColor: draft.color.uiColor) : Color.gray.opacity(0.35),
                            in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))

            HStack(spacing: RVSpacing.s) {
                ForEach(OverlayTextColor.allCases) { color in
                    Button { draft.color = color; RVHaptic.light() } label: {
                        Circle().fill(Color(uiColor: color.uiColor))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(draft.color == color ? AppColor.accent : Color.gray.opacity(0.6), lineWidth: draft.color == color ? 3 : 1))
                            .frame(width: 36, height: 44)
                    }
                    .accessibilityLabel(color.title)
                }
            }
            RidiverseChip(title: featureText("Kasten", "Background"), isSelected: draft.boxed, onDark: false, large: true) {
                draft.boxed.toggle()
                RVHaptic.light()
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }
}
