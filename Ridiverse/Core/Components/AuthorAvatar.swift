import SwiftUI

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

    var body: some View {
        HStack(spacing: 5) {
            Text("\(prefix)\(username)")
                .font(font)
                .foregroundColor(color)
                .lineLimit(1)
                .truncationMode(.tail)
            if isVerified {
                VerifiedBadge(size: 16)
            }
        }
    }
}
