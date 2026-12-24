import SwiftUI
import UIKit
import ImageIO
import CryptoKit

/// Bild-Cache für Bilder, die nicht ständig neu geladen werden sollen (Garage, später weitere): Arbeitsspeicher + Datei im
/// Caches-Ordner, nach Adresse (SHA-256). Firebase-Storage-Antworten tragen keine brauchbaren Cache-Kopfzeilen, deshalb
/// reicht `AsyncImage`/`URLCache` hier nicht. Android nutzt dafür den Coil-Cache in `ScootVerseApp`.
enum RVImageCache {
    /// Längste Kante in Pixeln, auf die ein Bild für die Anzeige verkleinert wird.
    static let fullPixels = 2048
    /// Profilbilder: deutlich kleiner, liegen zusätzlich als Vorschaubild auf dem Gerät.
    static let avatarPixels = 320

    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 128 * 1024 * 1024
        return cache
    }()

    private static let directory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("RVImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    private static let loads = RVImageLoads()

    private static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func thumbnailFile(_ name: String) -> URL { directory.appendingPathComponent(name + "-s") }

    private static func remember(_ image: UIImage, _ id: String) {
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale) * 4
        memory.setObject(image, forKey: id as NSString, cost: cost)
    }

    /// Synchron, damit ein schon geladenes Bild ohne Flackern erscheint. Kleine Profilbilder werden dafür auch von der
    /// Datei gelesen (wenige Kilobyte), große nur aus dem Arbeitsspeicher.
    static func cached(_ url: URL, maxPixels: Int = fullPixels) -> UIImage? {
        let name = key(url), id = name + "@\(maxPixels)"
        if let hit = memory.object(forKey: id as NSString) { return hit }
        guard maxPixels <= avatarPixels, let data = try? Data(contentsOf: thumbnailFile(name)), let image = UIImage(data: data) else { return nil }
        remember(image, id)
        return image
    }

    static func image(for url: URL, maxPixels: Int = fullPixels) async -> UIImage? {
        let name = key(url), id = name + "@\(maxPixels)"
        if let hit = cached(url, maxPixels: maxPixels) { return hit }
        let file = directory.appendingPathComponent(name)
        var data = try? Data(contentsOf: file)
        if data == nil {
            // Gleiche Adresse in vielen Zeilen wird nur einmal aus dem Netz geholt.
            data = await loads.data(from: url)
            if let data { try? data.write(to: file, options: .atomic) }
        }
        guard let data, let image = downsample(data, maxPixels: maxPixels) else { return nil }
        if maxPixels <= avatarPixels { try? image.jpegData(compressionQuality: 0.85)?.write(to: thumbnailFile(name), options: .atomic) }
        remember(image, id)
        return image
    }

    /// Verkleinert und dekodiert abseits der Oberfläche, damit beim Scrollen nichts hängt.
    private static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: image)
    }
}

/// Bündelt gleichzeitige Downloads derselben Adresse.
private actor RVImageLoads {
    private var running: [URL: Task<Data?, Never>] = [:]

    func data(from url: URL) async -> Data? {
        if let task = running[url] { return await task.value }
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return nil }
            return data
        }
        running[url] = task
        let data = await task.value
        running[url] = nil
        return data
    }
}

/// Wie `AsyncImage` mit Phasen-Closure, aber mit dauerhaftem Bild-Cache (`RVImageCache`).
struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    let maxPixels: Int
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var phase: AsyncImagePhase

    init(url: URL?, maxPixels: Int = RVImageCache.fullPixels, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.maxPixels = maxPixels
        self.content = content
        if let url, let hit = RVImageCache.cached(url, maxPixels: maxPixels) {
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
            if let image = await RVImageCache.image(for: url, maxPixels: maxPixels) {
                phase = .success(Image(uiImage: image))
                return
            }
            if Task.isCancelled { return }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
        }
        if !Task.isCancelled { phase = .failure(URLError(.cannotDecodeContentData)) }
    }
}
