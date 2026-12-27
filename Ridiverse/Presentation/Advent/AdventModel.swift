import Foundation
import AVFoundation
import SwiftUI
import UserNotifications

/// Zustand einer Tür relativ zum heutigen Kalendertag. Spiegel zu Android `DoorState`.
enum DoorState { case locked, today, earlier }

/// Datumslogik des Adventskalenders: 33 Türen vom 22.11.2026 (eine Woche vor dem 1. Advent) bis Heiligabend (Tür 33).
/// Maßgeblich ist der Serverstand (`AdventState.openUpTo`, deutsche Zeit, mit Testversatz); ohne Serverstand wird das Gerätedatum genutzt.
enum AdventDays {
    static let year = 2026
    static let doors = 33
    /// Erste Tür = 22. November.
    static let startMonth = 11, startDay = 22

    /// Tür, hinter der ein Preis verlost wird: die vier Advents-Sonntage und Heiligabend.
    static let prizeDoors: [String: Int] = ["advent1": 8, "advent2": 15, "advent3": 22, "advent4": 29, "xmas1": 33, "xmas2": 33]

    static func doorDate(_ day: Int, calendar: Calendar = .current) -> Date {
        let clamped = min(max(day, 1), doors)
        let start = calendar.date(from: DateComponents(year: year, month: startMonth, day: startDay)) ?? Date()
        return calendar.date(byAdding: .day, value: clamped - 1, to: start) ?? start
    }

    /// Höchste Tür, die laut Gerätedatum offen ist (0 = noch keine).
    static func localOpenUpTo(_ today: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: doorDate(1, calendar: calendar))
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: today)).day ?? 0
        return max(0, min(doors, days + 1))
    }

    static func state(_ day: Int, openUpTo: Int) -> DoorState {
        if day > openUpTo { return .locked }
        if day == openUpTo { return .today }
        return .earlier
    }

    static func isOpenable(_ state: DoorState) -> Bool { state != .locked }
}

/// Inhalte der 33 Türen: je ein kurzer Weihnachtsgruß mit einem Tipp für die kalte Jahreszeit (nur DE/EN).
/// Spiegel zu Android `AdventTexts`. Keine Gewinn- oder Losbezüge in den Tipps.
enum AdventTexts {
    static let shortTitles: [(de: String, en: String)] = [
        ("Winterfest", "Winter-ready"),
        ("Technik-Check", "Tech check"),
        ("Reichweite", "Range"),
        ("Warm bleiben", "Stay warm"),
        ("Reflektoren", "Reflectors"),
        ("Dämmerung", "Dusk"),
        ("Entspannt fahren", "Ride relaxed"),
        ("1. Advent", "1st Advent"),
        ("Morgenreif", "Morning frost"),
        ("Warm anfahren", "Warm up"),
        ("Nasses Laub", "Wet leaves"),
        ("Reifendruck", "Tyre pressure"),
        ("Sichtbar sein", "Be visible"),
        ("Akku & Kälte", "Battery & cold"),
        ("Nikolaus", "St. Nicholas"),
        ("Glatteis", "Black ice"),
        ("Griffige Handschuhe", "Grippy gloves"),
        ("Schichten", "Layers"),
        ("Bremsen prüfen", "Check brakes"),
        ("Antrieb pflegen", "Drive care"),
        ("Akku laden", "Charging"),
        ("Licht an", "Lights on"),
        ("Sicherheit", "Safety setup"),
        ("Schnee", "Snow"),
        ("Tee & Planen", "Tea & plans"),
        ("Winterlager", "Winter storage"),
        ("Winterreifen", "Winter tyres"),
        ("Gemeinsam fahren", "Ride together"),
        ("Warnweste", "Hi-vis vest"),
        ("Kürzester Tag", "Shortest day"),
        ("Rutschige Stellen", "Slippery spots"),
        ("Heiligabend", "Christmas Eve"),
        ("Frohe Weihnachten", "Merry Christmas"),
    ]

