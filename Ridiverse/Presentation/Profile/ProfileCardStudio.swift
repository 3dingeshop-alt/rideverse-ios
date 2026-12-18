import SwiftUI
import Photos

/// „Meine Zahlen“: Follower, Gefolgt und Likes ansehen und daraus ein Bild oder Video für TikTok und Instagram machen.
struct ProfileCardStudio: View {
    let user: User
    let likes: Int64
    @State private var style = ProfileCard.Style.follow
    @State private var avatar: UIImage?
    @State private var sound: URL?
    @State private var soundTitle = ""
    @State private var pickSound = false
    @State private var busy = false
    @State private var message: String?

    private var card: ProfileCard { ProfileCard(style: style, name: user.displayName.isEmpty ? user.username : user.displayName,
        username: user.username, followers: user.followerCount, following: user.followingCount, likes: likes, avatar: avatar) }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                HStack(spacing: RVSpacing.xxl) {
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { RVStat(value: "\(user.followerCount)", label: "Follower") }.buttonStyle(.plain)
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { RVStat(value: "\(user.followingCount)", label: featureText("Gefolgt", "Following")) }.buttonStyle(.plain)
                    RVStat(value: "\(likes)", label: "Likes")
                }
                card.scaleEffect(0.7).frame(width: ProfileCard.size.width * 0.7, height: ProfileCard.size.height * 0.7)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m))
                Picker(featureText("Variante", "Style"), selection: $style) {
                    ForEach(ProfileCard.Style.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Button(featureText("Bild in die Galerie", "Save image")) {
                    Task { busy = true; message = await PhotoSaver.save(PhotoSaver.render(card)); busy = false }
                }.buttonStyle(SafetyPrimaryStyle()).disabled(busy)
                Button { pickSound = true } label: {
                    Label(soundTitle.isEmpty ? featureText("Sound aus RideVerse wählen (optional)", "Pick a RideVerse sound (optional)") : soundTitle, systemImage: "music.note")
                }.font(.subheadline)
                Button { Task { await makeVideo() } } label: {
                    if busy { ProgressView() } else { Text(featureText("Video auf dem iPhone erstellen", "Create video on this iPhone")) }
                }.buttonStyle(SafetyPrimaryStyle()).disabled(busy)
                Text(featureText("Das Video entsteht nur auf deinem iPhone. Ohne Sound kannst du den Ton später in TikTok wählen.",
                                 "The video is made on your iPhone only. Without a sound you can pick one in TikTok later."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            }.padding(RVSpacing.l)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Meine Zahlen", "My numbers")).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $pickSound) {
            VideoSoundPicker { url, title, _, _, _ in sound = url; soundTitle = title; pickSound = false }
        }
        .task { await loadAvatar() }
        .toast($message)
    }

    private func loadAvatar() async {
        guard let address = user.avatarUrl, let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        avatar = UIImage(data: data)
    }

    private func makeVideo() async {
        guard let image = PhotoSaver.render(card) else { return }
        busy = true; defer { busy = false }
        do {
            let file = try await PhoneVideoRenderer.render(image: image, sound: sound)
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else { message = featureText("Erlaube in den Einstellungen das Speichern in Fotos.", "Allow saving to Photos in Settings."); return }
            try await PHPhotoLibrary.shared().performChanges { _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file) }
            message = featureText("Video in deiner Galerie gespeichert.", "Video saved to your gallery.")
        } catch { message = error.localizedDescription }
    }
}

/// 9:16-Karte zum Teilen; feste Farben, weil sie außerhalb der App gezeigt wird.
struct ProfileCard: View {
    enum Style: String, CaseIterable, Identifiable {
        case follow, stats, garage
        var id: String { rawValue }
        var title: String {
            switch self {
            case .follow: return featureText("Folgt mir", "Follow me")
            case .stats: return featureText("Zahlen", "Stats")
            case .garage: return featureText("Schrauber", "Rider")
            }
        }
    }
    let style: Style
    let name: String
    let username: String
    let followers: Int64
    let following: Int64
    let likes: Int64
    let avatar: UIImage?
    static let size = CGSize(width: 360, height: 640)

    private var colors: [Color] {
        switch style {
        case .follow: return [Color(red: 0.95, green: 0.45, blue: 0.05), Color(red: 0.45, green: 0.05, blue: 0.35)]
        case .stats: return [Color(red: 0.05, green: 0.12, blue: 0.20), Color(red: 0.02, green: 0.45, blue: 0.42)]
        case .garage: return [Color(red: 0.14, green: 0.14, blue: 0.15), Color(red: 0.02, green: 0.02, blue: 0.03)]
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 18) {
                Text(headline).font(.system(size: 38, weight: .black)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                picture
                Text(name).font(.system(size: 26, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                Text("@" + username).font(.system(size: 18, weight: .semibold)).opacity(0.85)
                if style == .stats {
                    HStack(spacing: 24) { number(followers, "Follower"); number(following, featureText("Gefolgt", "Following")); number(likes, "Likes") }
                }
                Text("RideVerse").font(.system(size: 22, weight: .black)).padding(.horizontal, 18).padding(.vertical, 8)
                    .background(Color.white.opacity(0.18), in: Capsule())
            }
            .foregroundColor(.white).padding(28)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var headline: String {
        switch style {
        case .follow: return featureText("Folgt alle\n@", "Everyone follow\n@") + username
        case .stats: return featureText("Meine Zahlen", "My numbers")
        case .garage: return featureText("Ich schraube.\nIch fahre.", "I wrench.\nI ride.")
        }
    }

    private var picture: some View {
        ZStack {
            if let avatar { Image(uiImage: avatar).resizable().scaledToFill() }
            else { Color.white.opacity(0.2).overlay(Text(String(username.prefix(1)).uppercased()).font(.system(size: 80, weight: .black))) }
        }
        .frame(width: 180, height: 180).clipShape(Circle()).overlay(Circle().stroke(Color.white, lineWidth: 6))
    }

    private func number(_ value: Int64, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.system(size: 30, weight: .black))
            Text(label).font(.system(size: 13, weight: .semibold)).opacity(0.8)
        }
    }
}
