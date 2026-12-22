import SwiftUI
import UIKit

/// Ein Einzelbild des „Top der Woche“-Videos. Die Fläche ist 360 × 640 Punkte und wird dreifach gerendert (1080 × 1920).
/// Alles hängt nur von `time` (Sekunden) ab, damit `ImageRenderer` jedes Bild gleich zeichnet.
struct WeeklyTopCard: View {
    static let size = CGSize(width: 360, height: 640)

    let time: Double
    let rank: Int
    let name: String
    let username: String
    let likes: Int
    let views: Int64
    let avatar: UIImage?
    let cover: UIImage?

    /// 0 → 1 ab `start`, weich auslaufend.
    private func ease(_ start: Double, _ length: Double = 0.7) -> Double {
        let part = min(1, max(0, (time - start) / length))
        return 1 - pow(1 - part, 3)
    }

    /// Wie `ease`, mit kurzem Überschwingen.
    private func pop(_ start: Double, _ length: Double = 0.6) -> Double {
        let part = min(1, max(0, (time - start) / length))
        let shifted = part - 1
        return 1 + 2.7 * shifted * shifted * shifted + 1.7 * shifted * shifted
    }

    private var medal: Color { rank == 1 ? AppColor.gold : rank == 3 ? AppColor.orange : AppColor.pulse }

    var body: some View {
        ZStack {
            background
            rays
            confetti
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                person
                Spacer(minLength: 0)
                place
                Spacer(minLength: 0)
                numbers
                Spacer(minLength: 0)
                footer
            }
            .padding(.vertical, 34)
            .padding(.horizontal, 24)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private var background: some View {
        ZStack {
            Color.black
            if let cover {
                Image(uiImage: cover).resizable().scaledToFill()
                    .frame(width: Self.size.width, height: Self.size.height)
                    .scaleEffect(1.05 + 0.012 * time)
                    .blur(radius: 18)
                    .opacity(0.45)
                    .clipped()
            }
            LinearGradient(colors: [AppColor.pulseDeep.opacity(0.75), Color.black.opacity(0.55), Color.black.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [AppColor.pulse.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 260)
                .opacity(ease(0.3, 1.2))
        }
    }

    private var rays: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.47)
            let length = max(size.width, size.height)
            for index in 0..<14 {
                let angle = Double(index) / 14 * 2 * Double.pi + time * 0.14
                var path = Path()
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle - 0.07)) * length, y: center.y + CGFloat(sin(angle - 0.07)) * length))
                path.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle + 0.07)) * length, y: center.y + CGFloat(sin(angle + 0.07)) * length))
                path.closeSubpath()
                context.fill(path, with: .color(Color.white.opacity(0.045)))
            }
        }
        .opacity(ease(0.5, 1))
    }

    private var confetti: some View {
        Canvas { context, size in
            guard time > 2 else { return }
            let colors: [Color] = [AppColor.pulse, AppColor.gold, Color.white, AppColor.secondary]
            let passed = CGFloat(time - 2)
            for index in 0..<70 {
                let x = random(index) * size.width + CGFloat(sin(Double(passed) * 2 + Double(index))) * 10
                let y = -20 - random(index + 70) * size.height * 0.7 + passed * (130 + random(index + 140) * 170)
                if y > size.height { continue }
                var layer = context
                layer.translateBy(x: x, y: y)
                layer.rotate(by: .radians(Double(passed) * (1 + Double(random(index + 210)) * 4)))
                layer.fill(Path(CGRect(x: -3, y: -5, width: 6, height: 10)), with: .color(colors[index % colors.count]))
            }
        }
    }

    private func random(_ index: Int) -> CGFloat {
        let value = sin(Double(index) * 12.9898 + 4.1414) * 43758.5453
        return CGFloat(value - floor(value))
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image("SplashMark").resizable().scaledToFit().frame(width: 34, height: 34)
                Text("RideVerse").font(.system(size: 22, weight: .heavy, design: .rounded)).italic()
            }
            Text(featureText("TOP DER WOCHE", "TOP OF THE WEEK"))
                .font(.system(size: 30, weight: .black)).kerning(1.5)
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(LinearGradient(colors: [Color.white, AppColor.pulse], startPoint: .top, endPoint: .bottom))
        }
        .foregroundColor(.white)
        .opacity(ease(0.1))
        .offset(y: CGFloat(1 - ease(0.1)) * -40)
    }

    private var person: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(medal.opacity(0.35), lineWidth: 14).frame(width: 150, height: 150)
                    .scaleEffect(1 + 0.03 * CGFloat(sin(time * 4)))
                Group {
                    if let avatar {
                        Image(uiImage: avatar).resizable().scaledToFill()
                    } else {
                        ZStack {
                            AppColor.pulse
                            Text(String(name.prefix(1)).uppercased()).font(.system(size: 56, weight: .black)).foregroundColor(AppColor.onBrand)
                        }
                    }
                }
                .frame(width: 134, height: 134)
                .clipShape(Circle())
                .overlay(Circle().stroke(medal, lineWidth: 5))
                if rank == 1 {
                    Image(systemName: "crown.fill").font(.system(size: 42)).foregroundColor(AppColor.gold)
                        .shadow(color: AppColor.gold.opacity(0.8), radius: 10)
                        .offset(y: -90 - CGFloat(1 - pop(1.3)) * 60)
                        .opacity(ease(1.3, 0.3))
                }
            }
            .scaleEffect(CGFloat(pop(0.6)))
            .opacity(ease(0.6, 0.3))
            VStack(spacing: 2) {
                Text(name).font(.system(size: 28, weight: .heavy)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5)
                Text("@" + username).font(.system(size: 15, weight: .semibold)).foregroundColor(Color.white.opacity(0.7)).lineLimit(1)
            }
            .opacity(ease(1.0))
            .offset(y: CGFloat(1 - ease(1.0)) * 24)
        }
    }

    private var place: some View {
        VStack(spacing: -6) {
            Text(featureText("PLATZ", "PLACE")).font(.system(size: 18, weight: .heavy)).kerning(6).foregroundColor(Color.white.opacity(0.85))
            Text("\(rank)").font(.system(size: 130, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [Color.white, medal], startPoint: .top, endPoint: .bottom))
                .shadow(color: medal.opacity(0.8), radius: 18)
        }
        .scaleEffect(CGFloat(pop(1.7)))
        .opacity(ease(1.7, 0.25))
    }

    private var numbers: some View {
        HStack(spacing: 12) {
            tile("heart.fill", AppColor.heart, value: Int64((Double(likes) * ease(2.3, 1.6)).rounded()),
                 label: featureText("Likes", "Likes"), start: 2.3)
            tile("play.fill", AppColor.pulse, value: Int64((Double(views) * ease(2.5, 1.6)).rounded()),
                 label: featureText("Aufrufe", "Views"), start: 2.5)
        }
    }

    private func tile(_ icon: String, _ color: Color, value: Int64, label: String, start: Double) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(color)
            Text("\(value)").font(.system(size: 30, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(.system(size: 12, weight: .semibold)).foregroundColor(Color.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
        .opacity(ease(start))
        .offset(y: CGFloat(1 - ease(start)) * 50)
    }

    private var footer: some View {
        Text(featureText("Die meisten Likes der letzten 7 Tage", "Most likes in the last 7 days"))
            .font(.system(size: 13, weight: .semibold)).foregroundColor(Color.white.opacity(0.75))
            .opacity(ease(3.2))
    }
}
