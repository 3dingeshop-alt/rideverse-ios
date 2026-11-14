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

    var body: some View {
        ScrollView {
            if let user = auth.currentUser {
                VStack(spacing: 0) {
                    RVSectionHeader(title: featureText("Unterwegs", "On the road"))
                    RVGroup {
                        NavigationLink { SafetyRideView(vm: safety).task { await safety.refresh() } } label: {
                            RVListRow(icon: "figure.outdoor.cycle", title: featureText("Fahrt & Sturzerkennung", "Ride & fall detection"), subtitle: featureText("Fahrt starten, Sturzerkennung, Sturztest", "Start a ride, fall detection, fall test"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { RideLogView() } label: {
                            RVListRow(icon: "chart.xyaxis.line", title: featureText("Meine Fahrten", "My rides"), subtitle: featureText("Strecke, Dauer und Geschwindigkeit", "Distance, duration and speed"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { FriendsMapView() } label: {
                            RVListRow(icon: "person.2", title: featureText("Freunde-Karte", "Friends map"), subtitle: featureText("Standort zeitlich begrenzt mit Freunden teilen", "Share your location with friends for a limited time"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { HazardsView() } label: {
                            RVListRow(icon: "exclamationmark.triangle", title: featureText("Meldungen", "Reports"), subtitle: featureText("Gefahren und Hindernisse – nur im Stand", "Hazards and obstacles – only while stationary"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { MobilityMapView() } label: {
                            RVListRow(icon: "fuelpump", title: featureText("In deiner Nähe", "Nearby"), subtitle: featureText("Tankstellen und Ladestationen", "Fuel and charging stations"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("Nachrichten", "Messages"))
                    RVGroup {
                        NavigationLink { ChatListView() } label: {
                            RVListRow(icon: "paperplane", title: featureText("Nachrichten", "Messages"), subtitle: featureText("Deine Chats und Chat-Anfragen", "Your chats and chat requests"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("KI & Hilfe", "AI & help"))
                    RVGroup {
                        NavigationLink { AiChatView() } label: {
                            RVListRow(icon: "sparkles", title: featureText("KI-Assistent", "AI assistant"), subtitle: featureText("Fragen zu Fahrzeug und Technik, Bilddiagnose mit Plus", "Questions about your vehicle and tech, image diagnosis with Plus"), badge: featureText("Neu", "New"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { HelpView() } label: {
                            RVListRow(icon: "questionmark.circle", title: featureText("Hilfe & Über RideVerse", "Help & about RideVerse"), subtitle: featureText("App erklärt, Nutzungsbedingungen, Datenschutz", "App explained, terms, privacy"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("Konto", "Account"))
                    RVGroup {
                        NavigationLink { CommunityToolsView(mode: "name", user: user) } label: {
                            RVListRow(icon: "pencil", title: featureText("Anzeigename ändern", "Change display name"), subtitle: featureText("Einmal alle 24 Stunden", "Once every 24 hours"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { VehicleInterestsView() } label: {
                            RVListRow(icon: "scooter", title: featureText("Meine Fahrzeuge", "My vehicles"), subtitle: featureText("Interessen im Feed und Fahrzeuge in der Garage", "Feed interests and garage vehicles"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { PlusStatusView(user: user) } label: {
                            RVListRow(icon: "sparkles", title: "Rideverse Plus", subtitle: user.isPlus ? featureText("Aktiv", "Active") : featureText("Vorteile ansehen", "See benefits"))
                        }.buttonStyle(.plain)
                    }

                    RVSectionHeader(title: featureText("Privatsphäre", "Privacy"))
                    RVGroup {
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
                        Picker(featureText("Darstellung", "Appearance"), selection: $appearance) {
                            ForEach(AppearanceSetting.allCases) { option in Text(option.title).tag(option.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        .padding(RVSpacing.m)
                    }

                    if user.canModerateReports {
                        RVSectionHeader(title: featureText("Verwaltung", "Administration"))
                        RVGroup {
                            NavigationLink { AdminView(reportsOnly: true) } label: {
                                RVListRow(icon: "flag", title: featureText("Gemeldete Inhalte", "Reported content"), subtitle: featureText("Videos, Kommentare, Nachrichten und Profile prüfen", "Review videos, comments, messages and profiles"))
                            }.buttonStyle(.plain)
                            RVDivider()
                            NavigationLink { HazardModerationView() } label: {
                                RVListRow(icon: "exclamationmark.triangle", title: featureText("Meldungen moderieren", "Moderate reports"), subtitle: featureText("Gefahrenmeldungen mit Text, Bild und Standort prüfen", "Review hazard reports with text, image and location"))
                            }.buttonStyle(.plain)
                            if user.role == .admin {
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
                                    RVListRow(icon: "shield.checkered", title: featureText("SOS-Verwaltung", "SOS administration"), subtitle: featureText("Sicherheitsbereich und geprüfte Partner-Apps", "Safety settings and reviewed partner apps"))
                                }.buttonStyle(.plain)
                                RVDivider()
                                NavigationLink { PartnerApplicationsView() } label: {
                                    RVListRow(icon: "puzzlepiece.extension", title: featureText("API-Anträge", "API applications"), subtitle: featureText("Drittanbieter-Apps mit Testvideo prüfen", "Review third-party apps with their test video"))
                                }.buttonStyle(.plain)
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
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Menü", "Menu"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(featureText("Wirklich ausloggen?", "Log out now?"), isPresented: $confirmLogout, titleVisibility: .visible) {
            Button(featureText("Ausloggen", "Log out"), role: .destructive) { auth.logout() }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(featureText("Konto endgültig löschen?", "Delete account permanently?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(featureText("Konto löschen", "Delete account"), role: .destructive) { Task { await auth.deleteAccount() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Dein Profil, alle deine Videos und Beiträge, deine Kommentare, dein Profilbild und deine Follower-Beziehungen werden sofort und unwiderruflich gelöscht.", "Your profile, all videos and posts, comments, profile picture and follower relationships are deleted immediately and permanently."))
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
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Meine Fahrzeuge", "My vehicles"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { selected = Set(auth.currentUser?.vehicleCategories ?? []) }
    }
}

/// Plus-Status und Vorteile (früher im aufklappbaren Profilbereich).
struct PlusStatusView: View {
    let user: User

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                HStack(spacing: RVSpacing.m) {
                    Image(systemName: "sparkles").font(.title2).foregroundColor(AppColor.onBrand)
                        .frame(width: 48, height: 48).background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.isPlus ? featureText("Rideverse Plus aktiv", "Rideverse Plus active") : "Rideverse Plus").font(.headline).foregroundColor(AppColor.textPrimary)
                        Text(statusLine).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
                Text(featureText("Mit Plus: höhere Upload-Qualität · Videos bis 120 statt 30 Sekunden · unbegrenzt Videos schauen (kostenlos: 30 Videos in 30 Minuten) · Meldungen-Karte · früher Zugang zum kommenden KI-Feature", "With Plus: higher upload quality · videos up to 120 instead of 30 seconds · unlimited watching (free: 30 videos per 30 minutes) · reports map · early access to the upcoming AI feature"))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                if user.isPlus {
                    // Das Abo wird über Google Play abgerechnet (auf iOS gibt es keinen Kauf).
                    Link(destination: URL(string: "https://play.google.com/store/account/subscriptions?package=com.scootverse.app")!) {
                        Text(featureText("Abo verwalten oder kündigen", "Manage or cancel subscription")).font(.headline).foregroundColor(AppColor.textPrimary)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
                    }
                } else {
                    Text(featureText("Das Abo lässt sich aktuell nur in der Android-App abschließen.", "The subscription can currently only be purchased in the Android app."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
            }
            .rvCard()
            .padding(RVSpacing.l)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle("Rideverse Plus")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusLine: String {
        guard user.isPlus else { return featureText("Nicht aktiv", "Not active") }
        guard let millis = user.plusExpiresAtEpochMillis else { return featureText("Danke für deine Unterstützung!", "Thanks for your support!") }
        let text = Date(timeIntervalSince1970: TimeInterval(millis) / 1000).formatted(date: .abbreviated, time: .omitted)
        return user.plusAutoRenewing ? featureText("Verlängert sich automatisch am ", "Renews automatically on ") + text : featureText("Gekündigt – Plus bleibt aktiv bis ", "Cancelled – Plus stays active until ") + text
    }
}
