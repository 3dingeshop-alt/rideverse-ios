import SwiftUI
import MapKit

enum AppTab: Hashable {
    case feed
    case map
    case garage
    case zweitakt
    case inbox
    case profile
}

/// Merkt sich den offenen Tab über einen Neuaufbau der Oberfläche hinweg (nur im Speicher, nicht gespeichert).
enum TabMemory { static var last: AppTab = .feed }

/// Navigationsweiche: zuerst die Simson-Splash-Animation, dann je nach Anmeldestatus Login oder
/// die Haupt-TabView (Feed, Garage, Reparatur, Shop, Profil).
struct RootView: View {
    @ObservedObject private var rideMonitor = RideSafetyMonitor.shared
    @EnvironmentObject var auth: AuthViewModel
    @Environment(\.openURL) private var openURL
    @State private var pendingInviteCode: String?
    @State private var inviteSheet: InviteSheetItem?
    @StateObject private var updateNotice = UpdateNoticeViewModel()
    @StateObject private var legalConsent = LegalConsentViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var splashFinished = false
    @ObservedObject private var startup=StartupReadiness.shared
    /// Beim Farbwechsel baut sich die Oberfläche neu auf; der zuletzt offene Tab wird dabei wiederhergestellt.
    @State private var selectedTab: AppTab = TabMemory.last
    @State private var keyboardVisible = false
    @State private var tutorialNeeded=false
    @State private var sosMailNoticeNeeded=false
    /// Fahrer-Vorschläge kommen erst, wenn keine Einführung, kein Hinweis, kein Alarm und keine Fahrt im Weg ist.
    private var riderSuggestionsAllowed:Bool {
        guard splashFinished, !tutorialNeeded, !sosMailNoticeNeeded, !adventIntroVisible else { return false }
        guard !legalConsent.mustAccept, !updateNotice.mustUpdate, suspension.user == nil else { return false }
        return rideSafety.countdownEndsAt == nil && receivedSafety.incidentId == nil && !rideMonitor.rideActive
    }
    @State private var sosRequest = 0
    @ObservedObject private var contactRouter = SafetyContactRouter.shared
    @ObservedObject private var clubLink = ClubLinkRouter.shared
    @State private var adventIntroDismissed=false
    /// Einführungsfenster zum Adventskalender: einmal je Konto (auch geräteübergreifend), erst nach dem Tutorial.
    private var adventIntroVisible:Bool { FeatureSwitch.advent && !adventIntroDismissed && auth.currentUser != nil && auth.currentUser?.adventIntroV2SeenAt == nil && !tutorialNeeded && splashFinished && !auth.isCheckingSession && !auth.needsEmailVerification && !legalConsent.mustAccept && !updateNotice.mustUpdate && suspension.user==nil && rideSafety.countdownEndsAt==nil && receivedSafety.incidentId==nil && !rideMonitor.rideActive }
    private var tutorialVisible:Bool { tutorialNeeded && splashFinished && auth.currentUser != nil && !auth.isCheckingSession && !auth.needsEmailVerification && !legalConsent.mustAccept && !updateNotice.mustUpdate && suspension.user==nil && rideSafety.countdownEndsAt==nil && receivedSafety.incidentId==nil && !rideMonitor.rideActive }
    @ObservedObject private var suspension = SuspensionNotice.shared
    @ObservedObject private var contentLinks=ContentLinkRouter.shared
    @ObservedObject private var receivedSafety=ReceivedSafetyRouter.shared
    @ObservedObject private var safetyNotifications = SafetyNotificationRouter.shared
    @ObservedObject private var adventNotifications = AdventNotificationRouter.shared
    @ObservedObject private var rideSafety = RideSafetyMonitor.shared
    @State private var tabBarHeight: CGFloat = 0
    @ObservedObject private var coffee = CoffeeStore.shared
    @ObservedObject private var tabBarVisibility = TabBarVisibility.shared

    private func openSOS() {
        // SOS wartet nie auf eine Startanimation.
        splashFinished = true
        selectedTab = .map
        sosRequest += 1
    }

    private func dismissSosNotice() {
        if let uid=auth.currentUser?.uid { UserDefaults.standard.set(true,forKey:SosMailNotice.key(uid)) }
        sosMailNoticeNeeded=false
    }

