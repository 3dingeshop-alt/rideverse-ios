import UIKit
import UserNotifications
import FirebaseMessaging
import GoogleSignIn

/// Kümmert sich um die Push-Benachrichtigungs-Registrierung bei Apple (APNs) und leitet das
/// resultierende Token an Firebase Cloud Messaging weiter (Pendant zu MainActivity.kt +
/// ScootVerseApp.kt auf Android, wo das über FirebaseMessaging.getInstance().token läuft).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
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

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Nicht fatal: ohne echtes Gerät/Push-Berechtigung (z.B. Simulator) schlägt das erwartbar
        // fehl – die App funktioniert dann einfach ohne Push-Benachrichtigungen weiter.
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
        if response.notification.request.identifier == "rideverse-safety-alert" {
            Task { @MainActor in SafetyNotificationRouter.shared.open(); completionHandler() }
        } else { completionHandler() }
    }

    /// Benachrichtigungen auch anzeigen, wenn die App gerade im Vordergrund ist (wie bei TikTok).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .badge, .sound, .list])
    }
}

extension Notification.Name {
    static let fcmTokenRefreshed = Notification.Name("fcmTokenRefreshed")
}
