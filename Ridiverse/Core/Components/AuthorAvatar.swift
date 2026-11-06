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
                AsyncImage(url: url) { phase in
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
    var color: Color = AppColor.onDark
    var prefix: String = "@"
    var uid:String? = nil
    var displayName:String? = nil
    @State private var liveName:String?
    @State private var liveVerified:Bool?
    @State private var identityListener:ListenerRegistration?

    var body: some View {
        HStack(spacing: 5) {
            Text(liveName ?? displayName?.nilIfBlank ?? "\(prefix)\(username)")
                .font(font)
                .foregroundColor(color)
                .lineLimit(1)
                .truncationMode(.tail)
            if (uid == nil ? isVerified : liveVerified == true) {
                VerifiedBadge(size: 16)
            }
        }.onAppear {
            guard identityListener==nil,let uid,!uid.isEmpty else{return}
            identityListener=Firestore.firestore().collection("users").document(uid).addSnapshotListener {doc,_ in
                guard let doc else{return}
                liveName=(doc.data()?["displayName"] as? String)?.nilIfBlank ?? doc.data()?["username"] as? String
                liveVerified=doc.exists && doc.data()?["isVerified"] as? Bool == true
            }
        }.onDisappear {identityListener?.remove();identityListener=nil}
    }
}

private extension String {var nilIfBlank:String? {trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? nil:self}}
