import SwiftUI

/// Wortmarke über der Szene: Buchstaben steigen gestaffelt ein, danach läuft ein Lichtreflex über den
/// Schriftzug, eine feine Markenlinie zieht sich auf und die Fahrzeugzeile blendet ein. Jeder Buchstabe
/// wird einzeln gesetzt; der Markenverlauf spannt sich trotzdem über das ganze Wort.
/// Gegenstück zu `SplashWordmark.kt`.
enum SplashWordmark {
    private static let letters: [String] = "RIDEVERSE".map { String($0) }
    private static let measureBox = CGSize(width: 10_000, height: 10_000)

    static func draw(_ context: GraphicsContext, metrics m: SplashMetrics, p: CGFloat, tagline: String) {
        let reveal = SplashMath.smoothStep(SplashTimeline.wordmarkStart, SplashTimeline.wordmarkStart + 0.30, p)
        guard reveal > 0 else { return }

        // Feste Punktgröße relativ zur Fläche (skaliert bewusst nicht mit Dynamic Type – es ist ein Logo).
        let fontSize = m.base * 0.106
        let tracking = fontSize * 0.17
        let font = Font.system(size: fontSize, weight: .black)
        let resolved = letters.map { context.resolve(Text($0).font(font)) }
        let sizes = resolved.map { $0.measure(in: measureBox) }

        var rawWidth = tracking * CGFloat(letters.count - 1)
        var rawHeight: CGFloat = 0
        var offsets: [CGFloat] = []
        var cursor: CGFloat = 0
        for size in sizes {
            offsets.append(cursor)
            cursor += size.width + tracking
            rawWidth += size.width
            rawHeight = max(rawHeight, size.height)
        }
        guard rawWidth > 0 else { return }

        let scale = min(1, m.w * 0.86 / rawWidth)
        let width = rawWidth * scale
        let height = rawHeight * scale
        let left = (m.w - width) / 2
        let top = m.wordmarkCenterY - height / 2
        let lineY = top + height + m.base * 0.012

        // Markenschein hinter dem Schriftzug.
        var glow = context
        glow.blendMode = .plusLighter
        glow.opacity = Double(reveal)
        glow.translateBy(x: m.w / 2, y: m.wordmarkCenterY)
        glow.scaleBy(x: 1, y: 0.34)
        glow.splashCircle(
            0, 0, width * 0.72,
            .radialGradient(
                Gradient(colors: [AppColor.cyan.opacity(0.16), AppColor.volt.opacity(0.04), .clear]),
                center: .zero, startRadius: 0, endRadius: width * 0.72
            )
        )

        var word = context
        word.translateBy(x: left, y: top)
        word.scaleBy(x: scale, y: scale)

        // Verlauf in Wort-Koordinaten: läuft über den ganzen Schriftzug, nicht je Buchstabe.
        let brand = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [AppColor.volt, AppColor.cyan]),
            startPoint: .zero, endPoint: CGPoint(x: rawWidth, y: 0)
        )
        let rise = rawHeight * 0.28
        for index in letters.indices {
            let start = SplashTimeline.wordmarkStart + CGFloat(index) * SplashTimeline.letterStagger
            let e = SplashMath.easeOutCubic((p - start) / SplashTimeline.letterDuration)
            guard e > 0 else { continue }
            var layer = word
            layer.opacity = Double(e)
            var text = resolved[index]
            text.shading = brand
            layer.draw(text, at: CGPoint(x: offsets[index], y: (1 - e) * rise), anchor: .topLeading)
        }

        if p > SplashTimeline.sheenStart, p < SplashTimeline.sheenEnd {
            let q = (p - SplashTimeline.sheenStart) / (SplashTimeline.sheenEnd - SplashTimeline.sheenStart)
            let band = rawHeight * 0.55
            let sheenX = SplashMath.lerp(-band, rawWidth + band, SplashMath.easeInOutSine(q))
            let sheen = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [.clear, Color.white.opacity(0.92), .clear]),
                startPoint: CGPoint(x: sheenX - band, y: 0), endPoint: CGPoint(x: sheenX + band, y: band * 0.6)
            )
            for index in letters.indices {
                let local = sheenX - offsets[index]
                if local < -band || local > sizes[index].width + band { continue }
                var text = resolved[index]
                text.shading = sheen
                word.draw(text, at: CGPoint(x: offsets[index], y: 0), anchor: .topLeading)
            }
        }

        // Feine Markenlinie unter dem Schriftzug.
        let lineGrow = SplashMath.easeOutCubic((p - 0.40) / 0.20)
        if lineGrow > 0 {
            let half = width * 0.30 * lineGrow
            var hairline = Path()
            hairline.move(to: CGPoint(x: m.w / 2 - half, y: lineY))
            hairline.addLine(to: CGPoint(x: m.w / 2 + half, y: lineY))
            context.stroke(
                hairline,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: AppColor.volt, location: 0.3),
                        .init(color: AppColor.cyan, location: 0.7),
                        .init(color: .clear, location: 1),
                    ]),
                    startPoint: CGPoint(x: m.w / 2 - width * 0.30, y: lineY),
                    endPoint: CGPoint(x: m.w / 2 + width * 0.30, y: lineY)
                ),
                style: StrokeStyle(lineWidth: m.base * 0.0026, lineCap: .round)
            )
        }

        // Fahrzeugzeile.
        let taglineAlpha = SplashMath.smoothStep(SplashTimeline.taglineStart, SplashTimeline.taglineEnd, p)
        if taglineAlpha > 0 {
            let line = context.resolve(
                Text(tagline).font(.footnote.weight(.medium)).foregroundColor(AppColor.textSecondary)
            )
            let lineSize = line.measure(in: measureBox)
            guard lineSize.width > 0 else { return }
            let lineScale = min(1, m.w * 0.88 / lineSize.width)
            var layer = context
            layer.opacity = Double(taglineAlpha)
            layer.translateBy(
                x: (m.w - lineSize.width * lineScale) / 2,
                y: lineY + m.base * 0.022 + (1 - taglineAlpha) * m.base * 0.012
            )
            layer.scaleBy(x: lineScale, y: lineScale)
            layer.draw(line, at: .zero, anchor: .topLeading)
        }
    }
}
