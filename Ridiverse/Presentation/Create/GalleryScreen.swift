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
    @State private var failed = false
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
                                .onTapGesture { selected = selected?.localIdentifier == asset.localIdentifier ? nil : asset }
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
            if failed { Text(featureText("Die Datei konnte nicht geladen werden.", "The file could not be loaded.")).font(.footnote).foregroundColor(AppColor.error) }
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Weiter", "Next")), isLoading: busy, isEnabled: selected != nil) {
                Task { await next() }
            }
            .padding(RVSpacing.l)
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task { await load() }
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
        busy = true; failed = false; progress = 0
        defer { busy = false }
        if asset.mediaType == .video {
            let url = await GalleryExport.video(asset) { value in
                Task { @MainActor in progress = value }
            }
            if let url { onVideo(url) } else { failed = true }
        } else {
            if let data = await GalleryExport.photo(asset) { onPhoto?(data) } else { failed = true }
        }
    }
}

/// Holt die ausgewählte Datei (auch aus iCloud) in eine eigene temporäre Datei.
enum GalleryExport {
    static func video(_ asset: PHAsset, progress: @escaping (Double) -> Void = { _ in }) async -> URL? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.progressHandler = { value, _, _, _ in progress(value) }
            PHImageManager.default().requestExportSession(forVideo: asset, options: options, exportPreset: AVAssetExportPresetHighestQuality) { session, _ in
                guard let session else { continuation.resume(returning: nil); return }
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(UUID().uuidString).mov")
                session.outputURL = output
                session.outputFileType = .mov
                session.exportAsynchronously {
                    continuation.resume(returning: session.status == .completed ? output : nil)
                }
            }
        }
    }

    static func photo(_ asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                guard let data, let image = UIImage(data: data) else { continuation.resume(returning: nil); return }
                continuation.resume(returning: OverlayRenderer.jpeg(image))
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
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 300, height: 400), contentMode: .aspectFill, options: nil) { image, _ in
                    if let image { thumbnail = image }
                }
            }
    }
}
