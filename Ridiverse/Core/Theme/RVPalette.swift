import SwiftUI

/// Farbwelten: Aurora (V3-Standard), Nightfall, Sommer, Herbst, Winter, Zweitakt (Orange des Zweitaktkalenders). Gleiche Werte wie Android `RvPalettes`.
/// Die Auswahl gilt gerätelokal (`@AppStorage`) und bestimmt Markenfarbe, Verlauf, Akzenttext, die Tönung der
/// Flächen und das Leuchten im Hintergrund. Der Hintergrund selbst bleibt in allen Welten gleich (passt zur Startanimation).
enum RVPalette: String, CaseIterable, Identifiable {
    case volt, aurora, nightfall, summer, autumn, winter, zweitakt

    static let storageKey = "rideverse.palette"
    var id: String { rawValue }

    /// Aktuelle Auswahl – wird beim Auflösen dynamischer Farben gelesen.
    static var current: RVPalette {
        RVPalette(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .volt
    }

    var title: String {
        switch self {
        case .volt: return "Neon"
        case .aurora: return "Aurora"
        case .nightfall: return "Nightfall"
        case .summer: return featureText("Sommer", "Summer")
        case .autumn: return featureText("Herbst", "Autumn")
        case .winter: return "Winter"
        case .zweitakt: return "Zweitakt"
        }
    }

    var brand: UInt32 {
        switch self {
        case .volt: return 0xC6FF3D
        case .aurora: return 0x22C7A9
        case .nightfall: return 0x6F60F7
        case .summer: return 0xFF8A3D
        case .autumn: return 0xD9622B
        case .winter: return 0x56AEF2
        case .zweitakt: return 0xFF4A1C
        }
    }
    var brandDeep: UInt32 {
        switch self {
        case .volt: return 0x8FD400
        case .aurora: return 0x12A58B
        case .nightfall: return 0x5646E0
        case .summer: return 0xE86A1A
        case .autumn: return 0xB84A18
        case .winter: return 0x2F8AD4
        case .zweitakt: return 0xE03A10
        }
    }
    var brandEnd: UInt32 {
        switch self {
        case .volt: return 0x35E6E0
        case .aurora: return 0x7C6CFF
        case .nightfall: return 0x4F8CFF
        case .summer: return 0xFFC247
        case .autumn: return 0xE8A33D
        case .winter: return 0xA9DCFF
        case .zweitakt: return 0xFF7A3D
        }
    }
    var secondary: UInt32 {
        switch self {
        case .volt: return 0x35E6E0
        case .aurora: return 0x5AD1FF
        case .nightfall: return 0x3FB6FF
        case .summer: return 0x2FD4C8
        case .autumn: return 0x9BBF6A
        case .winter: return 0xC9E6FF
        case .zweitakt: return 0xFFB347
        }
    }
    /// Text/Symbole auf Markenflächen (Kontrast ≥ 4,5 : 1).
    var onBrand: UInt32 {
        switch self {
        case .volt: return 0x081200
        case .aurora: return 0x032019
        case .nightfall: return 0xFFFFFF
        case .summer: return 0x2A1200
        case .autumn: return 0x2A1000
        case .winter: return 0x04202F
        case .zweitakt: return 0x1A0A00
        }
    }
    var accentDark: UInt32 {
        switch self {
        case .volt: return 0xC6FF3D
        case .aurora: return 0x6FF0D3
        case .nightfall: return 0xA99DFF
        case .summer: return 0xFFB27A
        case .autumn: return 0xF2A56A
        case .winter: return 0x9AD4FF
        case .zweitakt: return 0xFF7A4D
        }
    }
    var accentLight: UInt32 {
        switch self {
        case .volt: return 0x3F6B00
        case .aurora: return 0x0E7F6B
        case .nightfall: return 0x5846E0
        case .summer: return 0xB24A00
        case .autumn: return 0x9A4414
        case .winter: return 0x1C6AA8
        case .zweitakt: return 0xB8330C
        }
    }
    var surfaceDark: UInt32 {
        switch self {
        case .volt: return 0x0D1117
        case .aurora: return 0x0F1519
        case .nightfall: return 0x12141C
        case .summer: return 0x0F171B
        case .autumn: return 0x17120F
        case .winter: return 0x0F151C
        case .zweitakt: return 0x151311
        }
    }
    var surfaceElevatedDark: UInt32 {
        switch self {
        case .volt: return 0x141A23
        case .aurora: return 0x172229
        case .nightfall: return 0x1B1E2A
        case .summer: return 0x17242B
        case .autumn: return 0x211A15
        case .winter: return 0x17202B
        case .zweitakt: return 0x1F1B18
        }
    }
    var surfaceRaisedDark: UInt32 {
        switch self {
        case .volt: return 0x1F2733
        case .aurora: return 0x202E36
        case .nightfall: return 0x252938
        case .summer: return 0x203139
        case .autumn: return 0x2C231C
        case .winter: return 0x212C3A
        case .zweitakt: return 0x29241F
        }
    }
    /// Vorschaufarben für die Auswahl.
    var swatches: [UInt32] {
        switch self {
        case .volt: return [0xC6FF3D, 0x35E6E0, 0x07090D]
        case .aurora: return [0x22C7A9, 0x7C6CFF, 0x0F1519]
        case .nightfall: return [0x6F60F7, 0x4F8CFF, 0x12141C]
        case .summer: return [0xFF8A3D, 0xFFC247, 0x2FD4C8]
        case .autumn: return [0xD9622B, 0xE8A33D, 0x9BBF6A]
        case .winter: return [0x56AEF2, 0xA9DCFF, 0x0F151C]
        case .zweitakt: return [0xFF4A1C, 0xFF7A3D, 0x151311]
        }
    }
}

/// Hintergrund mit zwei weichen Farbleuchten (oben links Markenfarbe, unten rechts Verlaufsende). Erst durch dieses
/// Leuchten sieht man die Transparenz der Glas-Flächen. Spiegel zu Android `rvBackdrop`.
struct RVBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            let reach = max(proxy.size.width, proxy.size.height)
            ZStack {
                AppColor.background
                RadialGradient(colors: [AppColor.pulse.opacity(0.17), .clear], center: .topLeading, startRadius: 0, endRadius: reach * 0.55)
                RadialGradient(colors: [AppColor.pulseEnd.opacity(0.15), .clear], center: .bottomTrailing, startRadius: 0, endRadius: reach * 0.6)
                // Fahrstreifen: ruhige schräge Linien am oberen Rand.
                Canvas { context, size in
                    for index in 0..<6 {
                        let x = size.width * 0.38 + CGFloat(index) * 38
                        var line = Path()
                        line.move(to: CGPoint(x: x + 90, y: 0))
                        line.addLine(to: CGPoint(x: x - 40, y: 230))
                        context.stroke(line, with: .color(AppColor.pulseEnd.opacity(0.07)), lineWidth: index % 2 == 0 ? 10 : 3)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }
}

/// Durchscheinende Glas-Fläche (echte Weichzeichnung + Tönung + feine Randlinie); Zugriff über `View.rvGlass` in `DesignSystem.swift`.
struct RVGlassModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // V3: satte Karte mit hauchfeiner Kante (klarer als Glas, keine Weichzeichnung nötig).
        content
            .background(AppColor.glass, in: shape)
            .overlay(shape.stroke(AppColor.edgeGradient, lineWidth: 1))
            .clipShape(shape)
    }
}

