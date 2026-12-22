import SwiftUI
import Photos

/// Flyer-Designs. Der Flyer ist ein Druckstück mit festen Druckfarben, unabhängig vom App-Design.
enum FlyerDesign: String, CaseIterable, Identifiable {
    case neon, magazin, ticket, plakat, foto, retro
    var id: String { rawValue }
    var title: String {
        switch self {
        case .neon: return "Neon"
        case .magazin: return featureText("Magazin", "Magazine")
        case .ticket: return "Ticket"
        case .plakat: return featureText("Plakat", "Poster")
        case .foto: return featureText("Foto", "Photo")
        case .retro: return "Retro"
        }
    }
}

struct FlyerContent {
    var title: String
    var date: String
    var place: String
    var note: String
}

/// Hochformat 9:16 für TikTok, Reels und Stories (360 × 640 Punkte, ausgegeben mit 1080 × 1920 Pixeln).
struct FlyerPage: View {
    let design: FlyerDesign
    let color: Color
    let content: FlyerContent
    let photo: UIImage?
    static let size = CGSize(width: 360, height: 640)

    private let paper = Color(red: 0.96, green: 0.93, blue: 0.85)
    private let ink = Color(red: 0.07, green: 0.07, blue: 0.09)

    var body: some View {
        Group {
            switch design {
            case .neon: neon
            case .magazin: magazine
            case .ticket: ticket
            case .plakat: poster
            case .foto: photoStyle
            case .retro: retro
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(alignment: .bottomLeading) { sourceMark }
        .clipped()
    }

    /// Quellenangabe des Zweitaktkalenders (Wunsch des Partners 19.12.2026): klein unten links, auf jedem Design lesbar.
    private var sourceMark: some View {
        Text("zweitaktkalender.com")
            .font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(ink.opacity(0.6), in: Capsule())
            .padding(.leading, 10).padding(.bottom, 8)
    }

    /// `fit`: das ganze Bild bleibt sichtbar (Plakate werden nicht oben/unten abgeschnitten), der Rand zeigt es unscharf.
    /// Ohne `fit` füllt das Bild die Fläche (Vollbild-Designs).
    @ViewBuilder private func picture(width: CGFloat, height: CGFloat, fit: Bool = false) -> some View {
        if let photo, fit {
            ZStack {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: width, height: height).blur(radius: 18).clipped().allowsHitTesting(false)
                Image(uiImage: photo).resizable().scaledToFit().frame(width: width, height: height)
            }.frame(width: width, height: height).clipped()
        } else if let photo {
            Image(uiImage: photo).resizable().scaledToFill().frame(width: width, height: height).clipped().allowsHitTesting(false)
        } else {
            LinearGradient(colors: [color, ink], startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: width, height: height)
        }
    }

    private func headline(_ size: CGFloat, _ design: Font.Design = .default) -> some View {
        Text(content.title).font(.system(size: size, weight: .black, design: design)).minimumScaleFactor(0.4).lineLimit(4)
    }

    private func details(_ text: Color, center: Bool = false) -> some View {
        VStack(alignment: center ? .center : .leading, spacing: 6) {
            Text(content.date).font(.system(size: 22, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(2)
            Text(content.place).font(.system(size: 15, weight: .semibold)).lineLimit(3)
            if !content.note.isEmpty { Text(content.note).font(.system(size: 13)).lineLimit(5) }
        }
        .multilineTextAlignment(center ? .center : .leading)
        .foregroundColor(text)
    }

    private var neon: some View {
        ZStack {
            ink
            Circle().fill(color.opacity(0.55)).frame(width: 340, height: 340).blur(radius: 80).offset(x: -120, y: -230)
            Circle().fill(color.opacity(0.35)).frame(width: 300, height: 300).blur(radius: 90).offset(x: 140, y: 250)
            VStack(spacing: 18) {
                headline(46).multilineTextAlignment(.center).foregroundColor(.white).shadow(color: color, radius: 14)
                picture(width: 300, height: 260, fit: true).clipShape(RoundedRectangle(cornerRadius: 26))
                    .overlay(RoundedRectangle(cornerRadius: 26).stroke(color, lineWidth: 3)).shadow(color: color.opacity(0.9), radius: 18)
                details(.white, center: true)
            }.padding(28)
        }
    }

    /// Titel steht über dem Bild statt darauf: ein Plakat mit eigener Schrift wird so nicht doppelt beschriftet.
    private var magazine: some View {
        ZStack {
            ink
            VStack(alignment: .leading, spacing: 10) {
                Text(featureText("ZWEITAKT-TREFFEN", "TWO-STROKE MEET")).font(.system(size: 13, weight: .heavy)).kerning(3)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(color)
                headline(44, .serif).layoutPriority(1)
                picture(width: 308, height: 270, fit: true).clipShape(RoundedRectangle(cornerRadius: 6))
                Rectangle().fill(color).frame(width: 70, height: 6)
                details(.white)
                Spacer(minLength: 0)
            }.foregroundColor(.white).padding(26).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var ticket: some View {
        ZStack {
            color
            VStack(spacing: 0) {
                picture(width: 312, height: 250, fit: true)
                VStack(spacing: 12) {
                    headline(34).multilineTextAlignment(.center).foregroundColor(ink)
                    details(ink, center: true)
                }.padding(18).frame(width: 312, height: 250)
                Line().stroke(ink.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [8, 6])).frame(width: 280, height: 2)
                Text("ADMIT ONE  •  " + featureText("SEI DABEI", "BE THERE")).font(.system(size: 14, weight: .heavy, design: .monospaced))
                    .foregroundColor(ink).frame(width: 312, height: 58)
            }
            .background(paper)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(HStack { Circle().fill(color).frame(width: 30, height: 30); Spacer(); Circle().fill(color).frame(width: 30, height: 30) }
                .frame(width: 342).offset(y: 222))
        }
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
    }

    private var poster: some View {
        ZStack {
            color
            VStack(alignment: .leading, spacing: 16) {
                Text(content.title.uppercased()).font(.system(size: 50, weight: .black).width(.condensed)).minimumScaleFactor(0.4).lineLimit(4).foregroundColor(.white)
                picture(width: 312, height: 270, fit: true).rotationEffect(.degrees(2)).shadow(radius: 12, y: 6)
                Spacer(minLength: 0)
                details(.white)
            }.padding(24)
        }
    }

    private var photoStyle: some View {
        ZStack(alignment: .bottom) {
            ink
            picture(width: 360, height: 640)
            LinearGradient(colors: [.clear, ink.opacity(0.5), ink], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 12) {
                Rectangle().fill(color).frame(width: 70, height: 7)
                headline(40).foregroundColor(.white)
                details(.white)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
    }

    private var retro: some View {
        ZStack {
            paper
            VStack(spacing: 14) {
                VStack(spacing: 4) { ForEach(0..<3, id: \.self) { index in color.opacity(1 - Double(index) * 0.3).frame(height: 10) } }
                headline(40, .serif).multilineTextAlignment(.center).foregroundColor(ink).padding(.horizontal, 20)
                picture(width: 290, height: 260, fit: true).saturation(0.7).padding(8).background(Color.white).rotationEffect(.degrees(-3)).shadow(radius: 8, y: 4)
                Spacer(minLength: 0)
                details(ink, center: true).padding(.horizontal, 24)
                color.frame(height: 28)
            }.padding(.top, 24)
        }
    }
}

/// Speichert ein fertiges Bild direkt in der Fotos-App.
@MainActor enum PhotoSaver {
    static func render<Content: View>(_ view: Content) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage
    }

    static func save(_ image: UIImage?) async -> String {
        guard let image else { return featureText("Das Bild konnte nicht erstellt werden.", "The image could not be created.") }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return featureText("Erlaube in den Einstellungen das Speichern in Fotos.", "Allow saving to Photos in Settings.")
        }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: image) }
            return featureText("In deiner Galerie gespeichert.", "Saved to your gallery.")
        } catch { return error.localizedDescription }
    }
}
