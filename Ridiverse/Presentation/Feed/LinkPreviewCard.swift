import SwiftUI
import FirebaseFunctions

/// Erste http(s)-URL im Text, oder nil.
func firstURL(in text: String) -> URL? {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    for match in detector.matches(in: text, options: [], range: range) {
        if let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return url
        }
    }
    return nil
}

@MainActor
private final class LinkPreviewLoader: ObservableObject {
    struct Preview {
        var domain = ""
        var title = ""
        var description = ""
        var imageUrl: URL?
    }

    private static var cache: [String: Preview] = [:]
    @Published var preview: Preview?

    func load(_ url: URL) async {
        if let cached = Self.cache[url.absoluteString] {
            preview = cached
            return
        }
        // Der Server ruft die Seite ab und blockiert interne/private Adressen (SSRF-Schutz).
        let functions = Functions.functions(region: "europe-west3")
        guard let result = try? await functions.httpsCallable("getLinkPreview").call(["url": url.absoluteString]),
              let data = result.data as? [String: Any] else { return }
        var value = Preview()
        value.domain = data["domain"] as? String ?? ""
        value.title = data["title"] as? String ?? ""
        value.description = data["description"] as? String ?? ""
        if let image = data["imageUrl"] as? String { value.imageUrl = URL(string: image) }
        Self.cache[url.absoluteString] = value
        preview = value
    }
}

/// Vorschau-Karte unter dem Beitragstext. Ohne Metadaten bleibt eine klickbare Domain-Zeile.
struct LinkPreviewCard: View {
    let url: URL
    @StateObject private var loader = LinkPreviewLoader()
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 10) {
                if let image = loader.preview?.imageUrl {
                    CachedAsyncImage(url: image) { phase in
                        if let img = phase.image {
                            img.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Rectangle().fill(AppColor.surfaceElevated)
                        }
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(loader.preview?.domain.isEmpty == false ? loader.preview!.domain : (url.host ?? ""))
                        .font(.caption2)
                        .foregroundColor(AppColor.textSecondary)
                        .lineLimit(1)
                    Text(loader.preview?.title.isEmpty == false ? loader.preview!.title : url.absoluteString)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(AppColor.textPrimary)
                        .lineLimit(2)
                    if let description = loader.preview?.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundColor(AppColor.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .task { await loader.load(url) }
    }
}
