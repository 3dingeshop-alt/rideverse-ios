import SwiftUI

/// Farbwelten: Aurora (V3-Standard), Nightfall, Sommer, Herbst, Winter, Zweitakt (Orange des Zweitaktkalenders). Gleiche Werte wie Android `RvPalettes`.
/// Die Auswahl gilt gerätelokal (`@AppStorage`) und bestimmt Markenfarbe, Verlauf, Akzenttext, die Tönung der
/// Flächen und das Leuchten im Hintergrund. Der Hintergrund selbst bleibt in allen Welten gleich (passt zur Startanimation).
enum RVPalette: String, CaseIterable, Identifiable {
    case aurora, nightfall, summer, autumn, winter, zweitakt, neon, gold, racing, forest, lava, custom

    static let storageKey = "rideverse.palette"
    var id: String { rawValue }

    // MARK: Eigene Farbwelt (eine Wunschfarbe, alles andere wird daraus abgeleitet)
    static let customKey = "rideverse.palette.customBrand"
    static var customBrand: UInt32 {
        let saved = UserDefaults.standard.object(forKey: customKey) as? Int
        return UInt32(truncatingIfNeeded: saved ?? 0xFF4A1C)
    }
    /// Mischt zwei Farben (Anteil `amount` der zweiten).
    static func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
        func part(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * amount).rounded()) & 0xFF
        }
        return (part(16) << 16) | (part(8) << 8) | part(0)
    }
    /// Helligkeit 0…1 (für gut lesbare Schrift auf der Markenfarbe).
    static func luminance(_ hex: UInt32) -> Double {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Aktuelle Auswahl – wird beim Auflösen dynamischer Farben gelesen.
    static var current: RVPalette {
        RVPalette(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .aurora
    }

    var title: String {
        switch self {
        case .aurora: return "Aurora"
        case .nightfall: return "Nightfall"
        case .summer: return featureText("Sommer", "Summer")
        case .autumn: return featureText("Herbst", "Autumn")
        case .winter: return "Winter"
        case .zweitakt: return "Zweitakt"
        case .neon: return "Neon"
        case .gold: return "Gold"
        case .racing: return "Racing"
        case .forest: return featureText("Wald", "Forest")
        case .lava: return "Lava"
        case .custom: return featureText("Eigene", "Custom")
        }
    }

    var brand: UInt32 {
        switch self {
        case .aurora: return 0x22C7A9
        case .nightfall: return 0x6F60F7
        case .summer: return 0xFF8A3D
        case .autumn: return 0xD9622B
        case .winter: return 0x56AEF2
        case .zweitakt: return 0xFF4A1C
        case .neon: return 0xFF2EC4
        case .gold: return 0xFFC428
        case .racing: return 0xE81C2D
        case .forest: return 0x7AC85A
        case .lava: return 0xFF5A14
        case .custom: return Self.customBrand
        }
    }
    var brandDeep: UInt32 {
        switch self {
        case .aurora: return 0x12A58B
        case .nightfall: return 0x5646E0
        case .summer: return 0xE86A1A
        case .autumn: return 0xB84A18
        case .winter: return 0x2F8AD4
        case .zweitakt: return 0xE03A10
        case .neon: return 0xD9129F
        case .gold: return 0xD99E0B
        case .racing: return 0xBE0E1E
        case .forest: return 0x5BA83E
        case .lava: return 0xE04400
        case .custom: return Self.mix(Self.customBrand, 0x000000, 0.18)
        }
    }
    var brandEnd: UInt32 {
        switch self {
        case .aurora: return 0x7C6CFF
        case .nightfall: return 0x4F8CFF
        case .summer: return 0xFFC247
        case .autumn: return 0xE8A33D
        case .winter: return 0xA9DCFF
        case .zweitakt: return 0xFF7A3D
        case .neon: return 0x00C8FF
        case .gold: return 0xFFE39A
        case .racing: return 0xFF6B57
        case .forest: return 0xD6B46E
        case .lava: return 0xFF285A
        case .custom: return Self.mix(Self.customBrand, 0xFFFFFF, 0.35)
        }
    }
    var secondary: UInt32 {
        switch self {
        case .aurora: return 0x5AD1FF
        case .nightfall: return 0x3FB6FF
        case .summer: return 0x2FD4C8
        case .autumn: return 0x9BBF6A
        case .winter: return 0xC9E6FF
        case .zweitakt: return 0xFFB347
        case .neon: return 0x00E5FF
        case .gold: return 0xFFF0B4
        case .racing: return 0xFFFFFF
        case .forest: return 0xD6B46E
        case .lava: return 0xFF285A
        case .custom: return Self.mix(Self.customBrand, 0xFFFFFF, 0.55)
        }
    }
    /// Text/Symbole auf Markenflächen (Kontrast ≥ 4,5 : 1).
    var onBrand: UInt32 {
        switch self {
        case .aurora: return 0x032019
        case .nightfall: return 0xFFFFFF
        case .summer: return 0x2A1200
        case .autumn: return 0x2A1000
        case .winter: return 0x04202F
        case .zweitakt: return 0x1A0A00
        case .neon: return 0x1F0016
        case .gold: return 0x201600
        case .racing: return 0xFFFFFF
        case .forest: return 0x0C1D05
        case .lava: return 0x200800
        case .custom: return Self.luminance(Self.customBrand) > 0.45 ? 0x111111 : 0xFFFFFF
        }
    }
    var accentDark: UInt32 {
        switch self {
        case .aurora: return 0x6FF0D3
        case .nightfall: return 0xA99DFF
        case .summer: return 0xFFB27A
        case .autumn: return 0xF2A56A
        case .winter: return 0x9AD4FF
        case .zweitakt: return 0xFF7A4D
        case .neon: return 0xFF7AD9
        case .gold: return 0xFFD667
        case .racing: return 0xFF7B84
        case .forest: return 0xA5E08B
        case .lava: return 0xFF8A57
        case .custom: return Self.mix(Self.customBrand, 0xFFFFFF, 0.30)
        }
    }
    var accentLight: UInt32 {
        switch self {
        case .aurora: return 0x0E7F6B
        case .nightfall: return 0x5846E0
        case .summer: return 0xB24A00
        case .autumn: return 0x9A4414
        case .winter: return 0x1C6AA8
        case .zweitakt: return 0xB8330C
        case .neon: return 0xA8127C
        case .gold: return 0x8A6100
        case .racing: return 0xB00E1D
        case .forest: return 0x35701F
        case .lava: return 0xB23A05
        case .custom: return Self.mix(Self.customBrand, 0x000000, 0.35)
        }
    }
    var surfaceDark: UInt32 {
        switch self {
        case .aurora: return 0x0F1519
        case .nightfall: return 0x12141C
        case .summer: return 0x0F171B
        case .autumn: return 0x17120F
        case .winter: return 0x0F151C
        case .zweitakt: return 0x151311
        case .neon: return 0x130F1C
        case .gold: return 0x15120B
        case .racing: return 0x171011
        case .forest: return 0x0F1510
        case .lava: return 0x17100D
        case .custom: return 0x121417
        }
    }
    var surfaceElevatedDark: UInt32 {
        switch self {
        case .aurora: return 0x172229
        case .nightfall: return 0x1B1E2A
        case .summer: return 0x17242B
        case .autumn: return 0x211A15
        case .winter: return 0x17202B
        case .zweitakt: return 0x1F1B18
        case .neon: return 0x1D1729
        case .gold: return 0x201B10
        case .racing: return 0x221718
        case .forest: return 0x171F18
        case .lava: return 0x221813
        case .custom: return 0x1B1E22
        }
    }
    var surfaceRaisedDark: UInt32 {
        switch self {
        case .aurora: return 0x202E36
        case .nightfall: return 0x252938
        case .summer: return 0x203139
        case .autumn: return 0x2C231C
        case .winter: return 0x212C3A
        case .zweitakt: return 0x29241F
        case .neon: return 0x282038
        case .gold: return 0x2B2516
        case .racing: return 0x2E1F20
        case .forest: return 0x202A21
        case .lava: return 0x2E201A
        case .custom: return 0x25292E
        }
    }
    /// Vorschaufarben für die Auswahl.
    var swatches: [UInt32] {
        switch self {
        case .aurora: return [0x22C7A9, 0x7C6CFF, 0x0F1519]
        case .nightfall: return [0x6F60F7, 0x4F8CFF, 0x12141C]
        case .summer: return [0xFF8A3D, 0xFFC247, 0x2FD4C8]
        case .autumn: return [0xD9622B, 0xE8A33D, 0x9BBF6A]
        case .winter: return [0x56AEF2, 0xA9DCFF, 0x0F151C]
        case .zweitakt: return [0xFF4A1C, 0xFF7A3D, 0x151311]
        case .neon: return [0xFF2EC4, 0x00C8FF, 0x130F1C]
        case .gold: return [0xFFC428, 0xFFE39A, 0x15120B]
        case .racing: return [0xE81C2D, 0xFF6B57, 0x171011]
        case .forest: return [0x7AC85A, 0xD6B46E, 0x0F1510]
        case .lava: return [0xFF5A14, 0xFF285A, 0x17100D]
        case .custom: return [Self.customBrand, Self.mix(Self.customBrand, 0xFFFFFF, 0.35), 0x121417]
        }
    }
}

/// Hintergrund mit zwei weichen Farbleuchten (oben links Markenfarbe, oben rechts Verlaufsende). Spiegel zu Android `rvBackdrop`.
struct RVBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            // V15: dunkler Grund mit zwei weichen Lichtern der Farbwelt am oberen Rand (wie Instrumentenlicht); unten bleibt er ruhig.
            ZStack {
                AppColor.background
                RadialGradient(colors: [AppColor.glow.opacity(0.20), .clear], center: .topLeading, startRadius: 0, endRadius: max(proxy.size.width, proxy.size.height) * 0.55)
                RadialGradient(colors: [AppColor.pulseEnd.opacity(0.12), .clear], center: .topTrailing, startRadius: 0, endRadius: max(proxy.size.width, proxy.size.height) * 0.45)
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
            .overlay(shape.stroke(AppColor.glassBorder, lineWidth: 0.5))
            .clipShape(shape)
    }
}

