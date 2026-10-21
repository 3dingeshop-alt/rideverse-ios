import SwiftUI
import PhotosUI

/// Eigenes Profil: Stammdaten, Profilbild, Fahrzeuge, Moderation (nur Admin), Abmelden, Konto löschen.
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var selectedCategories: Set<VehicleCategory> = []
    @State private var avatarItem: PhotosPickerItem?
    @State private var confirmDelete = false
    @State private var myVideos: [ShortVideo] = []

    private let feedRepo = FeedRepository()

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            header(user)
                            VStack(alignment: .leading, spacing: 20) {
                                vehicleSection(user)
                                if !myVideos.isEmpty { videosSection }
                                NavigationLink {
                                    ChatListView()
                                } label: {
                                    settingsRow(icon: "paperplane.fill", title: "Nachrichten", subtitle: "Deine Chats und Chat-Anfragen")
                                }
                                .buttonStyle(.plain)
                                if user.role == .admin {
                                    NavigationLink {
                                        AdminView()
                                    } label: {
                                        settingsRow(icon: "checkmark.shield", title: "Moderation", subtitle: "Häkchen vergeben, Nutzer sperren")
                                    }
                                    .buttonStyle(.plain)
                                }
                                if user.isPlus {
                                    settingsRow(icon: "star.circle.fill", title: "Ridiverse Plus aktiv", subtitle: plusStatusLine(user))
                                    // Das Abo wird über Google Play abgerechnet (auf iOS gibt es keinen Kauf),
                                    // darum führt die Verwaltung dorthin und nicht zu Apple.
                                    Link(destination: URL(string: "https://play.google.com/store/account/subscriptions?package=com.scootverse.app")!) {
                                        settingsRow(icon: "gearshape", title: "Abo verwalten oder kündigen", subtitle: "Öffnet die Abo-Verwaltung bei Google Play")
                                    }
                                    .buttonStyle(.plain)
                                }
                                if !user.isPlus {
                                    settingsRow(icon: "star.circle", title: "Ridiverse Plus", subtitle: "Das Abo lässt sich aktuell nur in der Android-App abschließen.")
                                }
                                RidiverseSecondaryButton(title: "Ausloggen") { auth.logout() }
                                RidiverseSecondaryButton(title: auth.isDeletingAccount ? "Wird gelöscht …" : "Konto löschen", isEnabled: !auth.isDeletingAccount, isDestructive: true) {
                                    confirmDelete = true
                                }
                            }
                            .padding(20)
                        }
                    }
                    .onAppear {
                        selectedCategories = Set(user.vehicleCategories)
                    }
                    .task(id: user.uid) {
                        myVideos = (try? await feedRepo.getShortsByAuthor(uid: user.uid)) ?? []
                    }
                } else {
                    EmptyStateView(message: "Kein Profil geladen.")
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .toast($auth.toastMessage, isError: true)
        .confirmationDialog("Konto endgültig löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Konto löschen", role: .destructive) {
                Task { await auth.deleteAccount() }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein Profil, alle deine Videos und Beiträge, deine Kommentare, dein Profilbild und deine Follower-Beziehungen werden sofort und unwiderruflich gelöscht.")
        }
        .onChange(of: avatarItem) { item in
            Task { await uploadAvatar(item) }
        }
    }

    private func header(_ user: User) -> some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $avatarItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 96)
                    Image(systemName: "camera.fill")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.onDark)
                        .frame(width: 26, height: 26)
                        .background(AppColor.surfaceDark)
                        .clipShape(Circle())
                }
            }
            UsernameLabel(username: user.username, isVerified: user.isVerified, font: .title2.bold(), color: .white, prefix: "")
            Text(user.email)
                .font(.footnote)
                .foregroundColor(Color.white.opacity(0.7))
            HStack(spacing: 28) {
                stat(user.followerCount, "Follower")
                stat(user.followingCount, "Gefolgt")
            }
            if user.isPlus {
                RidiverseChip(title: "Plus", isSelected: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.bottom, 28)
        .background(AppColor.heroGradientDark)
    }

    private func stat(_ count: Int64, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.headline).foregroundColor(.white)
            Text(label).font(.caption).foregroundColor(Color.white.opacity(0.7))
        }
    }

    private func vehicleSection(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Meine Fahrzeuge")
                .font(.headline)
                .foregroundColor(AppColor.onDark)
            Text("Bestimmt, was dir im Feed, im Shop und in der Garage vorrangig angezeigt wird.")
                .font(.footnote)
                .foregroundColor(AppColor.onDarkMuted)
            VehicleCategoryMultiSelectRow(selected: $selectedCategories)
            RidiverseSecondaryButton(title: "Speichern", isEnabled: !selectedCategories.isEmpty) {
                Task { await auth.updateVehicleCategories(Array(selectedCategories)) }
            }
        }
    }

    private var videosSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meine Videos")
                .font(.headline)
                .foregroundColor(AppColor.onDark)
            ForEach(myVideos.prefix(10)) { video in
                HStack {
                    Image(systemName: "play.rectangle.fill").foregroundColor(AppColor.cyan)
                    Text(video.caption.isEmpty ? "Video" : video.caption)
                        .lineLimit(1)
                        .foregroundColor(AppColor.onDark)
                    Spacer()
                    Text("\(video.likeCount) ♥").font(.caption).foregroundColor(AppColor.onDarkMuted)
                }
                .padding(12)
                .background(AppColor.surfaceDark)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func settingsRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundColor(AppColor.volt)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onDark)
                Text(subtitle).font(.caption).foregroundColor(AppColor.onDarkMuted)
            }
            Spacer()
        }
        .padding(14)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func plusStatusLine(_ user: User) -> String {
        guard let millis = user.plusExpiresAtEpochMillis else { return "Danke für deine Unterstützung!" }
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let text = date.formatted(date: .abbreviated, time: .omitted)
        return user.plusAutoRenewing ? "Verlängert sich automatisch am \(text)" : "Gekündigt – Plus bleibt aktiv bis \(text)"
    }

    private func uploadAvatar(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 800) else {
            auth.toastMessage = "Das Bild konnte nicht geladen werden."
            return
        }
        await auth.updateAvatar(jpegData: jpeg)
    }
}
