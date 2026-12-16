import SwiftUI

/// ☰-Menü des eigenen Profils. Bündelt alle Einstellungen und die Unterwegs-Funktionen
/// (früher „Mehr“ im SOS-Bereich bzw. aufklappbarer Bereich unter dem Profil). Keine Funktion entfällt;
/// Verwaltungseinträge erscheinen weiterhin nur mit den bisherigen Rechten.
struct ProfileMenuView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var safety = SafetyViewModel()
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.system.rawValue
    @State private var confirmDelete = false
    @State private var confirmLogout = false
    @State private var passwordReauthInput = ""
    /// Nur gesetzt, wenn der Server das Prüfen erlaubt (Zweitaktkalender, Admin, offizielles Konto).
    @State private var pendingEventVideos: [EventVideo]?
    /// Solange das Menü offen ist, bleibt die Tab-Leiste ausgeblendet (auch auf den Unterseiten).
    @StateObject private var hidesTabBar = TabBarHider()

    var body: some View {
        ScrollView {
            if let user = auth.currentUser {
                VStack(spacing: 0) {
                    // V3: wie die WhatsApp-Einstellungen – wenige, sinnvoll gebündelte Gruppen statt vieler Einzelzeilen.
                    // Keine Funktion entfällt; nur Reihenfolge und Gruppierung sind neu.
                    RVSectionHeader(title: featureText("Konto", "Account"))
                    RVGroup {
                        NavigationLink { AccountStatusView() } label: {
                            RVListRow(icon: "checkmark.seal", title: featureText("Kontostatus", "Account status"), subtitle: featureText("Gut, mittel, schlecht oder gesperrt", "Good, fair, poor or blocked"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { CommunityToolsView(mode: "name", user: user) } label: {
                            RVListRow(icon: "pencil", title: featureText("Anzeigename ändern", "Change display name"), subtitle: featureText("Einmal alle 24 Stunden", "Once every 24 hours"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { DevicesView() } label: {
                            RVListRow(icon: "iphone", title: featureText("Geräte & Sitzungen", "Devices & sessions"), subtitle: featureText("Wo du angemeldet bist", "Where you are signed in"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { DataExportView() } label: {
                            RVListRow(icon: "square.and.arrow.down", title: featureText("Daten exportieren", "Export data"), subtitle: featureText("Auszug deiner Daten als Datei", "Extract of your data as a file"))
                        }.buttonStyle(.plain)
                        if PasswordAccount.exists {
                            RVDivider()
                            NavigationLink { ChangePasswordView() } label: {
                                RVListRow(icon: "key", title: featureText("Passwort ändern", "Change password"), subtitle: featureText("Ohne erneute Anmeldung", "No need to sign in again"))
                            }.buttonStyle(.plain)
                        }
                        RVDivider()
                        NavigationLink { VehicleInterestsView() } label: {
                            RVListRow(icon: "scooter", title: featureText("Meine Fahrzeuge", "My vehicles"), subtitle: featureText("Interessen im Feed und Fahrzeuge in der Garage", "Feed interests and garage vehicles"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { WorkshopView() } label: {
                            RVListRow(icon: "wrench.and.screwdriver", title: featureText("Werkstatt", "Workshop"), subtitle: featureText("Garage und Reparatur", "Garage and repair"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { DealsView() } label: {
                            RVListRow(icon: "gift", title: featureText("Partner-Deals", "Partner deals"), subtitle: featureText("Rabattcodes und Vorteile unserer Partner", "Discount codes and perks from our partners"))
                        }.buttonStyle(.plain)
                        // Kein Spendenlink unter iOS: App Store Richtlinie 3.1.1 erlaubt Zahlungen nur per In-App-Kauf.
                    }

                    RVSectionHeader(title: featureText("Nachrichten & Privatsphäre", "Messages & privacy"))
                    RVGroup {
                        NavigationLink { ChatListView() } label: {
                            RVListRow(icon: "paperplane", title: featureText("Nachrichten", "Messages"), subtitle: featureText("Deine Chats und Chat-Anfragen", "Your chats and chat requests"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { NotificationSettingsView() } label: {
                            RVListRow(icon: "bell", title: featureText("Benachrichtigungen", "Notifications"), subtitle: featureText("Wähle, welche Meldungen du bekommst", "Choose which alerts you get"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { PrivacySettingsView(user: user) } label: {
                            RVListRow(icon: "hand.raised", title: featureText("Privatsphäre", "Privacy"), subtitle: featureText("Follower-Listen und Chat-Anfragen", "Follower lists and chat requests"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { CommunityToolsView(mode: "blocked") } label: {
                            RVListRow(icon: "person.crop.circle.badge.xmark", title: featureText("Blockierte Nutzer", "Blocked profiles"), subtitle: featureText("Blockierungen ansehen und aufheben", "Review and remove blocks"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("Darstellung", "Appearance"))
                    RVGroup {
                        AppLanguageRow()
                        RVDivider()
                        NavigationLink { AppIconPickerView() } label: {
                            RVListRow(icon: "app.badge", title: featureText("App-Symbol", "App icon"), subtitle: featureText("Sechs Symbole zur Auswahl", "Six icons to choose from"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        Picker(featureText("Darstellung", "Appearance"), selection: $appearance) {
                            ForEach(AppearanceSetting.allCases) { option in Text(option.title).tag(option.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        .padding(RVSpacing.m)
                        RVDivider()
                        NavigationLink { ColorWorldView() } label: {
                            RVListRow(icon: "paintpalette", title: featureText("Farbwelt", "Color world"), subtitle: featureText("Vorschläge oder eigene Farbe", "Presets or your own color"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("Hilfe & Community", "Help & community"))
                    RVGroup {
                        Link(destination: URL(string: "https://apps.apple.com/app/id6843670410?action=write-review")!) {
                            RVListRow(icon: "star", title: featureText("App bewerten", "Rate the app"), subtitle: featureText("Im App Store", "In the App Store"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        Link(destination: URL(string: "https://whatsapp.com/channel/0029VbDt6zm17EmtQdLfk83W")!) {
                            RVListRow(
                                icon: "bubble.left.and.bubble.right",
                                title: featureText("WhatsApp-Kanal", "WhatsApp channel"),
                                subtitle: featureText("Updates, Ausfälle und Abstimmungen", "Updates, outages and polls")
                            )
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { SafetyPermissionsView() } label: {
                            RVListRow(icon: "bell.badge", title: featureText("Sicherheit einrichten", "Set up safety"), subtitle: featureText("Berechtigungen vor der Fahrt prüfen", "Check permissions before riding"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { FeedbackView() } label: {
                            RVListRow(icon: "text.bubble", title: "Feedback", subtitle: featureText("Idee, Problem oder Lob senden", "Send an idea, problem or praise"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { HelpView() } label: {
                            RVListRow(icon: "questionmark.circle", title: featureText("Hilfe & Über RideVerse", "Help & about RideVerse"), subtitle: featureText("App erklärt, Nutzungsbedingungen, Datenschutz", "App explained, terms, privacy"))
                        }.buttonStyle(.plain)
                    }

                    if user.canModerateReports || pendingEventVideos != nil {
                        RVSectionHeader(title: featureText("Verwaltung", "Administration"))
                        RVGroup {
                            if let pending = pendingEventVideos {
                                NavigationLink { EventVideoReviewView() } label: {
                                    RVListRow(icon: "checkmark.seal", title: featureText("Videos prüfen", "Review videos"), subtitle: featureText("Zu Zweitakt-Treffen eingereicht: ", "Submitted for two-stroke events: ") + "\(pending.count)")
                                }.buttonStyle(.plain)
                                if user.canModerateReports { RVDivider() }
                            }
                            if user.canModerateReports {
                            NavigationLink { ModerationAssistantView() } label: {
                                RVListRow(icon: "sparkles", title: featureText("KI-Vorprüfung", "AI review"), subtitle: featureText("Uploads, Meldungen und deine Korrekturen", "Uploads, reports and your corrections"))
                            }.buttonStyle(.plain)
                            RVDivider()
                            NavigationLink { AdminView(reportsOnly: true) } label: {
                                RVListRow(icon: "flag", title: featureText("Gemeldete Inhalte", "Reported content"), subtitle: featureText("Videos, Kommentare, Nachrichten und Profile prüfen", "Review videos, comments, messages and profiles"))
                            }.buttonStyle(.plain)
                            if user.role == .admin {
                                RVDivider()
                                NavigationLink { UnblockRequestsView() } label: {
                                    RVListRow(icon: "lock.open", title: featureText("Freischaltanträge", "Unblock requests"), subtitle: featureText("Gesperrte Konten prüfen", "Review restricted accounts"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { AiWishReviewView() } label: {
                                    RVListRow(icon: "lightbulb", title: featureText("Vorschläge prüfen", "Review suggestions"), subtitle: featureText("Community-Vorschläge prüfen und beantworten", "Review and answer community suggestions"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { SponsorAdminView() } label: {
                                    RVListRow(icon: "megaphone", title: featureText("Sponsoren", "Sponsors"), subtitle: featureText("Sponsor-Konten anlegen und sperren", "Create and suspend sponsor accounts"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { AdminView() } label: {
                                    RVListRow(icon: "checkmark.shield", title: featureText("Moderation", "Moderation"), subtitle: featureText("Häkchen vergeben, Nutzer sperren", "Verify and suspend accounts"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { CommunityToolsView(mode: "badges") } label: {
                                    RVListRow(icon: "rosette", title: featureText("Community-Abzeichen", "Community badges"), subtitle: featureText("Eigene Abzeichen erstellen und verwalten", "Create and manage custom badges"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { SafetyControlView() } label: {
                                    RVListRow(icon: "shield.checkered", title: featureText("SOS-Verwaltung", "SOS administration"), subtitle: featureText("Sicherheitsbereich freischalten und verwalten", "Enable and manage safety features"))
                                }.buttonStyle(.plain)
                            }
                            }
                        }
                    }

                    RVSectionHeader(title: featureText("Abmelden", "Sign out"))
                    RVGroup {
                        Button { confirmLogout = true } label: {
                            RVListRow(icon: "rectangle.portrait.and.arrow.right", title: featureText("Ausloggen", "Log out"), tint: AppColor.textSecondary, showsChevron: false)
                        }.buttonStyle(.plain)
                        RVDivider()
                        Button { confirmDelete = true } label: {
                            RVListRow(icon: "trash", title: auth.isDeletingAccount ? featureText("Wird gelöscht …", "Deleting …") : featureText("Konto löschen", "Delete account"), tint: AppColor.error, showsChevron: false)
                        }.buttonStyle(.plain).disabled(auth.isDeletingAccount)
                    }
                    .padding(.bottom, RVSpacing.xxl)
                }
            }
        }
        .background(RVBackdrop())
        .task { pendingEventVideos = try? await EventVideoRepository().pending() }
        .navigationTitle(featureText("Menü", "Menu"))
        .navigationBarTitleDisplayMode(.inline)
        // Alert (mittig) statt Aktionsblatt: das Blatt erschien ganz oben am Bildschirmrand.
        .alert(featureText("Wirklich ausloggen?", "Log out now?"), isPresented: $confirmLogout) {
            Button(featureText("Ausloggen", "Log out"), role: .destructive) { auth.logout() }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(featureText("Konto endgültig löschen?", "Delete account permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(featureText("Konto löschen", "Delete account"), role: .destructive) { Task { await auth.deleteAccount() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Dein Profil, alle deine Videos und Beiträge, deine Kommentare, dein Profilbild und deine Follower-Beziehungen werden sofort und unwiderruflich gelöscht.", "Your profile, all videos and posts, comments, profile picture and follower relationships are deleted immediately and permanently."))
        }
        .alert(featureText("Passwort bestätigen", "Confirm password"), isPresented: $auth.showPasswordReauthPrompt) {
            SecureField(featureText("Passwort", "Password"), text: $passwordReauthInput)
            Button(featureText("Bestätigen", "Confirm")) { auth.submitPasswordReauth(passwordReauthInput); passwordReauthInput = "" }
                .disabled(passwordReauthInput.isEmpty)
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { auth.cancelPasswordReauth(); passwordReauthInput = "" }
        } message: {
            Text(featureText("Aus Sicherheitsgründen brauchen wir dein Passwort noch einmal, um dein Konto zu löschen.", "For security, we need your password once more to delete your account."))
        }
    }
}

/// Fahrzeug-Interessen (früher im aufklappbaren Profilbereich).
struct VehicleInterestsView: View {
    @EnvironmentObject var auth: AuthViewModel
    @State private var selected: Set<VehicleCategory> = []

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.l) {
            Text(featureText("Bestimmt deine Interessen im Feed und deine Fahrzeuge in der Garage.", "Defines your feed interests and your garage vehicles."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            VehicleCategoryMultiSelectRow(selected: $selected)
            RidiversePrimaryButton(title: "Speichern", isEnabled: !selected.isEmpty) {
                Task { await auth.updateVehicleCategories(Array(selected)) }
            }
            Spacer()
        }
        .padding(RVSpacing.l)
        .background(RVBackdrop())
        .navigationTitle(featureText("Meine Fahrzeuge", "My vehicles"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { selected = Set(auth.currentUser?.vehicleCategories ?? []) }
    }
}

/// Creator-Freischaltung für längere Videos. Es gibt dafür keinen Kauf und kein Abo.
struct CreatorAccessView: View {
    let user: User

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                HStack(spacing: RVSpacing.m) {
                    Image(systemName: "sparkles").font(.title2).foregroundColor(AppColor.onBrand)
                        .frame(width: 48, height: 48).background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("Längere Videos", "Longer videos")).font(.headline).foregroundColor(AppColor.textPrimary)
                        Text(user.longVideoEligible ? featureText("Freigeschaltet", "Unlocked") : featureText("Noch nicht freigeschaltet", "Not unlocked yet")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
                Text(featureText("Bis zu 120 Sekunden werden automatisch freigeschaltet, wenn du mindestens 50 Follower hast, deine Videos im Schnitt mindestens 10 Likes haben und dein Konto mindestens 7 Tage alt ist.", "Up to 120 seconds unlock automatically with at least 50 followers, an average of at least 10 likes per video and an account at least 7 days old."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                if !user.longVideoEligible {
                    Text(featureText("Deine Follower: ", "Your followers: ") + "\(user.followerCount) / 50")
                        .font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                }
            }
            .rvCard()
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Längere Videos", "Longer videos"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