    static let all: [(de: String, en: String)] = [
        ("Die Adventszeit rückt näher – der perfekte Moment, dein Fahrzeug winterfest zu machen.", "Advent is getting closer – the perfect moment to make your ride winter-ready."),
        ("Prüfe Bremsen, Licht und Reifen, bevor es richtig kalt wird.", "Check brakes, lights and tyres before it gets properly cold."),
        ("Lade den Akku noch einmal voll durch und prüfe die Reichweite bei Kälte.", "Charge the battery fully once more and check the range in the cold."),
        ("Warme Kleidung ist Sicherheit: Wer friert, reagiert langsamer.", "Warm clothing is safety: if you're freezing, you react more slowly."),
        ("Reflektierende Streifen an Jacke und Fahrzeug machen dich im Dunkeln sichtbar.", "Reflective strips on your jacket and vehicle make you visible in the dark."),
        ("Kurze Tage, lange Schatten: Fahr in der Dämmerung besonders aufmerksam.", "Short days, long shadows: ride extra alert at dusk."),
        ("Morgen beginnt der 1. Advent – nimm dir Zeit für eine entspannte Runde.", "Tomorrow is the 1st Advent – take time for a relaxed ride."),
        ("Heute ist der 1. Advent! Zünde die erste Kerze an – und fahr sicher.", "Today is the 1st Advent! Light the first candle – and ride safe."),
        ("Rutschige Straße am Morgen: Auch bei Sonne kann noch Reif liegen.", "Slippery roads in the morning: frost can linger even when it's sunny."),
        ("Der Advent beginnt! Wärm dich auf, bevor du losfährst – kalte Finger bremsen schlechter.", "Advent has begun! Warm up before you ride – cold fingers brake worse."),
        ("Nasses Laub ist glatt: Fang das Bremsen früher an als im Sommer.", "Wet leaves are slippery: start braking earlier than in summer."),
        ("Reifendruck prüfen – bei Kälte sinkt er schneller, als du denkst.", "Check your tyre pressure – it drops faster in the cold than you think."),
        ("Sei sichtbar: Licht und Reflektoren sind im Dezember dein bester Schutz.", "Be visible: lights and reflectors are your best protection in December."),
        ("Akkus mögen keine Kälte. Lass deinen nicht draußen auskühlen.", "Batteries dislike the cold. Don't let yours chill outside."),
        ("Heute ist Nikolaus – Stiefel raus, und das Fahrzeug darf auch mal glänzen.", "It's St. Nicholas Day – put your boots out, and give your ride a polish."),
        ("Brücken und Schattenstellen frieren zuerst. Hier lieber langsam rollen.", "Bridges and shaded spots freeze first. Roll slowly there."),
        ("Handschuhe mit Grip statt glatter Wolle – du brauchst Gefühl am Hebel.", "Gloves with grip instead of smooth wool – you need feel at the lever."),
        ("Mehrere dünne Schichten wärmen besser als ein dicker Pullover.", "Several thin layers keep you warmer than one thick sweater."),
        ("Salz und Nässe greifen die Bremsen an: Beläge und Scheiben öfter prüfen.", "Salt and wet roads attack your brakes: check pads and discs more often."),
        ("Nach nassen Fahrten Kette und Antrieb kurz trocknen und pflegen.", "After wet rides, dry and care for the chain and drive."),
        ("Akku nach der Fahrt warm lagern und erst drinnen laden.", "Store the battery warm after the ride and charge it indoors."),
        ("Dunkle Nachmittage: Licht an, auch wenn du dich sicher fühlst.", "Dark afternoons: lights on, even when you feel safe."),
        ("Handy laden und den Sicherheitsbereich einrichten – bevor du auf Wintertour gehst.", "Charge your phone and set up the safety area – before you head out on a winter ride."),
        ("Bei Schnee: weniger Tempo, mehr Abstand, sanfte Lenkbewegungen.", "In snow: less speed, more distance, gentle steering."),
        ("Gönn dir einen Tee und plane schon mal die erste Frühlingstour.", "Treat yourself to a tea and start planning the first spring ride."),
        ("Über den Winter am besten mit halb vollem Akku lagern.", "For winter storage, a half-charged battery is best."),
        ("Winterreifen lohnen sich auch bei Zweirädern, wenn es sie für dein Fahrzeug gibt.", "Winter tyres pay off on two wheels too, if they exist for your vehicle."),
        ("Fahrt zusammen statt allein: Teile deine Lieblingsstrecke mit Freunden.", "Ride together instead of alone: share your favourite route with friends."),
        ("Sichtbarkeit schlägt Stil – eine Warnweste passt zu jedem Outfit.", "Visibility beats style – a hi-vis vest goes with every outfit."),
        ("Der kürzeste Tag des Jahres: Plane deine Fahrten, solange es hell ist.", "The shortest day of the year: plan your rides while it's light."),
        ("Gullydeckel und Markierungen sind nass rutschig – nicht in Kurven überfahren.", "Manhole covers and road markings are slippery when wet – don't cross them in corners."),
        ("Morgen ist Heiligabend. Fahr entspannt – die Geschenke laufen nicht weg.", "Tomorrow is Christmas Eve. Ride relaxed – the presents aren't going anywhere."),
        ("Frohe Weihnachten von deinem RideVerse-Team! Komm sicher an.", "Merry Christmas from your RideVerse team! Arrive safely."),
    ]
}

/// Töne: Musik in Schleife, solange das Kalendermenü offen ist, plus kurzer Klang beim Öffnen einer Tür. Spiegel zu Android `AdventSound`.
final class AdventSound {
    private var loop: AVAudioPlayer?
    private var ding: AVAudioPlayer?

