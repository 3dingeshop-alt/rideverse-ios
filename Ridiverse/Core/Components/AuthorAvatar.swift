import SwiftUI
import FirebaseFirestore

/// Rundes Profilbild mit Initiale als Fallback. Wird dort verwendet, wo ein Tipp aufs Profil führt.
struct AuthorAvatar: View {
    let avatarUrl: String?
    let username: String
    var size: CGFloat = 40
    /// Mit UID wird die gewählte Profil-Animation über dem Rahmen gezeigt.
    var uid: String? = nil

    var body: some View {
        ZStack {
            Circle().fill(AppColor.brandGradient)
            if let avatarUrl, let url = URL(string: avatarUrl), !avatarUrl.isEmpty {
                CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fill)
                    default:
                        initial
                    }
                }
                .clipShape(Circle())
            } else {
                initial
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // `clipShape` begrenzt nur die Anzeige: ein breites Foto würde sonst Tipps neben dem Profilbild abfangen.
        .contentShape(Circle())
        .overlay { if let uid { AvatarEffectOverlay(uid: uid, size: size) } }
    }

    private var initial: some View {
        Text(String(username.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundColor(AppColor.onBrand)
    }
}

/// Name (+ Verifiziert-Emblem) in einer Zeile ohne Umbruch.
struct UsernameLabel: View {
    let username:String
    let isVerified:Bool
    var font:Font = .subheadline.weight(.bold)
    var color:Color = AppColor.textPrimary
    var prefix:String = "@"
    var uid:String? = nil
    var displayName:String? = nil
    var showHandle=false
    var greenBadgeUntilEpochMillis:Int64 = 0
    @State private var liveHandle:String?
    @State private var liveName:String?
    @State private var liveVerified:Bool?
    @State private var liveOg=false
    @State private var greenUntil:Double?
    @State private var badgeNow=Date().timeIntervalSince1970*1000
    @State private var identityListener:ListenerRegistration?
    private var expiry:Double {greenUntil ?? Double(greenBadgeUntilEpochMillis)}
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:5){
                Text(liveName ?? displayName?.nilIfBlank ?? (showHandle ? (liveHandle ?? username):"\(prefix)\(username)"))
                    .font(font).foregroundColor(color).lineLimit(1).truncationMode(.tail).layoutPriority(-1)
                HStack(spacing:5){
                    if liveOg {Text("OG").font(.caption2.weight(.heavy)).foregroundColor(AppColor.gold)}
                    if liveVerified ?? isVerified {VerifiedBadge(size:16).fixedSize()}
                    if expiry>badgeNow {VerifiedBadge(size:16,green:true).fixedSize()}
                }.fixedSize(horizontal:true,vertical:false).layoutPriority(1)
            }
            if showHandle,let handle=(liveHandle ?? username).nilIfBlank,handle.caseInsensitiveCompare(liveName ?? displayName?.nilIfBlank ?? handle) != .orderedSame {
                Text("@\(handle)").font(.caption).foregroundColor(color.opacity(0.6)).lineLimit(1).truncationMode(.tail)
            }
        }.task(id:expiry){
            badgeNow=Date().timeIntervalSince1970*1000
            while expiry>badgeNow {
                do {try await Task.sleep(nanoseconds:UInt64(min(expiry-badgeNow,86_400_000)*1_000_000))}catch{return}
                badgeNow=Date().timeIntervalSince1970*1000
            }
        }.task(id:uid){
            identityListener?.remove();identityListener=nil
            liveName=nil;liveHandle=nil;liveVerified=nil;liveOg=false;greenUntil=nil
            guard let uid,!uid.isEmpty else{return}
            identityListener=Firestore.firestore().collection("users").document(uid).addSnapshotListener{doc,error in
                guard error==nil,let doc else{return}
                liveName=(doc.data()?["displayName"] as? String)?.nilIfBlank ?? doc.data()?["username"] as? String
                liveHandle=(doc.data()?["username"] as? String)?.nilIfBlank
                liveVerified=doc.exists && doc.data()?["isVerified"] as? Bool == true
                liveOg=doc.data()?["isOg"] as? Bool == true
                greenUntil=(doc.data()?["greenBadgeUntilEpochMillis"] as? NSNumber)?.doubleValue ?? 0
            }
        }.onDisappear{identityListener?.remove();identityListener=nil}
    }
}

private extension String {var nilIfBlank:String? {trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? nil:self}}
