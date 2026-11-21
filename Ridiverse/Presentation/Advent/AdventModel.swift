import Foundation
import AVFoundation
import SwiftUI

/// Zustand einer Tür relativ zum heutigen Datum. Spiegel zu Android `DoorState`.
enum DoorState { case locked, today, earlier }

/// Datumslogik des Adventskalenders: 24 Türen, Tür N öffnet am N. Dezember 2026 (Mitternacht, Gerätezeit).
enum AdventDays {
    static let year = 2026
    static let doors = 24

    static func doorDate(_ day: Int, calendar: Calendar = .current) -> Date {
        let clamped = min(max(day, 1), doors)
        return calendar.date(from: DateComponents(year: year, month: 12, day: clamped)) ?? Date()
    }

    static func state(_ day: Int, today: Date = Date(), calendar: Calendar = .current) -> DoorState {
        let start = calendar.startOfDay(for: today), door = calendar.startOfDay(for: doorDate(day, calendar: calendar))
        if start < door { return .locked }
        if start == door { return .today }
        return .earlier
    }

    /// Der Kalender erscheint 7 Tage vor dem 1. Advent (29.11.2026) in der Tab-Leiste und bleibt bis kurz nach Weihnachten.
    static func seasonActive(_ today: Date = Date(), calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: today)
        guard let from = calendar.date(from: DateComponents(year: year, month: 11, day: 22)),
              let to = calendar.date(from: DateComponents(year: year, month: 12, day: 26)) else { return false }
        return start >= from && start <= to
    }

    static func isOpenable(_ state: DoorState) -> Bool { state != .locked }
}

/// Inhalte der 24 Türen: je ein kurzer Weihnachtsgruß mit einem Tipp für die kalte Jahreszeit (nur DE/EN).
/// Spiegel zu Android `AdventTexts`. Keine Gewinn- oder Losbezüge – die Spielregeln stehen noch nicht fest.
enum AdventTexts {
    static let shortTitles: [(de: String, en: String)] = [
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

    func pauseLoop() { loop?.pause() }

    func playDing() {
        ding = player("advent_ding", "wav")
        ding?.volume = 0.9
        ding?.play()
    }

    func stop() { loop?.stop(); loop = nil; ding?.stop(); ding = nil }
}

/// Zustand: welche Türen dieses Konto geöffnet hat, Ton an/aus, Vorschau (nur Admin). Nur auf dem Gerät gespeichert.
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
    private let repository = AdventRepository.shared
    private let presenter = RewardedAdPresenter()
    private var uid = ""
    private var persisted: Set<Int> = []

    init() { muted = UserDefaults.standard.bool(forKey: "advent_muted") }

    func bind(uid: String) {
        guard self.uid != uid else { return }
        self.uid = uid
        let stored = UserDefaults.standard.array(forKey: "advent_\(AdventDays.year)_opened_\(uid)") as? [Int] ?? []
        persisted = Set(stored.filter { (1...AdventDays.doors).contains($0) })
        opened = persisted
    }

    func refresh() async {
        if let fresh = try? await repository.state() { state = fresh }
    }

    func loadSaying(_ day: Int) {
        guard sayings[day] == nil else { return }
        Task { if let value = try? await repository.saying(day: day) { sayings[day] = value } }
    }

    /// Werbung ansehen → ein Los für diese Tür: Server reserviert eine Kennung, die Werbung läuft mit dieser Kennung, Google meldet
    /// das Ansehen an den Server, der Server schreibt das Los gut. Danach fragt die App kurz nach.
    func watchAd(day: Int, user: User) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let nonce = try await repository.reserve(day: day)
            guard await AdService.shared.prepare(for: user) else {
                message = featureText("Gerade ist keine Werbung verfügbar. Bitte später erneut versuchen.", "No ad is available right now. Please try again later.")
                return
            }
            switch await presenter.present(unitID: AdConfig.rewardedAdventID, userID: user.uid, customData: nonce) {
            case .rewarded:
                var credited = false
                for _ in 0..<8 where !credited {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if let fresh = try? await repository.state() { state = fresh; credited = fresh.tickets.contains(day) }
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

    func canOpen(_ day: Int) -> Bool { preview || AdventDays.isOpenable(AdventDays.state(day)) }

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
