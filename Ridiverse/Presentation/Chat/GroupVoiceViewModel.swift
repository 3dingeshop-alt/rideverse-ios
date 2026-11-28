import Foundation
import Combine

/// Zustand und Logik des Gruppen-Voice-Chats. Verfügbarkeit entscheidet der Server (`getGroupVoiceState`),
/// diese Klasse übersetzt nur in UI-Zustände und steuert die Sitzung (`GroupVoiceSession`).
@MainActor
final class GroupVoiceViewModel: ObservableObject {
    enum Availability: Equatable {
        /// Zustand wird noch geprüft.
        case checking
        /// Nichts anzeigen (not-member, Fehler beim Abruf).
        case hidden
        /// Voice Chat (noch) nicht verfügbar (disabled, not-configured, unbekannter Grund): dezente Zeile, kein Knopf.
        case comingSoon
        /// Der Ersteller hat kein Plus: nur Hinweis.
        case creatorNotPlus
        /// Beitreten möglich.
        case ready
    }

    @Published private(set) var availability: Availability = .checking
    @Published private(set) var isJoining = false
    @Published var toast: String?

    let session = GroupVoiceSession()
    private let groupId: String
    private let repo = GroupVoiceRepository.shared
    private var forwarding: AnyCancellable?

    init(groupId: String) {
        self.groupId = groupId
        // Änderungen der Sitzung (Teilnehmer, Sprechanzeige, Mikrofon) an die View weiterreichen.
        forwarding = session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Fragt den Server nach dem Voice-Zustand der Gruppe. Eine laufende Sitzung bleibt unberührt.
    func load() async {
        guard session.phase == .idle else { return }
        do {
            let state = try await repo.state(groupId: groupId)
            availability = Self.availability(for: state)
        } catch {
            // V3: Auch ein fehlgeschlagener Abruf (z. B. Voice-Funktion noch nicht deployt) zeigt „bald verfügbar“ statt nichts (wie Android).
            availability = .comingSoon
        }
    }

    /// Wie Android (`VoiceMachine.phaseFor`): ok → Beitreten; creator-not-plus → Hinweis; not-member → ausgeblendet;
    /// alles andere (disabled, not-configured, unbekannt) und ein fehlgeschlagener Abruf → „bald verfügbar“.
    static func availability(for state: GroupVoiceState) -> Availability {
        switch state.reason {
        case "ok": return state.available ? .ready : .comingSoon
        case "creator-not-plus": return .creatorNotPlus
        case "not-member": return .hidden
        default: return .comingSoon
        }
    }

    func join() async {
        guard availability == .ready, !isJoining, session.phase == .idle else { return }
        isJoining = true
        defer { isJoining = false }
        // Das Mikrofonrecht wird erst jetzt angefragt (nicht beim Öffnen der Gruppe). Ohne Recht wird nur zugehört.
        let micAllowed = await VoiceAudioSession.requestMicrophone()
        do {
            let token = try await repo.token(groupId: groupId)
            try await session.connect(url: token.url, token: token.token, wantsMic: micAllowed)
            if !micAllowed { toast = Self.microphoneDeniedText }
        } catch let error as GroupVoiceError {
            apply(error)
        } catch {
            toast = GroupVoiceError(reason: "").errorDescription
        }
    }

    func leave() async { await session.leave() }

    func toggleMicrophone() async {
        if session.micOn {
            await session.setMicrophone(false)
            return
        }
        guard await VoiceAudioSession.requestMicrophone() else { toast = Self.microphoneDeniedText; return }
        let enabled = await session.setMicrophone(true)
        if !enabled { toast = Self.microphoneDeniedText }
    }

    func noteConnectionDropped() {
        toast = featureText("Der Voice Chat wurde beendet (Verbindung unterbrochen).", "Voice chat ended (connection lost).")
    }

    private func apply(_ error: GroupVoiceError) {
        switch error.reason {
        case "CREATOR_NOT_PLUS": availability = .creatorNotPlus
        case "VOICE_DISABLED", "VOICE_NOT_CONFIGURED":
            // Die Zeile „bald verfügbar“ ersetzt den Hinweis; kein zusätzlicher Toast.
            availability = .comingSoon
            return
        case "NOT_MEMBER": availability = .hidden
        default: break
        }
        toast = error.errorDescription
    }

    private static var microphoneDeniedText: String {
        featureText("Mikrofon nicht erlaubt: Du hörst nur zu. Erlaube das Mikrofon in den iOS-Einstellungen.", "Microphone not allowed: you can only listen. Allow the microphone in iOS Settings.")
    }
}
