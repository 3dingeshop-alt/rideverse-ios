import SwiftUI
import PhotosUI

/// Eigenes Profil: Stammdaten, Profilbild, Fahrzeuge, Moderation (nur Admin), Abmelden, Konto löschen.
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var selectedCategories: Set<VehicleCategory> = []
    @State private var avatarItem: PhotosPickerItem?
    @State private var confirmDelete = false
    @State private var myPosts:[Post]=[]
    @State private var showSettings=false
    @State private var myVideos: [ShortVideo] = []
    @ObservedObject private var uploads = VideoUploadStatus.shared
    @State private var showUsernameEditor = false
    @State private var usernameDraft = ""

    private let feedRepo = FeedRepository()

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            header(user)
                            ProfileMediaGrid(videos:ownVideos,posts:myPosts,own:true).padding(.top,12)
                            DisclosureGroup(isExpanded:$showSettings) {
                            VStack(alignment: .leading, spacing: 20) {
                                settingsHeading(featureText("Account","Account"))
                                NavigationLink {CommunityToolsView(mode:"name",user:user)} label:{settingsRow(icon:"pencil",title:featureText("Anzeigename ändern","Change display name"),subtitle:featureText("Einmal alle 24 Stunden","Once every 24 hours"))}.buttonStyle(.plain)
                                vehicleSection(user)
                                settingsHeading(featureText("Privatsphäre","Privacy"))
                                NavigationLink {CommunityToolsView(mode:"blocked")} label:{settingsRow(icon:"person.crop.circle.badge.xmark",title:featureText("Blockierte Nutzer","Blocked profiles"),subtitle:featureText("Blockierungen ansehen und aufheben","Review and remove blocks"))}.buttonStyle(.plain)
                                NavigationLink {
                                    PrivacySettingsView(user: user)
                                } label: {
                                    settingsRow(icon: "hand.raised", title: "Privatsphäre", subtitle: "Follower-Listen und Chat-Anfragen")
                                }
                                .buttonStyle(.plain)
                                settingsHeading(featureText("Nachrichten","Messages"))
                                NavigationLink {
                                    ChatListView()
                                } label: {
                                    settingsRow(icon: "paperplane", title: "Nachrichten", subtitle: "Deine Chats und Chat-Anfragen")
                                }
                                .buttonStyle(.plain)
                                settingsHeading(featureText("Rideverse Plus","Rideverse Plus"))
                                if user.isPlus {
                                    settingsRow(icon: "star.circle", title: "Rideverse Plus aktiv", subtitle: plusStatusLine(user))
                                    // Das Abo wird über Google Play abgerechnet (auf iOS gibt es keinen Kauf),
                                    // darum führt die Verwaltung dorthin und nicht zu Apple.
                                    Link(destination: URL(string: "https://play.google.com/store/account/subscriptions?package=com.scootverse.app")!) {
                                        settingsRow(icon: "gearshape", title: "Abo verwalten oder kündigen", subtitle: "Öffnet die Abo-Verwaltung bei Google Play")
                                    }
                                    .buttonStyle(.plain)
                                }
                                if !user.isPlus {
                                    settingsRow(icon: "star.circle", title: "Rideverse Plus", subtitle: "Das Abo lässt sich aktuell nur in der Android-App abschließen.")
                                    Text(featureText("Mit Plus: höhere Upload-Qualität · Videos bis 120 statt 30 Sekunden · unbegrenzt Videos schauen (kostenlos: 30 Videos in 30 Minuten) · Meldungen-Karte · früher Zugang zum kommenden KI-Feature", "With Plus: higher upload quality · videos up to 120 instead of 30 seconds · unlimited watching (free: 30 videos per 30 minutes) · reports map · early access to the upcoming AI feature"))
                                        .font(.footnote).foregroundColor(AppColor.onDarkMuted)
                                }
                                if user.canModerateReports {
                                settingsHeading(featureText("Moderation","Moderation"))
                                if user.role == .admin {
                                    NavigationLink { SafetyControlView() } label: {
                                        settingsRow(icon: "shield.checkered", title: featureText("SOS-Verwaltung", "SOS administration"), subtitle: featureText("Sicherheitsbereich und geprüfte Partner-Apps", "Safety settings and reviewed partner apps"))
                                    }.buttonStyle(.plain)
                                    NavigationLink { PartnerApplicationsView() } label: {
                                        settingsRow(icon: "puzzlepiece.extension", title: featureText("API-Anträge", "API applications"), subtitle: featureText("Drittanbieter-Apps mit Testvideo prüfen und freigeben", "Review and approve third-party apps with their test video"))
                                    }.buttonStyle(.plain)
                                }
                                // Gemeldete Inhalte: Admin und vom Admin ernannte Moderatoren.
                                if user.canModerateReports {
                                    NavigationLink { AdminView(reportsOnly: true) } label: {
                                        settingsRow(icon: "flag", title: "Gemeldete Inhalte", subtitle: "Videos, Kommentare, Nachrichten und Profile prüfen")
                                    }.buttonStyle(.plain)
                                }
                                if user.role == .admin {NavigationLink {CommunityToolsView(mode:"badges")} label:{settingsRow(icon:"rosette",title:featureText("Community-Abzeichen","Community badges"),subtitle:featureText("Eigene Abzeichen erstellen und verwalten","Create and manage custom badges"))}.buttonStyle(.plain)}
                                if user.role == .admin {
                                    NavigationLink {
                                        AdminView()
                                    } label: {
                                        settingsRow(icon: "checkmark.shield", title: "Moderation", subtitle: "Häkchen vergeben, Nutzer sperren")
                                    }
                                    .buttonStyle(.plain)
                                }
                                }
                                Divider().overlay(AppColor.onDarkMuted.opacity(0.2))
                                settingsHeading(featureText("Gefahrenzone","Danger zone"))
                                RidiverseSecondaryButton(title: "Ausloggen") { auth.logout() }
                                RidiverseSecondaryButton(title: auth.isDeletingAccount ? "Wird gelöscht …" : "Konto löschen", isEnabled: !auth.isDeletingAccount, isDestructive: true) {
                                    confirmDelete = true
                                }
                            }
                            .padding(.vertical,16)
                            } label:{Label(featureText("Einstellungen und Verwaltung","Settings and administration"),systemImage:"gearshape").font(.headline).foregroundColor(AppColor.onDark)}.padding(20).tint(AppColor.volt)
                        }
                    }
                    .onAppear {
                        selectedCategories = Set(user.vehicleCategories)
                    }
                    .task(id: user.uid) {
                        repeat {
                            if let videos = try? await feedRepo.getShortsByAuthor(uid: user.uid) { myVideos = videos }
                            if let posts=try? await feedRepo.getPostsByAuthor(uid:user.uid){myPosts=posts}
                            try? await Task.sleep(nanoseconds: 10_000_000_000)
                        } while !Task.isCancelled
                    }
                } else {
                    EmptyStateView(message: NSLocalizedString("Kein Profil geladen.", comment: ""))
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
        .alert(featureText("Atlas-ID ändern", "Change Atlas ID"), isPresented: $showUsernameEditor) {
            TextField("Atlas ID", text: $usernameDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") {
                Task { await auth.updateUsername(usernameDraft) }
            }
            .disabled(usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).count > 24)
        } message: {
            Text("3–24 Zeichen: Buchstaben, Zahlen, Punkt oder Unterstrich. Eine Änderung ist alle 14 Tage möglich.")
        }
    }

    private func header(_ user: User) -> some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.center,spacing:20) {
                VStack(alignment:.leading,spacing:8) {
                    UsernameLabel(username:user.username,isVerified:user.isVerified,font:.title2.bold(),color:.white,prefix:"",uid: user.uid)
                    Text("@"+user.username).font(.subheadline).foregroundColor(AppColor.onDarkMuted)
                    HStack(spacing:24) {
                        NavigationLink {FollowListView(ownerUid:user.uid,kind:"Follower")} label:{stat(user.followerCount,"Follower")}.buttonStyle(.plain)
                        NavigationLink {FollowListView(ownerUid:user.uid,kind:"Gefolgt")} label:{stat(user.followingCount,"Gefolgt")}.buttonStyle(.plain)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
                PhotosPicker(selection:$avatarItem,matching:.images) {
                    AuthorAvatar(avatarUrl:user.avatarUrl,username:user.username,size:80).overlay(alignment:.bottomTrailing){Image(systemName:"camera").font(.caption).padding(7).background(AppColor.surfaceDark,in:Circle())}
                }
            }
            CommunityBadgeRow(badges:user.profileBadges)
            let canChangeUsername = user.usernameChangedAtEpochMillis.map {
                $0 <= 0 || Date().timeIntervalSince1970 * 1000 >= Double($0 + usernameChangeCooldownMillis)
            } ?? true
            HStack(spacing: 8) {
            Button {
                usernameDraft = user.username
                showUsernameEditor = true
            } label: {
                Text(canChangeUsername ? featureText("Atlas-ID ändern", "Change Atlas ID") : featureText("Wieder änderbar am ", "Change again on ") + usernameChangeDate(user.usernameChangedAtEpochMillis))
                    .font(.footnote)
                    .foregroundColor(canChangeUsername ? AppColor.volt : Color.white.opacity(0.65))
                    .padding(.horizontal,12).padding(.vertical,8).background(AppColor.surfaceDarkAlt,in:Capsule())
            }
            .disabled(!canChangeUsername)
            if user.isPlus {
                Label("Plus", systemImage:"sparkles").font(.caption.weight(.semibold)).foregroundColor(AppColor.volt).padding(.horizontal,12).padding(.vertical,8).background(AppColor.surfaceDarkAlt,in:Capsule())
            }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal,20)
        .padding(.top,24)
        .padding(.bottom,20)
        .background(AppColor.heroGradientDark)
    }

    private func stat(_ count: Int64, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.headline).foregroundColor(.white)
            Text(NSLocalizedString(label, comment: "")).font(.caption).foregroundColor(Color.white.opacity(0.7))
        }
    }

    private func vehicleSection(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Meine Fahrzeuge")
                .font(.headline)
                .foregroundColor(AppColor.onDark)
            Text("Bestimmt deine Interessen im Feed und deine Fahrzeuge in der Garage.")
                .font(.footnote)
                .foregroundColor(AppColor.onDarkMuted)
            VehicleCategoryMultiSelectRow(selected: $selectedCategories)
            RidiverseSecondaryButton(title: "Speichern", isEnabled: !selectedCategories.isEmpty) {
                Task { await auth.updateVehicleCategories(Array(selectedCategories)) }
            }
        }
    }

    private var ownVideos: [ShortVideo] {
        let local = uploads.videos.filter { draft in
            draft.authorUid == auth.currentUser?.uid && !myVideos.contains(where: { $0.id == draft.id && ["ready", "failed"].contains($0.processingStatus) })
        }
        return (myVideos + local).reduce(into: [String: ShortVideo]()) { $0[$1.id] = $1 }.values.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    private var videosSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Meine Videos")
                .font(.headline)
                .foregroundColor(AppColor.onDark)
            ForEach(ownVideos.prefix(20)) { video in
                NavigationLink { OwnVideoDetailView(video: video) } label: {
                HStack {
                    Image(systemName: "play.rectangle.fill").foregroundColor(AppColor.cyan)
                    Text(video.caption.isEmpty ? "Video" : video.caption)
                        .lineLimit(1)
                        .foregroundColor(AppColor.onDark)
                    Spacer()
                    if video.processingStatus != "ready" {
                        Text(NSLocalizedString("upload_state_\(video.processingStatus)", comment: "Private upload status"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColor.volt)
                    }
                    Text("\(video.likeCount) â™¥").font(.caption).foregroundColor(AppColor.onDarkMuted)
                }
                .padding(12)
                .background(AppColor.surfaceDark)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }.buttonStyle(.plain)
            }
        }
    }

    private func settingsHeading(_ title:String)->some View {
        Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundColor(AppColor.onDarkMuted).padding(.top,8)
    }
    private func settingsRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundColor(AppColor.volt)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                // Titel kommen als String (teils schon übersetzt über featureText). NSLocalizedString
                // übersetzt die übrigen deutschen Schlüssel; Unbekanntes bleibt unverändert.
                Text(NSLocalizedString(title, comment: "")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onDark)
                Text(NSLocalizedString(subtitle, comment: "")).font(.caption).foregroundColor(AppColor.onDarkMuted)
            }
            Spacer()
        }
        .padding(14)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func plusStatusLine(_ user: User) -> String {
        guard let millis = user.plusExpiresAtEpochMillis else { return NSLocalizedString("Danke für deine Unterstützung!", comment: "") }
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let text = date.formatted(date: .abbreviated, time: .omitted)
        return user.plusAutoRenewing ? "Verlängert sich automatisch am \(text)" : "Gekündigt – Plus bleibt aktiv bis \(text)"
    }

    private func uploadAvatar(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 800) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        await auth.updateAvatar(jpegData: jpeg)
    }
}

private let usernameChangeCooldownMillis: Int64 = 14 * 24 * 60 * 60 * 1000

private func usernameChangeDate(_ changedAt: Int64?) -> String {
    guard let changedAt, changedAt > 0 else { return NSLocalizedString("in 14 Tagen", comment: "") }
    let date = Date(timeIntervalSince1970: Double(changedAt + usernameChangeCooldownMillis) / 1000)
    return date.formatted(date: .abbreviated, time: .omitted)
}
