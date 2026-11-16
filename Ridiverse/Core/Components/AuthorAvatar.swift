import SwiftUI
import FirebaseFirestore

/// Rundes Profilbild mit Initiale als Fallback. Wird dort verwendet, wo ein Tipp aufs Profil führt.
struct AuthorAvatar: View {
    let avatarUrl: String?
    let username: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(AppColor.brandGradient)
            if let avatarUrl, let url = URL(string: avatarUrl), !avatarUrl.isEmpty {
                CachedAsyncImage(url: url) { phase in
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
    }

    private var initial: some View {
        Text(String(username.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundColor(AppColor.onBrand)
    }
}

/// Name (+ Verifiziert-Emblem) in einer Zeile ohne Umbruch.
struct UsernameLabel: View {
    let username: String
    let isVerified: Bool
    var font: Font = .subheadline.weight(.bold)
    var color: Color = AppColor.textPrimary
    var prefix: String = "@"
    var uid:String? = nil
    var displayName:String? = nil
    /// Zeigt die eindeutige @-ID zusätzlich und zurückhaltend. Rechte und Zuordnung laufen weiter über die UID.
    var showHandle = false
    @State private var liveHandle:String?
    @State private var liveName:String?
    @State private var liveVerified:Bool?
    @State private var livePlus = false
    @State private var greenUntil:Double = 0
    @State private var identityListener:ListenerRegistration?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 5) {
            Text(liveName ?? displayName?.nilIfBlank ?? (showHandle ? (liveHandle ?? username) : "\(prefix)\(username)"))
                .font(font)
                .foregroundColor(color)
                .lineLimit(1)
                .truncationMode(.tail)
            if (uid == nil ? isVerified : liveVerified == true) {
                VerifiedBadge(size: 16)
            }
            if livePlus { Text("Plus").font(.caption2.weight(.semibold)).foregroundColor(AppColor.accent) }
            if greenUntil > 0 {
                TimelineView(.explicit([Date(timeIntervalSince1970: greenUntil / 1000)])) { context in
                    if greenUntil > context.date.timeIntervalSince1970 * 1000 {
                        VerifiedBadge(size: 16, green: true)
                    }
                }
            }
        }
            if showHandle, let handle = (liveHandle ?? username).nilIfBlank, handle.caseInsensitiveCompare(liveName ?? displayName?.nilIfBlank ?? handle) != .orderedSame {
                Text("@\(handle)").font(.caption).foregroundColor(color.opacity(0.6)).lineLimit(1).truncationMode(.tail)
            }
        }.onAppear {
            guard identityListener==nil,let uid,!uid.isEmpty else{return}
            identityListener=Firestore.firestore().collection("users").document(uid).addSnapshotListener {doc,_ in
                guard let doc else{return}
                liveName=(doc.data()?["displayName"] as? String)?.nilIfBlank ?? doc.data()?["username"] as? String
                liveHandle=(doc.data()?["username"] as? String)?.nilIfBlank
                liveVerified=doc.exists && doc.data()?["isVerified"] as? Bool == true
                livePlus=doc.data()?["isPlus"] as? Bool == true
                greenUntil=(doc.data()?["greenBadgeUntilEpochMillis"] as? NSNumber)?.doubleValue ?? 0
            }
        }.onDisappear {identityListener?.remove();identityListener=nil}
    }
}

private extension String {var nilIfBlank:String? {trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? nil:self}}
