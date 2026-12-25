import UIKit
import UserNotifications
import FirebaseMessaging
import GoogleSignIn
import FirebaseAuth

/// Kümmert sich um die Push-Benachrichtigungs-Registrierung bei Apple (APNs) und leitet das
/// resultierende Token an Firebase Cloud Messaging weiter (Pendant zu MainActivity.kt +
/// ScootVerseApp.kt auf Android, wo das über FirebaseMessaging.getInstance().token läuft).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Schnellaktionen beim langen Druck auf das App-Symbol (Titel in der gewählten Sprache).
        application.shortcutItems = QuickAction.items
        // Initialisiert den SOS-Monitor früh, damit der Abbrechen-Knopf der Live-Aktivität sofort wirkt.
        Task { @MainActor in _ = RideSafetyMonitor.shared }
        // Automatischer Standort: auch nach einem Start im Hintergrund (großer Ortswechsel) wieder anmelden.
        Task { @MainActor in LiveShare.shared.restore() }
        Messaging.messaging().delegate = self

        // Berechtigung abfragen (System-Dialog erscheint einmalig) – erst danach kann überhaupt
        // bei Apple registriert werden. Ohne diese Abfrage bleibt der FCM-Token leer und es können
        // keine Push-Benachrichtigungen zugestellt werden (Kommentare, Likes, Verified-Badge usw.,
        // siehe functions/index.js: onPlayRtdnMessage, fanOutVerifiedBadge, notifyOnNewComment,
        // notifyOnNewLike).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async {
                application.registerForRemoteNotifications()
            }
        }
        _ = BunnyBackgroundUploader.shared.session
        BunnyBackgroundUploader.shared.restorePendingStatuses()
        return true
    }

    /// Schnellaktion beim Kaltstart merken und für den laufenden Betrieb den eigenen Szenen-Delegaten anmelden.
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem { QuickActionRouter.shared.receive(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

    func applicationDidBecomeActive(_ application:UIApplication) {
        UNUserNotificationCenter.current().getNotificationSettings {settings in
            if [.authorized,.provisional,.ephemeral].contains(settings.authorizationStatus){DispatchQueue.main.async {application.registerForRemoteNotifications()}}
        }
        Task { @MainActor in await PushDeviceRegistration.shared.resync() }
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
        Task { @MainActor in PushDeviceRegistration.shared.apnsReady=true;PushDeviceRegistration.shared.registrationFailed=false;await PushDeviceRegistration.shared.resync() }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Task { @MainActor in PushDeviceRegistration.shared.apnsReady=false;PushDeviceRegistration.shared.registrationFailed=true;await PushDeviceRegistration.shared.resync() }
    }

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == BunnyBackgroundUploader.identifier else { completionHandler(); return }
        BunnyBackgroundUploader.shared.completionHandler = completionHandler
        _ = BunnyBackgroundUploader.shared.session
    }

    func application(_ application:UIApplication,didReceiveRemoteNotification userInfo:[AnyHashable:Any],fetchCompletionHandler completionHandler:@escaping (UIBackgroundFetchResult)->Void) {
        guard userInfo["recipientUid"] as? String == Auth.auth().currentUser?.uid else {completionHandler(.noData);return}
        Task { @MainActor in
            if userInfo["type"] as? String == "safety_cancelled",let id=userInfo["incidentId"] as? String {ReceivedSafetyRouter.shared.stop(id)}
            completionHandler(.newData)
        }
    }

    // MARK: - MessagingDelegate

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        NotificationCenter.default.post(
            name: .fcmTokenRefreshed,
            object: nil,
            userInfo: ["token": fcmToken]
        )
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let data=response.notification.request.content.userInfo
        if data["destination"] as? String == "advent" || data["type"] as? String == "advent_calendar" || response.notification.request.identifier.hasPrefix("advent-") {
            // Alte oder noch serverseitig ausstehende Advent-Pushes nicht mehr anzeigen.
            completionHandler()
        } else if response.notification.request.identifier == "rideverse-safety-alert" {
            Task { @MainActor in SafetyNotificationRouter.shared.open(); completionHandler() }
        } else {
            guard data["recipientUid"] as? String == Auth.auth().currentUser?.uid else {completionHandler();return}
            Task { @MainActor in
                if let id=data["incidentId"] as? String {ReceivedSafetyRouter.shared.open(id)}
                else if data["type"] as? String == "safety_contact_request" {SafetyContactRouter.shared.open()}
                else if data["type"] as? String == "safety_contact_accepted" {SafetyNotificationRouter.shared.open()}
                else if let id=data["shortId"] as? String {ContentLinkRouter.shared.open(kind:"video",id:id)}
                else if let id=data["postId"] as? String {ContentLinkRouter.shared.open(kind:"post",id:id)}
                else if data["type"] as? String == "club_message",let id=data["clubId"] as? String {ClubChatPushRouter.shared.open(id)}
                else if data["type"] as? String == "group_voice_call",let id=data["groupId"] as? String {GroupVoiceCallRouter.shared.open(id)}
                else if data["conversationId"] != nil,let uid=data["senderUid"] as? String {ContentLinkRouter.shared.open(kind:"chat",id:uid)}
                else if let uid=data["authorUid"] as? String {ContentLinkRouter.shared.open(kind:"profile",id:uid)}
                completionHandler()
            }
        }
    }

    /// Benachrichtigungen auch anzeigen, wenn die App gerade im Vordergrund ist (wie bei TikTok).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let data=notification.request.content.userInfo
        if let recipient=data["recipientUid"] as? String,recipient != Auth.auth().currentUser?.uid {completionHandler([]);return}
        Task { @MainActor in
            if data["destination"] as? String == "advent" || data["type"] as? String == "advent_calendar" || notification.request.identifier.hasPrefix("advent-") {
                completionHandler([])
                return
            }
            if data["type"] as? String == "safety_cancelled",let id=data["incidentId"] as? String {ReceivedSafetyRouter.shared.stop(id);completionHandler([]);return}
            if data["type"] as? String == "safety_countdown",let id=data["incidentId"] as? String,let until=Double((data["alarmUntil"] ?? data["dispatchAt"]) as? String ?? "0") {
                ReceivedSafetyRouter.shared.ring(id,until:until)
                completionHandler([.banner,.badge,.list]);return // Our loop already plays the sound.
            }
            // Schon in diesem Funk: nicht noch einmal klingeln.
            if data["type"] as? String == "group_voice_call",let id=data["groupId"] as? String,GroupVoiceSession.shared.isActive(in:id) {completionHandler([]);return}
            completionHandler([.banner,.badge,.sound,.list])
        }
    }
}

/// Hält einen Advent-Hinweis bis die Tabansicht bereit ist. Dabei wird nur der Kalender geöffnet;
/// ein Türchen kann ausschließlich durch die ausdrückliche Aktion der Person geöffnet werden.
@MainActor final class AdventNotificationRouter: ObservableObject {
    static let shared = AdventNotificationRouter()
    @Published private(set) var request = 0
    func open() { request &+= 1 }
}

extension Notification.Name {
    static let fcmTokenRefreshed = Notification.Name("fcmTokenRefreshed")
}
