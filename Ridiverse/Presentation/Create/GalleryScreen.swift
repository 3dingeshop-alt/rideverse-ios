import SwiftUI
import Photos
import AVFoundation
import UIKit

/// Eigene Galerie wie bei TikTok: „Aktuell“, Reiter Alle/Videos/Fotos, Auswahlkreis, „Weiter“. Kein AutoCut.
struct GalleryScreen: View {
    let onClose: () -> Void
    let onVideo: (URL) -> Void
    /// Ohne Foto-Rückruf (Clip anhängen) zeigt die Galerie nur Videos.
    let onPhoto: ((Data) -> Void)?

    private enum Filter: Hashable { case all, videos, photos }

    @State private var filter: Filter = .all
    @State private var assets: [PHAsset] = []
    @State private var selected: PHAsset?
    @State private var status: PHAuthorizationStatus = .notDetermined
    @State private var busy = false
    @State private var failure: String?
    @State private var loading: Task<Void, Never>?
    /// Fortschritt beim Laden aus iCloud (0…1).
    @State private var progress: Double = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    private var visible: [PHAsset] {
        assets.filter { filter == .all || (filter == .videos && $0.mediaType == .video) || (filter == .photos && $0.mediaType == .image) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onClose) { Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(featureText("Schließen", "Close"))
                Text(featureText("Aktuell", "Recent")).font(.title3.weight(.bold))
                Spacer()
            }
            .padding(.horizontal, RVSpacing.m)
            if onPhoto != nil {
                HStack {
                    tab(.all, featureText("Alle", "All"))
                    tab(.videos, "Videos")
                    tab(.photos, featureText("Fotos", "Photos"))
                }
                .padding(.vertical, RVSpacing.s)
            }

            if status == .denied || status == .restricted {
                permissionHint(featureText("Erlaube den Zugriff auf Fotos in den Einstellungen.", "Allow photo access in Settings."))
            } else {
                if status == .limited {
                    permissionHint(featureText("Nur ausgewählte Fotos sind freigegeben.", "Only selected photos are shared."))
                }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(visible, id: \.localIdentifier) { asset in
                            GalleryCell(asset: asset, selected: selected?.localIdentifier == asset.localIdentifier)
                                .onTapGesture {
                                    // Während des Ladens nicht umwählen: Sonst käme die alte Datei zur neuen Auswahl.
                                    guard !busy else { return }
                                    failure = nil
                                    selected = selected?.localIdentifier == asset.localIdentifier ? nil : asset
                                }
                        }
                    }
                }
            }
            if busy {
                VStack(spacing: RVSpacing.xs) {
                    if progress > 0 && progress < 1 {
                        ProgressView(value: progress).tint(AppColor.pulse)
                        Text(featureText("Aus iCloud laden … \(Int(progress * 100)) %", "Loading from iCloud … \(Int(progress * 100)) %"))
                    } else {
                        Text(featureText("Datei wird vorbereitet …", "Preparing file …"))
                    }
                }
                .font(.footnote).foregroundColor(AppColor.textSecondary)
                .padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.s)
            }
            if let failure {
                Text(failure).font(.footnote).foregroundColor(AppColor.error).multilineTextAlignment(.center)
                    .padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.s)
            }
            RidiversePrimaryButton(title: LocalizedStringKey(failure == nil ? featureText("Weiter", "Next") : featureText("Erneut versuchen", "Try again")), isLoading: busy, isEnabled: selected != nil) {
                loading = Task { await next() }
            }
            .padding(RVSpacing.l)
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task { await load() }
        .onDisappear { loading?.cancel() }
    }

    private func tab(_ value: Filter, _ title: String) -> some View {
        Button { filter = value } label: {
            VStack(spacing: 6) {
                Text(title).font(.subheadline.weight(.bold)).foregroundColor(filter == value ? .white : .gray)
                Rectangle().fill(filter == value ? Color.white : Color.clear).frame(width: 36, height: 2)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func permissionHint(_ text: String) -> some View {
        VStack(spacing: RVSpacing.s) {
            Text(text).font(.footnote).multilineTextAlignment(.center)
            Button(featureText("Einstellungen öffnen", "Open Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
        }
        .padding(RVSpacing.m)
    }

    @MainActor private func load() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 600
        let result = PHAsset.fetchAssets(with: options)
        var list: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in
            if asset.mediaType == .video || (asset.mediaType == .image && onPhoto != nil) { list.append(asset) }
        }
        assets = list
    }

    @MainActor private func next() async {
        guard let asset = selected, !busy else { return }
        busy = true; failure = nil; progress = 0
        defer { busy = false }
        if asset.mediaType == .video {
            let result = await GalleryExport.video(asset) { value in
                Task { @MainActor in progress = value }
            }
            // Galerie inzwischen geschlossen: Die späte Datei darf nicht plötzlich den Schnitt öffnen.
            guard !Task.isCancelled else {
                if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }
                return
            }
            switch result {
            case .success(let url): onVideo(url)
            case .failure(let problem): failure = text(for: problem)
            }
        } else {
            let result = await GalleryExport.photo(asset)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let data): onPhoto?(data)
            case .failure(let problem): failure = text(for: problem)
            }
        }
    }

    private func text(for problem: MediaProblem) -> String {
        switch problem {
        case .cloud:
            return featureText("Die Datei liegt in iCloud und konnte nicht geladen werden. Prüfe deine Verbindung und versuche es noch einmal.", "The file is in iCloud and could not be loaded. Check your connection and try again.")
        case .storage:
            return featureText("Dein iPhone hat zu wenig freien Speicher. Mach etwas Platz und versuche es noch einmal.", "Your iPhone does not have enough free storage. Free up some space and try again.")
        case .interrupted:
            return featureText("Das Laden wurde unterbrochen. Versuche es noch einmal und lass die App dabei offen.", "Loading was interrupted. Try again and keep the app open.")
        case .other:
            return featureText("Die Datei konnte nicht geladen werden. Versuche es noch einmal oder wähle eine andere.", "The file could not be loaded. Try again or choose another one.")
        }
    }
}