/// Auswahl der Farbwelt: Kacheln in Reihen zu je drei (passt auf jede Breite) mit je drei Farbpunkten; die gewählte bekommt einen Rand in der Markenfarbe.
struct RVPalettePicker: View {
    @AppStorage(RVPalette.storageKey) private var raw = RVPalette.volt.rawValue

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 3), spacing: RVSpacing.s) {
            ForEach(RVPalette.allCases) { palette in
                let selected = palette.rawValue == raw
                Button {
                    withAnimation(RVMotion.settle) { raw = palette.rawValue }
                } label: {
                    VStack(spacing: RVSpacing.s) {
                        HStack(spacing: -6) {
                            ForEach(palette.swatches, id: \.self) { hex in
                                Circle().fill(Color(hex: hex)).frame(width: 20, height: 20)
                                    .overlay(Circle().stroke(AppColor.surface, lineWidth: 1.5))
                            }
                        }
                        Text(palette.title)
                            .font(.caption.weight(selected ? .semibold : .medium))
                            .foregroundColor(selected ? AppColor.textPrimary : AppColor.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, RVSpacing.m)
                    .background(AppColor.surfaceElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous)
                            .stroke(selected ? Color(hex: palette.brand) : AppColor.glassBorder, lineWidth: selected ? 2 : 0.5)
                    )
                }
                .buttonStyle(RVPressStyle(scale: 0.95))
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(RVSpacing.m)
    }
}
