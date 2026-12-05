import SwiftUI
import UIKit

/// System-Teilen-Fenster (Speichern, Drucken, andere Apps) für fertige Dateien.
struct RVShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
