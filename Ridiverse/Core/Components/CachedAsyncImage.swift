import SwiftUI
import UIKit
import CryptoKit

/// Bild-Cache für Bilder, die nicht ständig neu geladen werden sollen (Garage, später weitere): Arbeitsspeicher + Datei im
/// Caches-Ordner, nach Adresse (SHA-256). Firebase-Storage-Antworten tragen keine brauchbaren Cache-Kopfzeilen, deshalb
/// reicht `AsyncImage`/`URLCache` hier nicht. Android nutzt dafür den Coil-Cache in `ScootVerseApp`.
enum RVImageCache {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    private static let directory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("RVImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    private static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Nur Arbeitsspeicher – synchron, damit ein schon geladenes Bild ohne Flackern erscheint.
    static func cached(_ url: URL) -> UIImage? { memory.object(forKey: key(url) as NSString) }

    static func image(for url: URL) async -> UIImage? {
        let name = key(url)
        if let hit = memory.object(forKey: name as NSString) { return hit }
        let file = directory.appendingPathComponent(name)
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
            memory.setObject(image, forKey: name as NSString, cost: data.count)
            return image
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let image = UIImage(data: data) else { return nil }
        memory.setObject(image, forKey: name as NSString, cost: data.count)
        try? data.write(to: file, options: .atomic)
        return image
    }
}

/// Wie `AsyncImage` mit Phasen-Closure, aber mit dauerhaftem Bild-Cache (`RVImageCache`).
struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase: AsyncImagePhase

    init(url: URL?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.content = content
        if let url, let hit = RVImageCache.cached(url) {
            _phase = State(initialValue: .success(Image(uiImage: hit)))
        } else {
            _phase = State(initialValue: .empty)
        }
    }

    var body: some View {
        // Der Lade-Task hängt an einer eigenen, immer vorhandenen Hintergrundfläche und nicht am Inhalt: Liefert `content` im
        // Zustand „leer“ gar keine Ansicht (z. B. `if let image = phase.image { … }` ohne else), würde SwiftUI an dieser leeren
        // Ansicht nie `.task` starten – das Bild bliebe dauerhaft leer (Garage-Hintergrund des zuerst angezeigten Fahrzeugs).
        content(phase)
            .background(Color.clear.task(id: url) { await load() })
    }

    private func load() async {
        guard let url else { phase = .empty; return }
        // Ein Ladeversuch kann beim ersten Aufbau der Ansicht scheitern (Netz noch nicht bereit, Ansicht wird neu aufgebaut).
        // Deshalb bis zu zwei weitere Versuche, bevor „Fehler“ angezeigt wird. Gescheiterte Versuche werden nicht gespeichert.
        for attempt in 0..<3 {
            if let image = await RVImageCache.image(for: url) {
                phase = .success(Image(uiImage: image))
                return
            }
            if Task.isCancelled { return }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
        }
        if !Task.isCancelled { phase = .failure(URLError(.cannotDecodeContentData)) }
    }
}