    var body: some View {
        ZStack {
            if auth.isCheckingSession {
                ZStack {
                    AppColor.background.ignoresSafeArea()
                    VStack(spacing:RVSpacing.m) {
                        ProgressView().tint(AppColor.accent)
                        Text(featureText("Anmeldung wird geladen …","Loading your account …")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
            } else if auth.needsEmailVerification {
                EmailVerificationView()
            } else if auth.currentUser != nil {
                signedInContent
            } else {
                LoginView()
            }
            if auth.currentUser != nil { coffeeLayer.zIndex(3) }
            if !splashFinished {
                SplashView(contentReady:!auth.isCheckingSession && (auth.currentUser==nil || startup.ready)) {
                    withAnimation(.easeOut(duration:0.25)){splashFinished=true}
                }.zIndex(4)
            }
            if let suspended = suspension.user { SuspensionNoticeView(user:suspended).zIndex(20) }
            if tutorialVisible {
                ExperienceTutorial {
                    if let uid=auth.currentUser?.uid {UserDefaults.standard.set(true,forKey:"experience-61-"+uid)}
                    tutorialNeeded=false
                }.zIndex(5)
            }
            // Einmalige Ankündigung zum Ende der SOS-E-Mails; nie über Zustimmung, Tutorial, Alarm oder Fahrt.
            if sosMailNoticeNeeded && splashFinished && !tutorialNeeded && auth.currentUser != nil && !auth.needsEmailVerification && !legalConsent.mustAccept
                && rideSafety.countdownEndsAt == nil && !rideMonitor.rideActive {
                SosMailNoticeView(openContacts: { dismissSosNotice(); openSOS() }, done: { dismissSosNotice() }).zIndex(5)
            }
            if adventIntroVisible {
                AdventIntroView {
                    adventIntroDismissed = true
                    AdventReminders.requestPermissionIfNeeded()
                    Task { await auth.markAdventIntroSeen() }
                }.zIndex(5)
            }
            // Pflicht-Update (Verteilung per Website): sperrt die App, bis die neue Version installiert ist.
            // Ein laufender SOS-Countdown wird nie verdeckt.
            if updateNotice.mustUpdate, auth.currentUser != nil, rideSafety.countdownEndsAt == nil, let required = updateNotice.notice {
                UpdateRequiredView(notice: required) { Task { await updateNotice.check() } }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onChange(of: scenePhase) { phase in
            // Beim Zurückkehren in die App erneut prüfen, damit ein neu eingetragenes Pflicht-Update sofort greift.
            if phase == .active, let uid=auth.currentUser?.uid { SafetyInbox.shared.start(uid:uid);Task { await updateNotice.check(); await updateNotice.checkAppStore(); await OfflineSOS.shared.refresh(); if FeatureSwitch.advent { await AdventSeason.shared.refresh() } } }
            else { SafetyInbox.shared.stop() }
            // Erinnerung „öffne RideVerse wieder“: bei jedem Wechsel neu ab jetzt einplanen (Öffnen setzt zurück).
            if auth.currentUser != nil { OpenReminder.reschedule() } else { OpenReminder.cancel() }
        }
        .rideverseAppearance()
        // Schnellaktionen vom App-Symbol (SOS öffnet nur den Bereich).
        .modifier(quickActions)
        .sheet(isPresented: Binding(get: { clubLink.clubId != nil && auth.currentUser != nil }, set: { if !$0 { clubLink.clubId = nil } })) {
            if let id = clubLink.clubId {
                NavigationStack {
                    ClubDetailView(clubId: id)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { clubLink.clubId = nil } } }
                }
            }
        }
        .sheet(isPresented: Binding(get: { contactRouter.presented && auth.currentUser != nil }, set: { contactRouter.presented = $0 })) {
            NavigationStack {
                SafetyContactInboxView(initialCode: contactRouter.code)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { contactRouter.presented = false } } }
            }
        }
        .fullScreenCover(isPresented:Binding(get:{receivedSafety.incidentId != nil && auth.currentUser != nil && rideSafety.countdownEndsAt == nil},set:{if !$0 {receivedSafety.incidentId=nil}})) {
            if let id=receivedSafety.incidentId {ReceivedSafetyAlertView(incidentId:id)}
        }
        // SOS-/Sturz-Countdown als Vollbild mit großer Abbrechen-Schaltfläche, unabhängig vom offenen Tab.
        .fullScreenCover(isPresented:Binding(get:{rideSafety.countdownEndsAt != nil && auth.currentUser != nil},set:{_ in})) {
            if let endsAt = rideSafety.countdownEndsAt {
                SosCountdownOverlay(endsAt:endsAt,isFall:rideSafety.countdownIsFall) { Task { await rideSafety.cancelAlert() } }
            }
        }
        .onChange(of:receivedSafety.incidentId){id in if id != nil {splashFinished=true}}
        .onChange(of:rideSafety.countdownEndsAt){date in if date != nil {splashFinished=true}}
        .onChange(of:contentLinks.request){_ in selectedTab = .feed}
        .onChange(of: safetyNotifications.request) { _ in splashFinished=true;openSOS() }
        // Der Advent-Tab ist dem Zweitaktkalender gewichen: Advent-Pushes öffnen den Kalender im eigenen Profil.
        // 09.12.2026: Adventskalender aus der App entfernt – eine evtl. noch zugestellte alte Push-Benachrichtigung tut nichts mehr.
        .onChange(of: adventNotifications.request) { _ in if FeatureSwitch.advent { splashFinished=true;ProfileRouter.shared.pendingAdvent=true;selectedTab = .profile } }
        .task(id: auth.currentUser?.uid) {
            if !FeatureSwitch.advent { AdventReminders.cancelPending() }
            if auth.currentUser==nil{RideLiveActivity.end()}
            tutorialNeeded=auth.currentUser.map { !UserDefaults.standard.bool(forKey:"experience-61-"+$0.uid) } ?? false
            sosMailNoticeNeeded=auth.currentUser.map { !UserDefaults.standard.bool(forKey:SosMailNotice.key($0.uid)) } ?? false
            if let uid=auth.currentUser?.uid {SafetyInbox.shared.start(uid:uid)}else{SafetyInbox.shared.stop();CountdownAudio.shared.stopAll();receivedSafety.incidentId=nil}
            await OfflineSOS.shared.refresh()
            // Erst nach dem Login prüfen (die Firestore-Regeln erlauben das Lesen nur angemeldeten Nutzern).
            if auth.currentUser != nil { await updateNotice.check(); await updateNotice.checkAppStore() }
        }
        // Kalenderstand (offene Türen, Erinnerungen) beim Start, nach dem Login und beim Zurückkehren in die App laden.
        .task(id: auth.currentUser?.uid) { if FeatureSwitch.advent, auth.currentUser != nil { await AdventSeason.shared.refresh() } }
        .onOpenURL { url in
            if url.scheme=="rideverse" {
                switch url.host {
                case "ride": selectedTab = .map; return                  // Widgets: Fahrt / SOS (öffnet nur den Bereich, löst nichts aus)
                case "sos": openSOS(); return
                case "fuel": splashFinished = true; QuickActionRouter.shared.pending = .fuel; return
                case "maps": Self.openInAppleMaps(url); return
                case "club":
                    clubLink.clubId = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "id" }?.value
                        .flatMap { $0.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil ? $0 : nil }
                    return
                case "safety-contact":
                    contactRouter.open(code: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value ?? ""); return
                case "zweitakt": if showsZweitakt { selectedTab = .zweitakt }; return
                case "repair": ProfileRouter.shared.pendingWorkshop = .repair; selectedTab = .profile; return
                case "advent": if FeatureSwitch.advent { ProfileRouter.shared.pendingAdvent = true; selectedTab = .profile }; return
                case "invite": if FeatureSwitch.invite { inviteSheet = InviteSheetItem(code: "") }; return
                default: break
                }
            }
            guard url.host == "cellystudio.de", url.path.hasPrefix("/rideverse/share/") else { return }
            let parts=url.pathComponents
            // Einladungs-Link: Code merken, „Freunde einladen“ öffnet sich, sobald ein Konto angemeldet ist.
            if parts.count==5, parts[3]=="invite" {
                let code=parts[4].uppercased()
                if FeatureSwitch.invite, (6...12).contains(code.count), code.allSatisfy({ $0.isLetter || $0.isNumber }) { pendingInviteCode=code }
                return
            }
            if parts.count==5 {contentLinks.open(kind:parts[3],id:parts[4])}
            selectedTab = .feed
        }
        // App-Symbole gibt es nur angemeldet (seit 09.12.2026 für alle, nicht mehr nur mit Plus).
        .onChange(of: auth.currentUser?.uid) { uid in if uid == nil { AppIconGuard.reset() } }
        .onChange(of: pendingInviteCode) { _ in openPendingInvite() }
        .onChange(of: auth.currentUser?.uid) { _ in openPendingInvite() }
        .sheet(item: $inviteSheet) { item in
            NavigationStack {
                InviteFriendsView(prefill: item.code.isEmpty ? nil : item.code)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { inviteSheet = nil } } }
            }
        }
        .alert(
            featureText("Neue Version verfügbar", "New version available"),
            isPresented: $updateNotice.isShowing,
            presenting: updateNotice.notice
        ) { notice in
            if let url = notice.url {
                Button(featureText("Aktualisieren", "Update")) {
                    updateNotice.dismiss()
                    openURL(url)
                }
            }
            Button(featureText("Später", "Later"), role: .cancel) {
                updateNotice.dismiss()
            }
        } message: { notice in
            Text(notice.message)
        }
    }

    /// Kaffee und Dankeschön: nie über Alarm, Fahrt oder einer Pflicht-Zustimmung.
    private var coffeeLayer: some View {
        CoffeeLayer(isAdmin: auth.currentUser?.role == .admin, blocked: coffeeBlocked)
    }

    private var coffeeBlocked: Bool {
        if !splashFinished || auth.isCheckingSession || auth.needsEmailVerification { return true }
        if legalConsent.mustAccept || updateNotice.mustUpdate || tutorialVisible { return true }
        return rideSafety.countdownEndsAt != nil || receivedSafety.incidentId != nil || rideMonitor.rideActive
    }

    private var feedActive: Bool {
        selectedTab == .feed && splashFinished && !tutorialVisible && !coffee.isOpen && coffee.thanks == nil
    }

    /// Eigene Eigenschaft statt im `body`: Der Swift-Typprüfer bricht bei zu langen Ausdrücken ab.
    private var signedInContent: some View {
        mainTabs
            // Pflicht-Zustimmung zu Nutzungsbedingungen (neue Konten und neue Fassungen).
            .legalConsentGate(uid: auth.currentUser?.uid, model: legalConsent)
            // Schaltet den Kontostatus für dieses Konto frei; erst dann wertet die KI es.
            .task(id: auth.currentUser?.uid) { _ = try? await AccountStatusRepository().status() }
            // Bewertungsabfrage des Systems: erst nach Nutzung, selten, nie während einer Fahrt.
            .task(id: auth.currentUser?.uid) { await StoreReviewPrompt.requestIfDue(isRiding: { rideMonitor.rideActive }) }
            .task { CoffeeStore.shared.start() }
            .clubChatPushSheet(myUid: auth.currentUser?.uid)
            .groupVoiceCallSheet(myUid: auth.currentUser?.uid)
            .riderSuggestions(user: auth.currentUser, allowed: riderSuggestionsAllowed)
    }

    /// Aus dem Spritpreis-Widget: Route zur angetippten Tankstelle in Apple Karten.
    private static func openInAppleMaps(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var values: [String: Double] = [:]
        for item in items { if let text = item.value, let number = Double(text) { values[item.name] = number } }
        guard let lat = values["lat"], let lon = values["lon"] else { return }
        MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
            .openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    private var quickActions: QuickActionHandling {
        QuickActionHandling(sessionKnown: !auth.isCheckingSession,
                            signedIn: auth.currentUser != nil && !auth.needsEmailVerification,
                            blocked: legalConsent.mustAccept || updateNotice.mustUpdate || suspension.user != nil,
                            alarmActive: rideSafety.countdownEndsAt != nil,
                            openSOS: { openSOS() },
                            openTab: { tab in splashFinished = true; selectedTab = tab })
    }

    private struct InviteSheetItem: Identifiable { let code: String; var id: String { code } }

    /// Öffnet „Freunde einladen“ mit dem Code aus einem Einladungs-Link, sobald ein Konto angemeldet ist.
    private func openPendingInvite() {
        guard let code = pendingInviteCode, auth.currentUser != nil else { return }
        pendingInviteCode = nil
        inviteSheet = InviteSheetItem(code: code)
    }

    /// Die V2-Tab-Leiste schwebt über dem Inhalt. Ihre Höhe wird gemessen und jeder Bildschirm bekommt ausdrücklich so viel
    /// Platz unten (`page`), damit Knöpfe, Listenenden und „+“ nie darunter verschwinden. Nur der Video-Feed läuft darunter
    /// weiter (`ShortsPagerView`) und hält seine Bedienelemente selbst frei. Bei sichtbarer Tastatur oder in Bereichen mit
    /// `TabBarHider` (Menü, Chat, KI) ist die Leiste weg und die Höhe 0.
    private var mainTabs: some View {
        VStack(spacing: 0) {
            // Über dem Inhalt statt darauf, damit der Hinweis nie Knöpfe verdeckt.
            EveryoneShareBanner()
            GroupActivityBanner()
            ZStack(alignment: .bottom) {
                tabContent
                if !keyboardVisible && !tabBarVisibility.hidden {
                    RideverseTabBar(selection: $selectedTab, rideActive: rideMonitor.rideActive, showsZweitakt: showsZweitakt, showsCoffee: CoffeeStore.isVisible(for: auth.currentUser))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .onPreferenceChange(RVTabBarHeightPreference.self) { tabBarHeight = $0 }
        .animation(RVMotion.settle, value: keyboardVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
    }

    /// Der Zweitaktkalender erscheint für Nutzer mit einer Klassiker-Marke (Simson, Zündapp, Hercules,
    /// Kreidler, Honda, Moped) – die Termine selbst kommen weiter vom Partner und sind bisher vor allem Simson-Treffen.
    private var showsZweitakt: Bool { auth.currentUser?.vehicleCategories.contains(where: VehicleCategory.classicGroup.contains) == true }

    /// Eigener Seitenwechsel statt `TabView`: Eine `TabView` mit mehr als fünf Seiten faltet den Rest in einen „Mehr“-Tab
    /// (mit Pfeil zurück und Liste Feedback/Zweitakt/Profil). Die Seiten werden beim ersten Besuch angelegt und bleiben
    /// danach im Hintergrund erhalten (Zustand, Scrollposition), unsichtbare Seiten nehmen keine Eingaben an.
    @State private var visitedTabs: Set<AppTab> = [.feed, TabMemory.last]

    @ViewBuilder
    private func page<Content: View>(_ tab: AppTab, @ViewBuilder _ content: () -> Content) -> some View {
        if visitedTabs.contains(tab) {
            content()
                // Feed: eigener Umgang mit der Leiste; alle anderen Bildschirme enden über ihr.
                .padding(.bottom, tab == .feed ? 0 : tabBarHeight)
                .environment(\.rvTabBarHeight, tab == .feed ? tabBarHeight : 0)
                // Unsichtbare Seiten bleiben erhalten, ihre Daueranimationen halten aber an (Wärme, Akku).
                .environment(\.rvPageVisible, selectedTab == tab)
                .opacity(selectedTab == tab ? 1 : 0)
                .allowsHitTesting(selectedTab == tab)
                .accessibilityHidden(selectedTab != tab)
        }
    }

    private var tabContent: some View {
        ZStack {
            page(.feed) { FeedView(onOpenOwnProfile: { selectedTab = .profile }, onOpenInbox: { selectedTab = .inbox }, isActive: feedActive) }
            page(.garage) { NavigationStack { WorkshopView() } }
            page(.inbox) { NavigationStack { ChatListView(asTab: true) } }
            page(.map) { MapHomeView(isActive: selectedTab == .map, sosRequest: sosRequest) }
            // Zweitaktkalender (Partner); der Adventskalender liegt im eigenen Profil (AdventProfileCard), Feedback im ☰-Menü.
            page(.zweitakt) { ZweitaktView() }
            page(.profile) { ProfileView() }
        }
        .onChange(of: selectedTab) { tab in
            visitedTabs.insert(tab)
            TabMemory.last = tab
            // Seiten bleiben für schnelle Tabwechsel im Speicher; laufende Profilvideos
            // müssen beim Verlassen des Tabs trotzdem sofort pausieren, insbesondere der Ton.
            if tab != .profile { NotificationCenter.default.post(name: .ridiversePauseVideos, object: nil) }
        }
        // Ohne Simson gibt es keinen Zweitakt-Bereich: auf den Feed zurück, falls er gerade offen war.
        .onChange(of: showsZweitakt) { shows in if !shows && selectedTab == .zweitakt { selectedTab = .feed } }
        .onChange(of: auth.currentUser?.uid) { uid in
            RideSafetyMonitor.shared.stopLocal()
            if uid == nil { LiveShare.shared.suspend() } else { LiveShare.shared.restore() }
        }
        .onAppear { if safetyNotifications.request > 0 && sosRequest == 0 { openSOS() } }
        .tint(AppColor.accent)
    }
}
