import SwiftUI

/// Fortschritt seit dem Erscheinen der Szene in Sekunden.
struct Clock<Content: View>: View {
    @State private var start = Date()
    @ViewBuilder var content: (Double) -> Content
    var body: some View {
        TimelineView(.animation) { line in content(max(0, line.date.timeIntervalSince(start))) }
    }
}

/// 0 → 1 zwischen `from` und `from + length`, weich auslaufend.
func ease(_ t: Double, _ from: Double, _ length: Double = 0.45) -> Double {
    let x = min(1, max(0, (t - from) / length))
    return 1 - pow(1 - x, 3)
}

extension View {
    func rise(_ t: Double, _ at: Double, by distance: CGFloat = 34) -> some View {
        opacity(ease(t, at)).offset(y: distance * (1 - ease(t, at)))
    }
    func card() -> some View {
        padding(16).background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppColor.glassBorder))
    }
}

/// Grundgerüst jeder Funktion: große Überschrift oben, darunter das Bild dazu.
struct Stage<Content: View>: View {
    let kicker: String
    let title: String
    let t: Double
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kicker.uppercased()).font(RVType.section).foregroundColor(AppColor.accent).rise(t, 0.05)
            SlamTitle(text: title, t: t, size: 34)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
                // Die Karte schwebt: fliegt gekippt herein und wiegt sich danach leicht.
                .rotation3DEffect(.degrees(28 * (1 - ease(t, 0.1, 0.8)) + 3 * sin(t * 1.6)), axis: (x: 1, y: CGFloat(0.35 * cos(t)), z: 0), perspective: 0.55)
                .scaleEffect(0.8 + 0.2 * ease(t, 0.1, 0.7))
                .shadow(color: AppColor.glow.opacity(0.35), radius: 26, y: 14)
                .padding(.top, 14)
        }
        .padding(.horizontal, 22).padding(.top, 70).padding(.bottom, 44)
        .background(alignment: .top) {
            RadialGradient(colors: [AppColor.glow.opacity(0.35), .clear], center: .top, startRadius: 0, endRadius: 520).ignoresSafeArea()
        }
        .background { ZStack { Color.black; SpeedLines(t: t, color: AppColor.pulse) } }
    }
}

/// Getippter Text.
func typed(_ text: String, _ t: Double, from: Double, perSecond: Double = 34) -> String {
    String(text.prefix(max(0, Int((t - from) * perSecond))))
}

struct Avatar: View {
    let name: String
    var size: CGFloat = 40
    var picture: UIImage? = nil
    var body: some View {
        Circle().fill(AppColor.brandGradient).frame(width: size, height: size)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Text(String(name.prefix(1))).font(.system(size: size * 0.45, weight: .heavy)).foregroundColor(AppColor.onBrand)
                }
            }
            .clipShape(Circle())
    }
}

/// Gezeichnete Abendstraße mit Roller – steht für ein Video.
struct RideArt: View {
    let t: Double
    var blur: CGFloat = 0
    var body: some View {
        ZStack {
            Canvas { g, size in
                let w = size.width, h = size.height, horizon = h * 0.52
                g.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)), with: .linearGradient(Gradient(colors: [Color(hex: 0x1B1340), Color(hex: 0xFF7A45)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
                g.fill(Path(ellipseIn: CGRect(x: w * 0.56, y: horizon - 90, width: 110, height: 110)), with: .color(Color(hex: 0xFFD25A)))
                var hills = Path(); hills.move(to: CGPoint(x: 0, y: horizon))
                for i in 0...8 { hills.addLine(to: CGPoint(x: w * CGFloat(i) / 8, y: horizon - (i % 2 == 0 ? 20 : 66))) }
                hills.addLine(to: CGPoint(x: w, y: horizon)); g.fill(hills, with: .color(Color(hex: 0x241A36)))
                g.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)), with: .color(Color(hex: 0x14111C)))
                var road = Path()
                road.move(to: CGPoint(x: w * 0.47, y: horizon)); road.addLine(to: CGPoint(x: w * 0.53, y: horizon))
                road.addLine(to: CGPoint(x: w * 1.15, y: h)); road.addLine(to: CGPoint(x: -w * 0.15, y: h))
                g.fill(road, with: .color(Color(hex: 0x2A2733)))
                for i in 0..<7 {
                    let p = (Double(i) / 7 + t * 0.7).truncatingRemainder(dividingBy: 1)
                    let y = horizon + (h - horizon) * CGFloat(p * p)
                    g.fill(Path(CGRect(x: w / 2 - CGFloat(1 + 5 * p), y: y, width: CGFloat(2 + 10 * p), height: CGFloat(4 + 46 * p))), with: .color(.white.opacity(0.8)))
                }
            }
            .blur(radius: blur)
            Image(systemName: "scooter").font(.system(size: 130, weight: .regular)).foregroundColor(.white)
                .shadow(color: .black.opacity(0.6), radius: 12, y: 8)
                .offset(x: CGFloat(sin(t * 1.7)) * 10, y: 90 + CGFloat(sin(t * 14)) * 1.5)
        }
    }
}
