import SwiftUI
import AVKit

/// „Nur ich“: Beiträge, die nie zum Server gehen. Sie liegen im App-Ordner dieses Geräts, getrennt je Konto,
/// und sind nach dem Löschen der App weg.
struct PrivatePost: Identifiable, Codable {
    let id: String
    let caption: String
    let created: Date
    let video: String?
    let images: [String]
    let sound: String?
}

enum PrivatePostStore {
    private static func folder(_ uid: String) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = base.appendingPathComponent("private-posts/\(uid)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(_ name: String, _ uid: String) -> URL? { try? folder(uid).appendingPathComponent(name) }

    static func list(_ uid: String) -> [PrivatePost] {
        guard let file = url("index.json", uid), let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([PrivatePost].self, from: data)) ?? []
    }

    private static func write(_ posts: [PrivatePost], _ uid: String) throws {
        try JSONEncoder().encode(posts).write(to: folder(uid).appendingPathComponent("index.json"), options: .atomic)
    }

    static func save(uid: String, caption: String, video: URL?, images: [Data], sound: URL?) throws {
        let id = UUID().uuidString, root = try folder(uid)
        var videoName: String?, soundName: String?, imageNames: [String] = []
        if let video {
            videoName = "\(id).mov"
            try FileManager.default.copyItem(at: video, to: root.appendingPathComponent("\(id).mov"))
        }
        if let sound {
            soundName = "\(id).m4a"
            try FileManager.default.copyItem(at: sound, to: root.appendingPathComponent("\(id).m4a"))
        }
        for (index, data) in images.enumerated() {
            let name = "\(id)-\(index).jpg"
            try data.write(to: root.appendingPathComponent(name), options: .atomic)
            imageNames.append(name)
        }
        try write([PrivatePost(id: id, caption: caption, created: Date(), video: videoName, images: imageNames, sound: soundName)] + list(uid), uid)
    }

    static func delete(_ post: PrivatePost, uid: String) {
        for name in post.images + [post.video, post.sound].compactMap({ $0 }) {
            if let file = url(name, uid) { try? FileManager.default.removeItem(at: file) }
        }
        try? write(list(uid).filter { $0.id != post.id }, uid)
    }

    /// Konto gelöscht: auch die privaten Beiträge dieses Kontos entfernen.
    static func deleteAll(uid: String) {
        if let root = try? folder(uid) { try? FileManager.default.removeItem(at: root) }
    }
}

struct PrivatePostsView: View {
    let uid: String
    @State private var posts: [PrivatePost] = []
    @State private var selected: PrivatePost?

    var body: some View {
        ScrollView {
            Text(featureText("Nur auf diesem iPhone gespeichert. Wird die App gelöscht, sind diese Beiträge weg.",
                             "Stored on this iPhone only. Deleting the app removes these posts."))
                .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            if posts.isEmpty {
                Text(featureText("Noch keine privaten Beiträge.", "No private posts yet.")).foregroundColor(AppColor.textSecondary).padding(RVSpacing.xl)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(posts) { post in
                    Button { selected = post } label: { tile(post) }.buttonStyle(.plain)
                }
            }
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Nur ich", "Only me")).navigationBarTitleDisplayMode(.inline)
        .onAppear { posts = PrivatePostStore.list(uid) }
        .sheet(item: $selected, onDismiss: { posts = PrivatePostStore.list(uid) }) { post in
            PrivatePostDetail(post: post, uid: uid)
        }
    }

    private func tile(_ post: PrivatePost) -> some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let name = post.images.first, let file = PrivatePostStore.url(name, uid), let image = UIImage(contentsOfFile: file.path) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        AppColor.surfaceElevated
                        Image(systemName: post.video != nil ? "play.fill" : "text.alignleft").font(.title2).foregroundColor(AppColor.textSecondary)
                    }
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

private struct PrivatePostDetail: View {
    let post: PrivatePost
    let uid: String
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var confirmDelete = false

    private var files: [URL] {
        ([post.video].compactMap { $0 } + post.images).compactMap { PrivatePostStore.url($0, uid) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: RVSpacing.m) {
                if post.video != nil {
                    VideoPlayer(player: player)
                } else if !post.images.isEmpty {
                    TabView {
                        ForEach(post.images, id: \.self) { name in
                            if let file = PrivatePostStore.url(name, uid), let image = UIImage(contentsOfFile: file.path) {
                                Image(uiImage: image).resizable().scaledToFit()
                            }
                        }
                    }
                    .tabViewStyle(.page)
                }
                if !post.caption.isEmpty { Text(post.caption).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, RVSpacing.l) }
                if post.video == nil && post.images.isEmpty { Spacer() }
            }
            .background(AppColor.background)
            .foregroundColor(AppColor.textPrimary)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let first = files.first { ShareLink(item: first) }
                    Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel(featureText("Löschen", "Delete"))
                }
            }
            .confirmationDialog(featureText("Diesen Beitrag endgültig löschen?", "Delete this post for good?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(featureText("Löschen", "Delete"), role: .destructive) { PrivatePostStore.delete(post, uid: uid); dismiss() }
            }
            .onAppear {
                if let name = post.video, let file = PrivatePostStore.url(name, uid) {
                    player = AVPlayer(url: file); player?.play()
                } else if let name = post.sound, let file = PrivatePostStore.url(name, uid) {
                    player = AVPlayer(url: file); player?.play()
                }
            }
            .onDisappear { player?.pause() }
        }
        .rideverseAppearance()
    }
}
