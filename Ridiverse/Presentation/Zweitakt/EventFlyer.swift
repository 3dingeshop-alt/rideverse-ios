import SwiftUI

/// Vier Flyer-Designs. Der Flyer ist ein Druckstück mit festen Druckfarben, unabhängig vom App-Design.
enum FlyerDesign: String, CaseIterable, Identifiable {
    case plakat, foto, retro, klar
    var id: String { rawValue }
    var title: String {
        switch self {
        case .plakat: return featureText("Plakat", "Poster")
        case .foto: return featureText("Foto", "Photo")
        case .retro: return "Retro"
        case .klar: return featureText("Klar", "Clean")
        }
    }
}

struct FlyerContent {
    var title: String
    var date: String
    var place: String
    var note: String
    var link: String
}

/// Flyer im A-Format (600 × 848 Punkte); wird vektoriell als PDF oder als Bild ausgegeben.
struct FlyerPage: View {
    let design: FlyerDesign
    let color: Color
    let content: FlyerContent
    let photo: UIImage?
    static let size = CGSize(width: 600, height: 848)

    private let paper = Color(red: 0.96, green: 0.93, blue: 0.85)
    private let ink = Color(red: 0.08, green: 0.08, blue: 0.09)

    var body: some View {
        Group {
            switch design {
            case .plakat: poster
            case .foto: photoStyle
            case .retro: retro
            case .klar: clean
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }

    @ViewBuilder private func picture(height: CGFloat, width: CGFloat = 600) -> some View {
        if let photo {
            Image(uiImage: photo).resizable().scaledToFill().frame(width: width, height: height).clipped()
        }
    }

    private func qr(_ background: Color = .white) -> some View {
        Group {
            if let image = QRCode.image(content.link) {
                VStack(spacing: 4) {
                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 104, height: 104).padding(8).background(Color.white)
                    Text(featureText("Alle Infos", "All details")).font(.system(size: 13, weight: .bold))
                }
            }
        }
    }

    private func details(_ text: Color) -> some View {
        HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(content.date).font(.system(size: 30, weight: .heavy))
                Text(content.place).font(.system(size: 20, weight: .semibold)).lineLimit(3)
                if !content.note.isEmpty { Text(content.note).font(.system(size: 17)).lineLimit(5) }
            }
            Spacer(minLength: 0)
            qr()
        }
        .foregroundColor(text)
    }

    private var poster: some View {
        ZStack {
            color
            VStack(alignment: .leading, spacing: 20) {
                Text(content.title.uppercased()).font(.system(size: 66, weight: .black)).minimumScaleFactor(0.4).lineLimit(4)
                if photo != nil { picture(height: 330, width: 528).cornerRadius(10) }
                Spacer(minLength: 0)
                details(.white)
            }
            .foregroundColor(.white).padding(36)
        }
    }

    private var photoStyle: some View {
        ZStack(alignment: .bottom) {
            ink
            picture(height: 848)
            LinearGradient(colors: [.clear, ink.opacity(0.55), ink], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 18) {
                Rectangle().fill(color).frame(width: 110, height: 10)
                Text(content.title).font(.system(size: 54, weight: .black)).minimumScaleFactor(0.45).lineLimit(3).foregroundColor(.white)
                details(.white)
            }.padding(36)
        }
    }

    private var retro: some View {
        ZStack {
            paper
            VStack(spacing: 18) {
                HStack(spacing: 0) { ForEach(0..<3, id: \.self) { index in color.opacity(1 - Double(index) * 0.3).frame(height: 18) } }
                Text(content.title).font(.system(size: 52, weight: .heavy, design: .serif)).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.45).lineLimit(3).foregroundColor(ink).padding(.horizontal, 30)
                if photo != nil {
                    picture(height: 320, width: 500).saturation(0.75).padding(10).background(Color.white).rotationEffect(.degrees(-2))
                }
                Spacer(minLength: 0)
                details(ink).padding(.horizontal, 36)
                color.frame(height: 40)
            }.padding(.top, 30)
        }
    }

    private var clean: some View {
        ZStack {
            Color.white
            VStack(alignment: .leading, spacing: 22) {
                if photo != nil { picture(height: 390) }
                VStack(alignment: .leading, spacing: 22) {
                    Text(content.title).font(.system(size: 46, weight: .bold)).minimumScaleFactor(0.5).lineLimit(3).foregroundColor(ink)
                    color.frame(height: 4)
                    Spacer(minLength: 0)
                    details(ink)
                }.padding([.horizontal, .bottom], 36).padding(.top, photo == nil ? 50 : 0)
            }
        }
    }
}

/// Ausgabe als PDF (vektoriell) oder PNG in den temporären Ordner.
@MainActor enum FlyerExport {
    private static func url(_ ext: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("RideVerse-Flyer." + ext) }

    static func pdf(_ page: FlyerPage) -> URL? {
        let target = url("pdf")
        let renderer = ImageRenderer(content: page)
        var done = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let context = CGContext(target as CFURL, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            done = true
        }
        return done ? target : nil
    }

    static func image(_ page: FlyerPage) -> URL? {
        let renderer = ImageRenderer(content: page)
        renderer.scale = 2.5
        guard let data = renderer.uiImage?.pngData() else { return nil }
        let target = url("png")
        do { try data.write(to: target, options: .atomic); return target } catch { return nil }
    }
}
