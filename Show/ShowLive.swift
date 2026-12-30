import SwiftUI
import AVFoundation
import VideoToolbox
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import GoogleSignIn

struct LiveVideo { let file: URL; let caption: String; let likes: Int; let comments: Int; let thumb: UIImage? }
struct LiveVehicle { let title: String; let detail: String; let mods: [String]; let photo: UIImage? }
struct LiveClub: Identifiable { let id: String; let name: String; let city: String; let members: Int; let logo: UIImage? }
struct LiveEvent: Identifiable { let id: String; let day: String; let month: String; let name: String; let place: String; let photo: UIImage? }

/// Echte Daten aus der eigenen App. Es wird nur gelesen, nichts geschrieben. Videos, Fahrzeuge und Profil
/// stammen nur aus dem angemeldeten Konto; fremde Videos werden nie geladen.
@MainActor final class ShowData: ObservableObject {
    static let shared = ShowData()
    @Published var status = ""
    @Published var error: String?
    @Published var busy = false
    @Published var ready = false

    var name = ""
    var avatar: UIImage?
    var verified = false
    var followers = 0
    var following = 0
    var videos: [LiveVideo] = []
    var vehicles: [LiveVehicle] = []
    var clubs: [LiveClub] = []
    var events: [LiveEvent] = []

    var signedIn: Bool { Auth.auth().currentUser != nil }

