import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

/// Instagram-Post und A4-Aushang einer Suche. Entsteht vollständig auf dem Gerät: Telefonnummer und E-Mail
/// werden nur hier eingesetzt und nie gespeichert oder übertragen. Keine App-Werbung auf dem Zettel.
struct VehicleSearchFlyerContent {
    let detail: VehicleSearchDetail
    let showCode: Bool
    let phone: String
    let email: String

    var headline: (String, String) {
        let vehicle: String
        switch detail.summary.category {
        case "MOPED", "SIMSON": vehicle = featureText("MOPED", "MOPED")
        case "E_SCOOTER": vehicle = featureText("E-SCOOTER", "E-SCOOTER")
        case "E_BIKE", "E_MOTORCYCLE": vehicle = featureText("BIKE", "BIKE")
        case "CAR": vehicle = featureText("AUTO", "CAR")
        default: vehicle = featureText("FAHRZEUG", "VEHICLE")
        }
        return (vehicle, detail.summary.stolen ? featureText("GESTOHLEN", "STOLEN") : featureText("VERMISST", "MISSING"))
    }

    var facts: [(String, String)] {
        var result = [
            (featureText("Wann", "When"), detail.summary.lastSeenAt.formatted(date: .abbreviated, time: .shortened)),
            (featureText("Wo", "Where"), detail.summary.place)
        ]
        if !detail.details.isEmpty { result.append((featureText("Erkennbar an", "Recognisable by"), detail.details)) }
        if !detail.frameLast4.isEmpty && detail.frameLast4 != "000" { result.append((featureText("Rahmennummer", "Frame number"), "…" + detail.frameLast4)) }
        return result
    }