/// Auswahl der Farbwelt: Kacheln in Reihen zu je drei (passt auf jede Breite) mit je drei Farbpunkten; die gewählte bekommt einen Rand in der Markenfarbe.
struct RVPalettePicker: View {
    @AppStorage(RVPalette.storageKey) private var raw = RVPalette.aurora.rawValue
    /// Zählt Änderungen der eigenen Farbe hoch, damit die Ansicht neu zeichnet.
    @AppStorage("rideverse.palette.customTick") private var customTick = 0
    @State private var pendingColor = Color(hex: RVPalette.customBrand)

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
            if raw == RVPalette.custom.rawValue {
                VStack(spacing: RVSpacing.s) {
                    ColorPicker(featureText("Deine Farbe", "Your color"), selection: $pendingColor, supportsOpacity: false)
                        .font(.subheadline).foregroundColor(AppColor.textPrimary)
                    Button(featureText("Farbe übernehmen", "Apply color"), action: applyCustomColor)
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                }
                .gridCellColumns(3)
            }
        }
        .padding(RVSpacing.m)
    }

    /// Speichert die gewählte Farbe; der Wechsel baut die Oberfläche neu auf (siehe `Appearance.swift`).
    private func applyCustomColor() {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(pendingColor).getRed(&r, green: &g, blue: &b, alpha: &a)
        let hex = (Int(r * 255) << 16) | (Int(g * 255) << 8) | Int(b * 255)
        UserDefaults.standard.set(hex, forKey: RVPalette.customKey)
        customTick += 1
    }
}