    func signIn() {
        guard let clientID = FirebaseApp.app()?.options.clientID,
              let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        error = nil
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.signIn(withPresenting: root) { result, failure in
            Task { @MainActor in
                if let failure { self.error = failure.localizedDescription; return }
                guard let user = result?.user, let token = user.idToken?.tokenString else { self.error = "Google hat keine Anmeldung geliefert."; return }
                do {
                    try await Auth.auth().signIn(with: GoogleAuthProvider.credential(withIDToken: token, accessToken: user.accessToken.tokenString))
                    await self.load()
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
        ready = false
        status = ""
    }

    func load() async {
        guard let uid = Auth.auth().currentUser?.uid, !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        let db = Firestore.firestore()
        do {
            status = "Profil laden …"
            guard let me = try await db.collection("users").document(uid).getDocument().data() else {
                signOut()
                error = "Zu diesem Google-Konto gibt es kein RideVerse-Profil. Nimm dasselbe Konto wie in der App."
                return
            }
            let display = me["displayName"] as? String ?? ""
            name = display.isEmpty ? (me["username"] as? String ?? "") : display
            verified = me["isVerified"] as? Bool ?? false
            followers = (me["followerCount"] as? NSNumber)?.intValue ?? 0
            following = (me["followingCount"] as? NSNumber)?.intValue ?? 0
            avatar = await image(me["avatarUrl"] as? String)

            status = "Deine Videos herunterladen …"
            let shorts = try await db.collection("shorts").whereField("authorUid", isEqualTo: uid).getDocuments().documents
                .map { $0.data() }
                .filter { !($0["isHiddenByModerator"] as? Bool ?? false) }
                .sorted { number($0["createdAtEpochMillis"]) > number($1["createdAtEpochMillis"]) }
            videos = []
            for data in shorts where videos.count < 6 {
                guard let file = await download(data["videoUrl"] as? String ?? "") else { continue }
                videos.append(LiveVideo(file: file, caption: data["caption"] as? String ?? "", likes: number(data["likeCount"]),
                                        comments: number(data["commentCount"]), thumb: await image(data["thumbnailUrl"] as? String)))
                status = "Video \(videos.count) geladen …"
            }

            status = "Garage laden …"
            let garage = try await db.collection("users").document(uid).collection("garage").getDocuments().documents.map { $0.data() }
            vehicles = []
            for data in garage.sorted(by: { ($0["isSelected"] as? Bool ?? false) && !($1["isSelected"] as? Bool ?? false) }).prefix(3) {
                let brand = [data["brand"] as? String ?? "", data["model"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                let nickname = data["nickname"] as? String ?? ""
                let year = (data["purchaseYear"] as? NSNumber).map { "seit \($0.intValue)" } ?? ""
                vehicles.append(LiveVehicle(title: nickname.isEmpty ? brand : nickname,
                                            detail: [nickname.isEmpty ? "" : brand, year].filter { !$0.isEmpty }.joined(separator: " · "),
                                            mods: Array((data["modifications"] as? [String] ?? []).prefix(3)),
                                            photo: await image(data["photoUrl"] as? String)))
            }

            status = "Clubs laden …"
            clubs = []
            for doc in try await db.collection("clubs").order(by: "memberCount", descending: true).limit(to: 5).getDocuments().documents {
                let data = doc.data()
                guard let club = data["name"] as? String, (data["status"] as? String ?? "ACTIVE") == "ACTIVE" else { continue }
                clubs.append(LiveClub(id: doc.documentID, name: club, city: data["city"] as? String ?? "",
                                      members: number(data["memberCount"]), logo: await image(data["logoUrl"] as? String)))
            }

            status = "Termine laden …"
            events = []
            let today = ZweitaktFetcher.todayISO()
            let feed = (try? await ZweitaktFetcher.load(center: .all))?.events ?? []
            for event in feed.filter({ $0.startDate >= today }).sorted(by: { $0.startDate < $1.startDate }).prefix(4) {
                events.append(LiveEvent(id: event.id, day: event.dayNumber, month: event.monthShort, name: event.name,
                                        place: event.ort, photo: await image(ZweitaktFetcher.trusted(event.photoList.first?.vorschauUrl))))
            }
            status = "Fertig: \(videos.count) Videos, \(vehicles.count) Fahrzeuge, \(clubs.count) Clubs, \(events.count) Termine."
            ready = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func number(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

    private func image(_ address: String?) async -> UIImage? {
        guard let address, let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url), let picture = UIImage(data: data) else { return nil }
        let scale = min(1, 900 / max(picture.size.width, picture.size.height))
        return await picture.byPreparingThumbnail(ofSize: CGSize(width: picture.size.width * scale, height: picture.size.height * scale)) ?? picture
    }

    /// MP4-Fassung wie beim Speichern in der App; bleibt für den nächsten Start auf dem Gerät.
    private func download(_ address: String) async -> URL? {
        guard let playlist = URL(string: address), playlist.scheme == "https", playlist.lastPathComponent == "playlist.m3u8" else { return nil }
        let base = playlist.deletingLastPathComponent()
        let local = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("show-\(base.lastPathComponent).mp4")
        if FileManager.default.fileExists(atPath: local.path) { return local }
        for quality in ["play_720p.mp4", "play_480p.mp4", "play_360p.mp4"] {
            guard let (temporary, response) = try? await URLSession.shared.download(from: base.appendingPathComponent(quality)),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            if (try? FileManager.default.moveItem(at: temporary, to: local)) != nil { return local }
        }
        return nil
    }
}

/// Spielt ein geladenes Video stumm in Schleife und liefert das aktuelle Bild, damit die Effekte darauf wirken.
final class Reel: ObservableObject {
    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private var last: CGImage?
    private var loop: NSObjectProtocol?

    func start(_ file: URL?) {
        guard let file, player == nil else { return }
        let item = AVPlayerItem(url: file)
        let frames = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(frames)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        loop = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak player] _ in
            player?.seek(to: .zero)
        }
        player.play()
        self.player = player
        output = frames
    }

    func frame() -> CGImage? {
        guard let output else { return last }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            var picture: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &picture)
            if let picture { last = picture }
        }
        return last
    }

    deinit {
        player?.pause()
        if let loop { NotificationCenter.default.removeObserver(loop) }
    }
}

/// Video im Originalformat; Querformat bekommt einen unscharfen Hintergrund.
struct VideoFrame: View {
    @ObservedObject var reel: Reel
    let fallback: UIImage?
    var t: Double
    var body: some View {
        let picture = reel.frame().map { UIImage(cgImage: $0) } ?? fallback
        GeometryReader { geo in
            ZStack {
                if let picture {
                    let wide = picture.size.width > picture.size.height
                    if wide {
                        Image(uiImage: picture).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped().blur(radius: 24)
                        Image(uiImage: picture).resizable().scaledToFit().frame(width: geo.size.width)
                    } else {
                        Image(uiImage: picture).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height)
                    }
                } else {
                    RideArt(t: t)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height).clipped()
        }
    }
}