    private func player(_ name: String, _ ext: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }

    func startLoop() {
        // Hintergrundmusik soll fremde Musik nicht stoppen und dem Stumm-Schalter folgen.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if loop == nil {
            loop = player("advent_loop", "m4a")
            loop?.numberOfLoops = -1
            loop?.volume = 0.35
            loop?.prepareToPlay()
        }
        if loop?.isPlaying == false { loop?.play() }
    }

    func pauseLoop() { loop?.pause(); restorePlayback() }

    /// Videos sollen auch bei aktivem Stummschalter Ton haben.
    private func restorePlayback() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    func playDing() {
        ding = player("advent_ding", "wav")
        ding?.volume = 0.9
        ding?.play()
    }

    func stop() { loop?.stop(); loop = nil; ding?.stop(); ding = nil; restorePlayback() }
}

/// Erinnerungen (lokal, keine Server-Pushes): täglich gegen 12 und gegen 20 Uhr – aber nur, solange das Los für die heutige Tür
/// noch nicht eingelöst ist. Es werden jeweils die nächsten 7 Tage geplant (iOS erlaubt höchstens 64 geplante Meldungen) und bei jedem
/// neuen Serverstand neu berechnet, sodass ein eingelöstes Los die Erinnerung des Tages sofort entfernt. Klang = `advent_ding.wav`.
enum AdventReminders {
    private static let prefix = "advent-"
    static let hours = [12, 20]

    /// Fragt einmalig nach der Erlaubnis für Meldungen (falls noch nicht entschieden).
    static func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined { center.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
    }

    /// Entfernt alte, bereits geplante Advent-Erinnerungen, wenn die Funktion abgeschaltet wurde.
    static func cancelPending() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
        }
    }

    static func reschedule(state: AdventState, now: Date = Date(), calendar: Calendar = .current) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard state.eligible, state.openUpTo >= 1 else { return }
            center.getNotificationSettings { settings in
                guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
                for offset in 0..<7 {
                    let door = state.openUpTo + offset
                    guard door <= AdventDays.doors, !state.tickets.contains(door), let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
                    for hour in hours {
                        guard let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), fire > now else { continue }
                        let content = UNMutableNotificationContent()
                        content.title = featureText("Adventskalender", "Advent calendar")
                        content.body = featureText("Tür \(door) wartet auf dich – sieh eine kurze Werbung und lege dein Los in den Topf.", "Door \(door) is waiting – watch a short ad and put your ticket in the pot.")
                        content.sound = UNNotificationSound(named: UNNotificationSoundName("advent_ding.wav"))
                        content.userInfo = ["destination": "advent"]
                        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                        center.add(UNNotificationRequest(identifier: "\(prefix)\(door)-\(hour)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                    }
                }
            }
        }
    }
}

/// Serverstand des Kalenders für die ganze App (Tab-Leiste, Erinnerungen): welche Türen offen sind und ob der Kalender schon läuft.
@MainActor
final class AdventSeason: ObservableObject {
    static let shared = AdventSeason()
    @Published private(set) var state: AdventState?
    private let repository = AdventRepository.shared

    /// Höchste offene Tür: Serverstand (inkl. Testversatz), sonst Gerätedatum.
    var openUpTo: Int { state?.openUpTo ?? AdventDays.localOpenUpTo() }
    /// Der Kalender erscheint als Tab, sobald die erste Tür offen ist.
    var active: Bool { openUpTo >= 1 }

    func refresh() async {
        guard let fresh = try? await repository.state() else { return }
        apply(fresh)
    }

    func apply(_ fresh: AdventState) {
        state = fresh
        AdventReminders.reschedule(state: fresh)
    }
}

/// Zustand: welche Türen dieses Konto geöffnet hat, Ton an/aus, Vorschau (nur Admin), Lostopf. Geöffnete Türen nur auf dem Gerät gespeichert.
@MainActor
final class AdventModel: ObservableObject {
    @Published private(set) var opened: Set<Int> = []
    @Published var muted: Bool { didSet { UserDefaults.standard.set(muted, forKey: "advent_muted") } }
    @Published var preview = false { didSet { if !preview { opened = persisted } } }
    let sound = AdventSound()
    /// Lostopf-Stand vom Server (nil, solange er noch nicht geladen ist).
    @Published private(set) var state: AdventState?
    @Published private(set) var busy = false
    @Published var message: String?
    /// KI-Sprüche je Tür (Deutsch, Englisch), sobald vom Server geladen.
    @Published private(set) var sayings: [Int: (de: String, en: String)] = [:]
    /// Art des Spruchs je Tür (`tip`, `fact`, `mission`).
    @Published private(set) var kinds: [Int: String] = [:]
    /// Quizfragen der Quiz-Türen.
    @Published private(set) var quizzes: [Int: AdventQuiz] = [:]
    private let repository = AdventRepository.shared
    private let presenter = RewardedAdPresenter()
    private var uid = ""
    private var persisted: Set<Int> = []