/// Holt die ausgewählte Datei (auch aus iCloud) in eine eigene temporäre Datei.
enum GalleryExport {
    static func video(_ asset: PHAsset, progress: @escaping (Double) -> Void = { _ in }) async -> Result<URL, MediaProblem> {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.progressHandler = { value, _, _, _ in progress(value) }
            PHImageManager.default().requestExportSession(forVideo: asset, options: options, exportPreset: AVAssetExportPresetHighestQuality) { session, info in
                guard let session else { continuation.resume(returning: .failure(problem(info))); return }
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(UUID().uuidString).mov")
                session.outputURL = output
                session.outputFileType = .mov
                session.exportAsynchronously {
                    if session.status == .completed { continuation.resume(returning: .success(output)) } else {
                        try? FileManager.default.removeItem(at: output)
                        continuation.resume(returning: .failure(MediaProblem(session.error)))
                    }
                }
            }
        }
    }

    /// Fehlt die Datei auf dem Gerät und liegt in iCloud, ist fast immer die Verbindung schuld.
    private static func problem(_ info: [AnyHashable: Any]?) -> MediaProblem {
        let known = MediaProblem(info?[PHImageErrorKey] as? Error)
        if case .other = known, (info?[PHImageResultIsInCloudKey] as? NSNumber)?.boolValue == true { return .cloud }
        return known
    }

    static func photo(_ asset: PHAsset) async -> Result<Data, MediaProblem> {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                guard let data else { continuation.resume(returning: .failure(problem(info))); return }
                guard let image = UIImage(data: data), let jpeg = OverlayRenderer.jpeg(image) else { continuation.resume(returning: .failure(.other)); return }
                continuation.resume(returning: .success(jpeg))
            }
        }
    }
}

private struct GalleryCell: View {
    let asset: PHAsset
    let selected: Bool
    @State private var thumbnail: UIImage?

    var body: some View {
        Color(white: 0.12)
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFill() }
                else { Image(systemName: asset.mediaType == .video ? "video" : "photo").foregroundColor(AppColor.onMediaMuted) }
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle().stroke(Color.white, lineWidth: 2)
                    if selected { Circle().fill(AppColor.pulse).padding(3) }
                }
                .frame(width: 24, height: 24).padding(6)
            }
            .overlay(alignment: .bottomTrailing) {
                if asset.mediaType == .video {
                    Text(String(format: "%02d:%02d", Int(asset.duration) / 60, Int(asset.duration) % 60))
                        .font(.caption.weight(.bold)).foregroundColor(.white).shadow(radius: 3).padding(6)
                }
            }
            .contentShape(Rectangle())
            .onAppear {
                guard thumbnail == nil else { return }
                // Liegt das Original nur in iCloud, muss das Laden aus dem Netz ausdrücklich erlaubt sein, sonst bleibt die Kachel leer.
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .opportunistic
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 300, height: 400), contentMode: .aspectFill, options: options) { image, _ in
                    if let image { thumbnail = image }
                }
            }
    }
}
