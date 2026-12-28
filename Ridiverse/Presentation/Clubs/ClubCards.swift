import SwiftUI

/// Bild aus dem Netz, das seine Fläche füllt; ohne Adresse erscheint der Platzhalter.
struct ClubImage<Placeholder: View>: View {
    let url: String?
    @ViewBuilder let placeholder: () -> Placeholder

    var body: some View {
        Color.clear.overlay {
            if let url, let parsed = URL(string: url), !url.isEmpty {
                CachedAsyncImage(url: parsed, maxPixels: 1080) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { placeholder() }
                }
            } else {
                placeholder()
            }
        }
        .clipped()
        .contentShape(Rectangle())
    }
}

/// Zwischenbild ohne Titelbild: Verlauf in der Farbwelt mit dem RideVerse-Zeichen.
struct ClubCoverPlaceholder: View {
    var body: some View {
        ZStack {
            AppColor.surfaceElevated
            AppColor.brandGradient.opacity(0.28)
            GeometryReader { geo in
                RVClubMark()
                    .foregroundColor(AppColor.textPrimary.opacity(0.07))
                    .frame(width: geo.size.height * 1.3, height: geo.size.height * 1.3)
                    .rotationEffect(.degrees(-14))
                    .position(x: geo.size.width * 0.82, y: geo.size.height * 0.6)
            }
            VStack(spacing: RVSpacing.xs) {
                RVClubMark().foregroundColor(AppColor.textPrimary.opacity(0.9)).frame(width: 52, height: 52)
                Text("RideVerse").font(.caption2.weight(.heavy)).tracking(2).foregroundColor(AppColor.textSecondary)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Das RideVerse-Zeichen als einfarbige Schablone.
struct RVClubMark: View {
    var body: some View {
        Image("SplashMark").renderingMode(.template).resizable().scaledToFit()
    }
}

/// Rundes Logo: Bild des Clubs, sonst die Anfangsbuchstaben auf dem RideVerse-Zeichen.
struct ClubLogo: View {
    let club: Club
    var size: CGFloat = 48
    var body: some View {
        ClubImage(url: club.logoUrl) {
            ZStack {
                AppColor.surfaceElevated
                AppColor.brandGradient.opacity(0.35)
                RVClubMark().foregroundColor(AppColor.textPrimary.opacity(0.14)).padding(size * 0.1)
                Text(club.initials).font(.system(size: size * 0.36, weight: .heavy, design: .rounded)).foregroundColor(AppColor.textPrimary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Karte in „Beliebt“, „Neu“ und „In deiner Nähe“: Titelbild, überlappendes Logo, Name, Ort und Knopf.
struct ClubCard: View {
    let club: Club
    let state: ClubJoinState
    let join: () -> Void
    var width: CGFloat? = 272
    /// Beitritt läuft noch: sofort als Ergebnis anzeigen, mit kleinem Wartezeichen.
    var pending = false
    /// Kurze Begründung eines Vorschlags, z. B. „Passt zu: Simson“.
    var reason: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink { ClubDetailView(clubId: club.id) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ClubImage(url: club.coverUrl) { ClubCoverPlaceholder() }.frame(height: 136)
                    ClubLogo(club: club, size: 56)
                        .overlay(Circle().stroke(AppColor.surface, lineWidth: 3))
                        .padding(.leading, RVSpacing.m).padding(.top, -28)
                    Text(club.name).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        .padding(.horizontal, RVSpacing.m).padding(.top, RVSpacing.s)
                    Text([club.city, featureText("\(club.memberCount) Mitglieder", "\(club.memberCount) members")].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                        .padding(.horizontal, RVSpacing.m)
                    if let reason {
                        Label(reason, systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundColor(AppColor.accent).lineLimit(1)
                            .padding(.horizontal, RVSpacing.m).padding(.top, RVSpacing.xs)
                    }
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: RVSpacing.s) {
                badge
                if pending { ProgressView().tint(AppColor.accent).scaleEffect(0.8) }
            }
            .padding(RVSpacing.m)
        }
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    @ViewBuilder private var badge: some View {
        switch state {
        case .canJoin: pill(featureText("Beitreten", "Join"), filled: true)
        case .canRequest: pill(featureText("Anfragen", "Request"), filled: false)
        case .requested: Text(featureText("Angefragt", "Requested")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary).padding(.vertical, 8)
        case .member: Text(featureText("Mitglied", "Member")).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent).padding(.vertical, 8)
        }
    }

    private func pill(_ title: String, filled: Bool) -> some View {
        Button(action: join) {
            Text(title).font(.subheadline.weight(.bold)).foregroundColor(filled ? AppColor.onBrand : AppColor.textPrimary)
                .padding(.horizontal, RVSpacing.l).padding(.vertical, 8)
                .background(filled ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(AppColor.surfaceElevated), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
    }
}
