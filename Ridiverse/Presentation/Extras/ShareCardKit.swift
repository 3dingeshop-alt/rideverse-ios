import SwiftUI
import UIKit

/// Gemeinsames für die Teilen-Karten: Hochformat 9:16 (1080 × 1920), immer dunkel, Akzent aus der Farbwelt.
enum ShareCard {
    static let size = CGSize(width: 360, height: 640)

    @MainActor static func render<Content: View>(_ content: Content) -> UIImage? {
        let renderer = ImageRenderer(content: content
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        return renderer.uiImage
    }

    /// Zahl in der Schreibweise der App-Sprache.
    static func decimal(_ value: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: featureText("de_DE", "en_US")), value)
    }

    static func date(_ value: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: featureText("de_DE", "en_GB"))
        formatter.dateStyle = .long
        return formatter.string(from: value)
    }
}

/// Schriftgrößen der Karte: fest, weil sie ein Bild mit fester Größe ist (wächst nicht mit der Systemschrift).
enum ShareCardType {
    static let brand = Font.system(size: 15, weight: .heavy).width(.expanded)
    static let caption = Font.system(size: 12, weight: .semibold)
    static let hero = Font.system(size: 84, weight: .heavy).width(.expanded).monospacedDigit()
    static let unit = Font.system(size: 22, weight: .bold).width(.expanded)
    static let value = Font.system(size: 20, weight: .heavy).width(.expanded).monospacedDigit()
}

/// Rahmen beider Karten: Kopf mit Markenname und Angabe rechts, unten ein Akzentbalken.
struct ShareCardFrame<Content: View>: View {
    let detail: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("RIDEVERSE").font(ShareCardType.brand).foregroundColor(AppColor.onMedia)
                Spacer()
                Text(detail).font(ShareCardType.caption).foregroundColor(AppColor.onMediaMuted)
            }
            .padding(.bottom, RVSpacing.m)
            Rectangle().fill(AppColor.onMedia.opacity(0.2)).frame(height: 1)
            content
            Rectangle().fill(AppColor.pulse).frame(width: 56, height: 5).padding(.top, RVSpacing.xl)
        }
        .padding(RVSpacing.xxl)
        .frame(width: ShareCard.size.width, height: ShareCard.size.height)
        .background(Color.black)
    }
}

/// Zeile wie auf einem Typenschild: Bezeichnung links, Wert rechts, feine Linie darunter.
struct ShareCardRow: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: RVSpacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(ShareCardType.caption).foregroundColor(AppColor.onMediaMuted)
                Spacer()
                Text(value).font(ShareCardType.value).foregroundColor(AppColor.onMedia).lineLimit(1).minimumScaleFactor(0.6)
            }
            Rectangle().fill(AppColor.onMedia.opacity(0.14)).frame(height: 1)
        }
        .padding(.top, RVSpacing.m)
    }
}

struct SharedImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Vorschau des fertigen Bildes (genau so wird es geteilt) und Knopf zum Teilen-Menü.
struct ShareCardPreview<Options: View>: View {
    let image: UIImage?
    @ViewBuilder let options: Options
    @State private var sharing: SharedImage?

    var body: some View {
        VStack(spacing: RVSpacing.m) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 1))
                    .accessibilityLabel(featureText("Vorschau der Karte", "Card preview"))
            } else {
                ProgressView().tint(AppColor.accent).frame(maxHeight: .infinity)
            }
            options
            Button { if let image { sharing = SharedImage(image: image) } } label: {
                Label(featureText("Bild teilen", "Share image"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SafetyPrimaryStyle())
            .disabled(image == nil)
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
        .sheet(item: $sharing) { RVShareSheet(items: [$0.image]) }
    }
}
