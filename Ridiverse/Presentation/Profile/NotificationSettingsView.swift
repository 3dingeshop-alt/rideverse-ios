import SwiftUI
import FirebaseFunctions

/// ☰-Menü → „Benachrichtigungen“: Auswahl, welche Arten von Pushes man bekommt. Der Server hält sich daran
/// (`notificationPrefs`); SOS, Sicherheitswarnungen und Systemhinweise lassen sich nicht abschalten.
/// Spiegel zu Android `NotificationSettingsScreen.kt`.
struct NotificationSettingsView: View {
    @StateObject private var model = NotificationPrefsModel()
    @StateObject private var hidesTabBar = TabBarHider()
    @AppStorage(OpenReminder.key) private var reminderOn = true

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                RVSectionHeader(title: featureText("Welche Benachrichtigungen möchtest du?", "Which notifications do you want?"))
                RVGroup {
                    toggleRow("bubble.left.and.bubble.right", featureText("Nachrichten", "Messages"), featureText("Neue Chat-Nachrichten und Chat-Anfragen", "New chat messages and chat requests"), \.messages)
                    RVDivider()
                    toggleRow("heart", featureText("Likes, Kommentare, Follower", "Likes, comments, followers"), featureText("Wenn jemand deine Videos und Beiträge liked, kommentiert oder dir folgt", "When someone likes or comments on your videos and posts or follows you"), \.social)
                    RVDivider()
                    toggleRow("person.2", featureText("Freundschaftsanfragen", "Friend requests"), featureText("Wenn dir jemand eine Freundschaftsanfrage schickt", "When someone sends you a friend request"), \.friends)
                    RVDivider()
                    toggleRow("person.3", featureText("Club-Chat", "Club chat"), featureText("Neue Nachrichten in deinen Clubs, höchstens alle 30 Minuten je Club", "New messages in your clubs, at most every 30 minutes per club"), \.clubs)
                    RVDivider()
                    toggleRow("mic", featureText("Funk-Anrufe", "Voice chat calls"), featureText("Klingelt, wenn jemand in deiner Gruppe den Funk startet", "Rings when someone starts voice chat in your group"), \.voice)
                    RVDivider()
                    toggleRow("calendar", "Zweitaktkalender", featureText("Hinweise auf Termine (kommt im Frühjahr)", "Event reminders (coming in spring)"), \.events)
                }
                RVSectionHeader(title: featureText("Auf diesem Gerät", "On this device"))
                RVGroup {
                    HStack(spacing: RVSpacing.m) {
                        Image(systemName: "bell.badge").foregroundColor(AppColor.accent).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(featureText("Erinnerung, die App zu öffnen", "Reminder to open the app")).font(.body).foregroundColor(AppColor.textPrimary)
                            Text(featureText("Alle 2 Tage, wenn du RideVerse nicht geöffnet hast (höchstens 5-mal)", "Every 2 days if you haven't opened RideVerse (at most 5 times)"))
                                .font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Toggle("", isOn: $reminderOn).labelsHidden().tint(AppColor.pulse)
                            .onChange(of: reminderOn) { _ in OpenReminder.reschedule() }
                    }.padding(RVSpacing.l)
                }
                Text(featureText("SOS-Meldungen, Sicherheitswarnungen und Hinweise zu deinem Konto bekommst du immer. Sie lassen sich hier nicht abschalten.", "You always receive SOS alerts, safety warnings and notices about your account. They cannot be switched off here."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                    .padding(.horizontal, RVSpacing.xl).padding(.top, RVSpacing.m)
                if let message = model.message {
                    Text(message).font(.footnote).foregroundColor(AppColor.error).padding(.horizontal, RVSpacing.xl).padding(.top, RVSpacing.s)
                }
                RVSectionHeader(title: "System")
                RVGroup {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        RVListRow(icon: "gearshape", title: featureText("iPhone-Einstellungen öffnen", "Open iPhone settings"), subtitle: featureText("Benachrichtigungen für RideVerse insgesamt erlauben oder sperren", "Allow or block all RideVerse notifications"))
                    }.buttonStyle(.plain)
                }
                .padding(.bottom, RVSpacing.xxl)
            }
        }
        .background(RVBackdrop())
        .navigationTitle("Benachrichtigungen")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private func toggleRow(_ icon: String, _ title: String, _ subtitle: String, _ key: WritableKeyPath<NotificationPrefs, Bool>) -> some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: icon).foregroundColor(AppColor.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundColor(AppColor.textPrimary)
                Text(subtitle).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(get: { model.prefs[keyPath: key] }, set: { value in Task { await model.set(key, value) } }))
                .labelsHidden().tint(AppColor.pulse).disabled(!model.loaded)
        }
        .padding(RVSpacing.l)
    }
}

struct NotificationPrefs: Equatable {
    var messages = true
    var social = true
    var advent = true
    var events = true
    var friends = true
    var clubs = true
    var voice = true
}

@MainActor final class NotificationPrefsModel: ObservableObject {
    @Published var prefs = NotificationPrefs()
    @Published var loaded = false
    @Published var message: String?
    private let functions = Functions.functions(region: "europe-west3")

    private func decode(_ response: Any?) -> NotificationPrefs {
        let data = (response as? [String: Any])?["prefs"] as? [String: Any] ?? [:]
        return NotificationPrefs(messages: data["messages"] as? Bool ?? true, social: data["social"] as? Bool ?? true,
                                 advent: data["advent"] as? Bool ?? true, events: data["events"] as? Bool ?? true,
                                 friends: data["friends"] as? Bool ?? true, clubs: data["clubs"] as? Bool ?? true, voice: data["voice"] as? Bool ?? true)
    }

    func load() async {
        do {
            prefs = decode(try await functions.httpsCallable("getNotificationPrefs").call().data)
            loaded = true; message = nil
        } catch { message = featureText("Die Auswahl konnte nicht geladen werden. Prüfe deine Verbindung.", "Your choices could not be loaded. Check your connection.") }
    }

    /// Schalter sofort umlegen, dann speichern; bei einem Fehler zurücksetzen.
    func set(_ key: WritableKeyPath<NotificationPrefs, Bool>, _ value: Bool) async {
        let before = prefs
        prefs[keyPath: key] = value
        let payload: [String: Any] = ["prefs": ["messages": prefs.messages, "social": prefs.social, "advent": prefs.advent, "events": prefs.events, "friends": prefs.friends, "clubs": prefs.clubs, "voice": prefs.voice]]
        do {
            prefs = decode(try await functions.httpsCallable("setNotificationPrefs").call(payload).data)
            message = nil
        } catch {
            prefs = before
            message = featureText("Speichern fehlgeschlagen. Prüfe deine Verbindung.", "Saving failed. Check your connection.")
        }
    }
}