    init() { muted = UserDefaults.standard.bool(forKey: "advent_muted") }

    /// Höchste offene Tür: Serverstand, sonst Gerätedatum.
    var openUpTo: Int { state?.openUpTo ?? AdventSeason.shared.openUpTo }
    func doorState(_ day: Int) -> DoorState {
        let state = AdventDays.state(day, openUpTo: openUpTo)
        return preview && state == .locked ? .earlier : state
    }

    func bind(uid: String) {
        guard self.uid != uid else { return }
        self.uid = uid
        let stored = UserDefaults.standard.array(forKey: "advent_\(AdventDays.year)_opened_\(uid)") as? [Int] ?? []
        persisted = Set(stored.filter { (1...AdventDays.doors).contains($0) })
        opened = persisted
    }

    func refresh() async {
        guard let fresh = try? await repository.state() else { return }
        state = fresh
        AdventSeason.shared.apply(fresh)
    }

    func loadSaying(_ day: Int) {
        guard sayings[day] == nil else { return }
        Task { if let value = try? await repository.saying(day: day) { sayings[day] = (value.de, value.en); kinds[day] = value.kind; if let quiz = value.quiz { quizzes[day] = quiz } } }
    }

    /// Werbung ansehen → ein Los für diese Tür (für ALLE Konten, auch Plus: die Werbung ist die Erlaubnis zur Teilnahme):
    /// Server reserviert eine Kennung, die Werbung läuft mit dieser Kennung, Google meldet das Ansehen an den Server, der Server
    /// schreibt das Los gut. Danach fragt die App kurz nach.
    func watchAd(day: Int, user: User) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let nonce = try await repository.reserve(day: day)
            guard await AdService.shared.prepare(for: user, allowPlus: true) else {
                message = featureText("Gerade ist keine Werbung verfügbar. Bitte später erneut versuchen.", "No ad is available right now. Please try again later.")
                return
            }
            switch await presenter.present(unitID: AdConfig.rewardedAdventID, userID: user.uid, customData: nonce) {
            case .rewarded:
                var credited = false
                for _ in 0..<8 where !credited {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if let fresh = try? await repository.state() { state = fresh; AdventSeason.shared.apply(fresh); credited = fresh.tickets.contains(day) }
                }
                message = credited ? featureText("Los im Topf! Viel Glück.", "Ticket is in the pot! Good luck.") : featureText("Dein Los wird gleich gutgeschrieben.", "Your ticket will be credited shortly.")
            case .cancelled:
                message = featureText("Werbung nicht bis zum Ende angesehen – kein Los.", "Ad not watched to the end – no ticket.")
            case .unavailable:
                message = featureText("Gerade ist keine Werbung verfügbar. Bitte später erneut versuchen.", "No ad is available right now. Please try again later.")
            }
        } catch let error as AdventError {
            switch error.reason {
            case "HAS_TICKET": message = featureText("Für diese Tür liegt schon ein Los im Topf.", "There is already a ticket for this door.")
            case "NOT_OPEN": message = featureText("Diese Tür ist noch nicht offen.", "This door isn't open yet.")
            case "DAILY": message = featureText("Für heute reicht es. Morgen geht es weiter.", "That's enough for today. Continue tomorrow.")
            case "AGE": message = featureText("Die Teilnahme ist erst ab 14 Jahren möglich.", "Taking part is possible from age 14.")
            case "GUARDIAN": message = featureText("Für die Teilnahme fehlt die Zustimmung deiner Eltern.", "Your parents' consent is missing for taking part.")
            default: message = featureText("Das hat gerade nicht geklappt. Bitte später erneut versuchen.", "That didn't work. Please try again later.")
            }
        } catch {
            message = featureText("Das hat gerade nicht geklappt. Bitte später erneut versuchen.", "That didn't work. Please try again later.")
        }
    }

    func canOpen(_ day: Int) -> Bool { preview || AdventDays.isOpenable(AdventDays.state(day, openUpTo: openUpTo)) }

    /// Öffnet die Tür; true, wenn sie dadurch neu geöffnet wurde. Im Vorschau-Modus wird nichts gespeichert.
    func open(_ day: Int) -> Bool {
        guard canOpen(day) else { return false }
        let isNew = !opened.contains(day)
        opened.insert(day)
        if !preview {
            persisted.insert(day)
            UserDefaults.standard.set(Array(persisted).sorted(), forKey: "advent_\(AdventDays.year)_opened_\(uid)")
        }
        return isNew
    }
}
