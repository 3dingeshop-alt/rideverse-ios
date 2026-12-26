import AppKit
import SwiftUI

// Ersatz für die Teile des Themes, die UIKit brauchen. Nur für diesen Bild-Export auf dem Mac.
extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
enum AppColor {
    static let cyan = Color(hex: 0x35E6E0)
    static let volt = Color(hex: 0xC6FF3D)
    static let gold = Color(hex: 0xFFD25A)
    static let onMedia = Color.white
    static let textSecondary = Color(hex: 0x9C9CA4)
}
enum RVSpacing { static let s: CGFloat = 8; static let xxl: CGFloat = 24 }
func featureText(_ de: String, _ en: String) -> String { de }

@main struct CoffeeFrames {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let phone = CGSize(width: 390, height: 844)
        for coffee in CoffeeSize.allCases {
            for time in [0.5, 1.4, 2.2, 2.8, 3.3, 4.0, 5.0, CoffeeThanksTimeline.total(coffee)] {
                try save(coffee, time, phone, folder)
            }
        }
        try save(.large, 4.0, CGSize(width: 320, height: 568), folder)
        try save(.large, 4.0, CGSize(width: 844, height: 390), folder)
        try save(.large, 4.0, CGSize(width: 820, height: 1180), folder)
    }

    @MainActor static func save(_ coffee: CoffeeSize, _ time: Double, _ size: CGSize, _ folder: URL) throws {
        let image = ImageRenderer(content: CoffeeThanksScene(coffee: coffee, time: time, size: size, renderer: CoffeeThanksRenderer()).environment(\.colorScheme, .dark))
        guard let cg = image.cgImage, let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { fatalError("Kein Bild") }
        try data.write(to: folder.appendingPathComponent("\(coffee)-\(Int(size.width))x\(Int(size.height))-\(String(format: "%.1f", time)).png"))
    }
}
