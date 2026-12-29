import SwiftUI
import UIKit
import ImageIO
import CryptoKit
import Combine
import Network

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
        // Der Zusatz lädt Videobilder einmal neu, die früher schwarz oder leer gespeichert wurden.
        SHA256.hash(data: Data((url.absoluteString + (VideoCover.handles(url) ? "#2" : "")).utf8)).map { String(format: "%02x", $0) }.joined()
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
        var decoded = (try? Data(contentsOf: file)).flatMap { downsample($0, maxPixels: maxPixels) }
        if decoded == nil {
            // Fehlt oder ist beschädigt. Gleiche Adresse in vielen Zeilen wird nur einmal aus dem Netz geholt.
            try? FileManager.default.removeItem(at: file)
            if !VideoCover.isVideo(url), let data = await loads.data(from: url), let fresh = downsample(data, maxPixels: maxPixels) {
                // Erst nach dem Dekodieren speichern, sonst bliebe eine kaputte Antwort dauerhaft liegen.
                try? data.write(to: file, options: .atomic)
                decoded = fresh
            }
            // Vorschaubild fehlt oder ist schwarz: ein Bild aus dem Video selbst nehmen.
            if VideoCover.handles(url), decoded.map(VideoCover.isBlack) ?? true, let frame = await VideoCover.frame(for: url) {
                if let data = frame.jpegData(compressionQuality: 0.85) {
                    try? data.write(to: file, options: .atomic)
                    decoded = downsample(data, maxPixels: maxPixels) ?? frame
                } else { decoded = frame }
            }
        }
        guard let image = decoded else { return nil }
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
    /// Adresse des gerade gezeigten Bildes; so bleibt nach einem Wechsel nie das alte Bild stehen.
    @State private var shown: URL?
    /// Zählt hoch, wenn ein gescheitertes Bild neu geladen werden soll.
    @State private var retry = 0

    private struct LoadKey: Equatable { let url: URL?; let retry: Int }

    init(url: URL?, maxPixels: Int = RVImageCache.fullPixels, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.maxPixels = maxPixels
        self.content = content
        if let url, let hit = RVImageCache.cached(url, maxPixels: maxPixels) {
            _phase = State(initialValue: .success(Image(uiImage: hit)))
            _shown = State(initialValue: url)
        } else {
            _phase = State(initialValue: .empty)
        }
    }

    var body: some View {
        // Der Lade-Task hängt an einer eigenen, immer vorhandenen Hintergrundfläche und nicht am Inhalt: Liefert `content` im
        // Zustand „leer“ gar keine Ansicht (z. B. `if let image = phase.image { … }` ohne else), würde SwiftUI an dieser leeren
        // Ansicht nie `.task` starten – das Bild bliebe dauerhaft leer (Garage-Hintergrund des zuerst angezeigten Fahrzeugs).
        content(phase)
            .background(
                Color.clear
                    .task(id: LoadKey(url: url, retry: retry)) { await load() }
                    .onReceive(RVNetworkReturn.shared.publisher) { if phase.error != nil { retry += 1 } }
            )
    }

    private func load() async {
        guard let url else { phase = .empty; shown = nil; return }
        if shown == url, phase.image != nil { return }
        if let hit = RVImageCache.cached(url, maxPixels: maxPixels) { show(hit, url); return }
        if phase.image != nil { phase = .empty; shown = nil }
        // Ein Ladeversuch kann beim ersten Aufbau der Ansicht scheitern (Netz noch nicht bereit, Ansicht wird neu aufgebaut).
        // Deshalb bis zu zwei weitere Versuche, bevor „Fehler“ angezeigt wird. Danach, solange das Bild zu sehen ist, noch zwei
        // späte Versuche (z. B. Vorschaubild eines Videos, das gerade erst verarbeitet wird).
        for pause in [1.5, 1.5, 20, 60, 0] {
            let image = await RVImageCache.image(for: url, maxPixels: maxPixels)
            if Task.isCancelled { return }
            if let image { show(image, url); return }
            if pause != 1.5 { phase = .failure(URLError(.cannotDecodeContentData)) }
            guard pause > 0 else { return }
            do { try await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000)) } catch { return }
        }
    }

    private func show(_ image: UIImage, _ url: URL) {
        phase = .success(Image(uiImage: image))
        shown = url
    }
}

/// Meldet, wenn nach einem Funkloch wieder Netz da ist.
final class RVNetworkReturn {
    static let shared = RVNetworkReturn()
    let publisher: AnyPublisher<Void, Never>
    private let subject = PassthroughSubject<Void, Never>()
    private let monitor = NWPathMonitor()
    /// Nur auf der Hauptwarteschlange (dort meldet sich der Monitor).
    private var offline = false

    private init() {
        publisher = subject.receive(on: DispatchQueue.main).eraseToAnyPublisher()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = path.status == .satisfied
            if online && self.offline { self.subject.send() }
            self.offline = !online
        }
        monitor.start(queue: .main)
    }
}

/// Fläche für ein Bild, das lädt oder fehlt: erkennbar gestaltet statt leer grau.
struct RVImagePlaceholder: View {
    var icon = "photo"

    var body: some View {
        ZStack {
            AppColor.surfaceElevated
            AppColor.brandGradient.opacity(0.28)
            Image(systemName: icon).font(.title2).foregroundColor(AppColor.textSecondary)
        }
        .accessibilityHidden(true)
    }
}