    var qrCode: UIImage? {
        guard showCode, !detail.shareUrl.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(detail.shareUrl.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    static var safetyLine: String {
        featureText("Niemanden selbst ansprechen. Bei Verdacht: Polizei 110.",
                                        "Do not confront anyone. If in doubt call the police: 110.")
    }
}

/// Feste Druckfarben – ein Zettel folgt nicht dem Hell-/Dunkelmodus der App.
private enum FlyerInk {
    static let dark = Color(hex: 0x0B0D12)
    static let paper = Color.white
    static let accent = Color(hex: 0xC4FF3E)
    static let muted = Color(hex: 0x5C6270)
    static let box = Color(hex: 0xF1F3F7)
    static let boxDark = Color(hex: 0x181B24)
}

private struct FlyerFacts: View {
    let facts: [(String, String)]
    let dark: Bool
    let size: CGFloat

    var body: some View {
        VStack(spacing: size * 0.4) {
            ForEach(Array(stride(from: 0, to: facts.count, by: 2)), id: \.self) { start in
                HStack(alignment: .top, spacing: size * 0.4) {
                    box(facts[start])
                    if start + 1 < facts.count { box(facts[start + 1]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    private func box(_ fact: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(fact.0.uppercased()).font(.system(size: size * 0.7, weight: .medium)).foregroundColor(dark ? FlyerInk.paper.opacity(0.6) : FlyerInk.muted)
            Text(fact.1).font(.system(size: size, weight: .bold)).foregroundColor(dark ? FlyerInk.paper : FlyerInk.dark)
                .lineLimit(3).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, size * 0.75).padding(.vertical, size * 0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(dark ? FlyerInk.boxDark : FlyerInk.box, in: RoundedRectangle(cornerRadius: size * 0.7))
    }
}

/// A4-Aushang (794 × 1123 Punkte) mit Abreißstreifen.
struct VehicleSearchPoster: View {
    let content: VehicleSearchFlyerContent

    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(featureText("BITTE HELFT MIT", "PLEASE HELP"))
                    .font(.system(size: 17, weight: .bold)).tracking(3).foregroundColor(FlyerInk.dark)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(FlyerInk.accent, in: RoundedRectangle(cornerRadius: 6))
                (Text(content.headline.0 + " ").foregroundColor(FlyerInk.paper) + Text(content.headline.1).foregroundColor(FlyerInk.accent))
                    .font(.system(size: 76, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.4)
            }
            .padding(.horizontal, 40).padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FlyerInk.dark)

            photo.frame(width: 714, height: 350).clipShape(RoundedRectangle(cornerRadius: 18))
            Text(content.detail.summary.title).font(.system(size: 38, weight: .bold)).foregroundColor(FlyerInk.dark)
                .lineLimit(1).minimumScaleFactor(0.5).frame(width: 714, alignment: .leading)
            FlyerFacts(facts: content.facts, dark: false, size: 19).frame(width: 714)
            contactBox.frame(width: 714)
            Text(VehicleSearchFlyerContent.safetyLine).font(.system(size: 15)).foregroundColor(FlyerInk.muted)
                .frame(width: 714, alignment: .leading)
            Spacer(minLength: 0)
            tearOffs
        }
        .frame(width: 794, height: 1123)
        .background(FlyerInk.paper)
        .environment(\.colorScheme, .light)
    }

    private var photo: some View {
        ZStack {
            FlyerInk.box
            if let image = content.detail.photo { Image(uiImage: image).resizable().scaledToFit() }
        }
    }

    private var contactBox: some View {
        HStack(spacing: 20) {
            if let code = content.qrCode {
                Image(uiImage: code).interpolation(.none).resizable().frame(width: 108, height: 108)
                    .padding(6).background(FlyerInk.paper, in: RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(featureText("Gesehen? Bitte melden.", "Seen it? Please tell us."))
                    .font(.system(size: 29, weight: .bold)).foregroundColor(FlyerInk.accent)
                if content.qrCode != nil {
                    Text(featureText("Code scannen – geht ohne App.", "Scan the code – no app needed.")).font(.system(size: 16)).foregroundColor(FlyerInk.paper.opacity(0.85))
                }
                if !content.phone.isEmpty { Text(content.phone).font(.system(size: 24, weight: .bold)).foregroundColor(FlyerInk.paper) }
                if !content.email.isEmpty { Text(content.email).font(.system(size: 18)).foregroundColor(FlyerInk.paper) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(FlyerInk.dark, in: RoundedRectangle(cornerRadius: 18))
    }

    private var tearOffs: some View {
        let code = content.qrCode
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                VStack(spacing: 8) {
                    if let code { Image(uiImage: code).interpolation(.none).resizable().frame(width: 58, height: 58) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(content.detail.summary.title).font(.system(size: 11, weight: .bold)).lineLimit(1)
                        if !content.phone.isEmpty { Text(content.phone).font(.system(size: 11)).lineLimit(1) }
                        else if !content.email.isEmpty { Text(content.email).font(.system(size: 9)).lineLimit(1) }
                    }
                    .foregroundColor(FlyerInk.dark)
                    .frame(width: 88, alignment: .leading)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 34, height: 88)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    if index < 6 { Rectangle().fill(FlyerInk.muted.opacity(0.4)).frame(width: 1) }
                }
            }
        }
        .frame(height: 166)
        .overlay(alignment: .top) { Rectangle().fill(FlyerInk.muted).frame(height: 1) }
    }
}

/// Instagram-Post im Hochformat (1080 × 1350).
struct VehicleSearchSocialPost: View {
    let content: VehicleSearchFlyerContent

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(featureText("BITTE TEILEN", "PLEASE SHARE"))
                .font(.system(size: 26, weight: .bold)).tracking(4).foregroundColor(FlyerInk.dark)
                .padding(.horizontal, 18).padding(.vertical, 7).background(FlyerInk.accent, in: RoundedRectangle(cornerRadius: 9))
            (Text(content.headline.0 + " ").foregroundColor(FlyerInk.paper) + Text(content.headline.1).foregroundColor(FlyerInk.accent))
                .font(.system(size: 108, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.4)
            ZStack {
                FlyerInk.boxDark
                if let image = content.detail.photo { Image(uiImage: image).resizable().scaledToFit() }
            }
            .frame(width: 968, height: 520).clipShape(RoundedRectangle(cornerRadius: 30))
            Text(content.detail.summary.title).font(.system(size: 56, weight: .bold)).foregroundColor(FlyerInk.paper)
                .lineLimit(1).minimumScaleFactor(0.5)
            FlyerFacts(facts: content.facts, dark: true, size: 28)
            Spacer(minLength: 0)
            HStack(spacing: 30) {
                if let code = content.qrCode {
                    Image(uiImage: code).interpolation(.none).resizable().frame(width: 136, height: 136)
                        .padding(7).background(FlyerInk.paper, in: RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(featureText("Gesehen? Bitte melden.", "Seen it? Please tell us.")).font(.system(size: 42, weight: .bold)).foregroundColor(FlyerInk.accent)
                    if !content.phone.isEmpty { Text(content.phone).font(.system(size: 31)).foregroundColor(FlyerInk.paper) }
                    if !content.email.isEmpty { Text(content.email).font(.system(size: 31)).foregroundColor(FlyerInk.paper) }
                }
            }
            Text(VehicleSearchFlyerContent.safetyLine).font(.system(size: 23)).foregroundColor(FlyerInk.paper.opacity(0.6))
        }
        .padding(.horizontal, 56).padding(.vertical, 40)
        .frame(width: 1080, height: 1350, alignment: .topLeading)
        .background(FlyerInk.dark)
        .environment(\.colorScheme, .dark)
    }
}

@MainActor
enum VehicleSearchFlyerExport {
    private static func render<Content: View>(_ view: Content, scale: CGFloat) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.uiImage
    }

    private static func file(_ data: Data, _ name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    static func socialPost(_ content: VehicleSearchFlyerContent) -> URL? {
        guard let data = render(VehicleSearchSocialPost(content: content), scale: 1)?.jpegData(compressionQuality: 0.92) else { return nil }
        return file(data, "Fahrzeugsuche-Post.jpg")
    }

    static func posterPDF(_ content: VehicleSearchFlyerContent) -> URL? {
        guard let image = render(VehicleSearchPoster(content: content), scale: 3) else { return nil }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 in Punkten
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            image.draw(in: page)
        }
        return file(data, "Fahrzeugsuche-Aushang.pdf")
    }
}
