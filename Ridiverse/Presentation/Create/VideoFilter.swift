import CoreImage
import Foundation

/// Filter für Video und Foto. Vorschau und fertiges Ergebnis nutzen dieselbe Berechnung (`apply`).
enum VideoFilter: String, CaseIterable, Identifiable {
    case none, summer, sunset, vivid, warm, cool, film, night, mono
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return featureText("Original", "Original")
        case .summer: return featureText("Sommer", "Summer")
        case .sunset: return featureText("Abendsonne", "Sunset")
        case .vivid: return featureText("Kräftig", "Vivid")
        case .warm: return featureText("Warm", "Warm")
        case .cool: return featureText("Kalt", "Cool")
        case .film: return featureText("Film", "Film")
        case .night: return featureText("Nacht", "Night")
        case .mono: return featureText("Schwarz-Weiß", "Mono")
        }
    }

    /// `strength` 0…1 mischt zwischen Original und Filter.
    func apply(_ image: CIImage, strength: Double = 1) -> CIImage {
        guard self != .none, strength > 0.01 else { return image }
        let filtered = look(image)
        guard strength < 0.99 else { return filtered }
        return image.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: filtered,
            kCIInputTimeKey: strength
        ]).cropped(to: image.extent)
    }

    private func look(_ image: CIImage) -> CIImage {
        switch self {
        case .none:
            return image
        case .summer:
            return controls(balance(image, r: 1.07, g: 1.02, b: 0.93), saturation: 1.22, contrast: 1.04, brightness: 0.02)
        case .sunset:
            return controls(balance(image, r: 1.16, g: 1.0, b: 0.82), saturation: 1.15, contrast: 1.05, brightness: 0)
        case .vivid:
            return controls(image, saturation: 1.3, contrast: 1.1, brightness: 0)
        case .warm:
            return balance(image, r: 1.12, g: 1, b: 0.9)
        case .cool:
            return balance(image, r: 0.92, g: 1, b: 1.12)
        case .film:
            return image.applyingFilter("CIPhotoEffectChrome")
        case .night:
            return controls(balance(image, r: 0.9, g: 0.97, b: 1.14), saturation: 0.95, contrast: 1.14, brightness: 0.015)
        case .mono:
            return image.applyingFilter("CIPhotoEffectMono")
        }
    }

    private func balance(_ image: CIImage, r: CGFloat, g: CGFloat, b: CGFloat) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)
        ])
    }

    private func controls(_ image: CIImage, saturation: Double, contrast: Double, brightness: Double) -> CIImage {
        image.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: saturation,
            kCIInputContrastKey: contrast,
            kCIInputBrightnessKey: brightness
        ])
    }
}
