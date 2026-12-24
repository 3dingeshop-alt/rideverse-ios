import Foundation
import Combine

/// Zustand und Logik des Gruppen-Funks. Verfügbarkeit entscheidet der Server (`getGroupVoiceState`),
/// diese Klasse übersetzt nur in UI-Zustände und steuert die app-weite Sitzung (`GroupVoiceSession.shared`).
@MainActor
final class GroupVoiceViewModel: ObservableObject {
    enum Availability: Equatable {
        /// Zustand wird noch geprüft.
        case checking
        /// Nichts anzeigen (not-member).
        case hidden
        /// Funk (noch) nicht verfügbar (disabled, not-configured, unbekannter Grund): nur Anzeige.
        case comingSoon
        /// Kontingent erschöpft; `reason` wie vom Server.
        case limit(reason: String)
        /// Beitreten möglich.
        case ready
    }

    @Published private(set) var availability: Availability = .checking
    @Published private(set) var isJoining = false
    @Published var toast: String?

    let session = GroupVoiceSession.shared
    private let groupId: String
    private let repo = GroupVoiceRepository.shared
    private var forwarding: AnyCancellable?

    init(groupId: String) {
        self.groupId = groupId
        // Änderungen der Sitzung (Teilnehmer, Sprechanzeige, Mikrofon) an die View weiterreichen.
        forwarding = session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// Diese Gruppe funkt gerade (die Sitzung kann auch zu einer anderen Gruppe gehören).
    var isConnected: Bool { session.phase == .connected && session.groupId == groupId }

    /// Fragt den Server nach dem Funk-Zustand der Gruppe. Eine laufende Sitzung bleibt unberührt.
    func load() async {
        guard !session.isActive(in: groupId) else { availability = .ready; return }
        do {
            availability = Self.availability(for: try await repo.state(groupId: groupId))
        } catch {
            // Auch ein fehlgeschlagener Abruf (z. B. Funktion noch nicht deployt) zeigt „bald verfügbar“ (wie Android).
            availability = .comingSoon
        }
    }

    static func availability(for state: GroupVoiceState) -> Availability {
        switch state.reason {
        case "ok": return state.available ? .ready : .comingSoon
        case "limit-month", "limit-day": return .limit(reason: state.reason)
        case "not-member": return .hidden
        default: return .comingSoon
        }
    }

    func join(groupName: String) async {
        guard availability == .ready, !isJoining, !session.isActive(in: groupId) else { return }
        isJoining = true
        defer { isJoining = false }
        // Das Mikrofonrecht wird erst jetzt angefragt (nicht beim Öffnen der Gruppe). Ohne Recht wird nur zugehört.
        let micAllowed = await VoiceAudioSession.requestMicrophone()
        do {
            let token = try await repo.token(groupId: groupId)
            await session.leave()   // höchstens ein Funk zur gleichen Zeit
            try await session.connect(groupId: groupId, groupName: groupName, url: token.url, token: token.token, wantsMic: micAllowed)
            if !micAllowed { toast = Self.microphoneDeniedText }
        } catch let error as GroupVoiceError {
            apply(error)
        } catch {
            toast = GroupVoiceError(reason: "").errorDescription
        }
    }

    func leave() async { await session.leave() }

    /// Beim Verlassen der Gruppe: nur den Funk dieser Gruppe beenden.
    func leaveIfActive() async { if session.isActive(in: groupId) { await session.leave() } }

    func toggleMicrophone() async {
        if session.micOn {
            await session.setMicrophone(false)
            return
        }
        guard await VoiceAudioSession.requestMicrophone() else { toast = Self.microphoneDeniedText; return }
        let enabled = await session.setMicrophone(true)
        if !enabled { toast = Self.microphoneDeniedText }
    }

    /// Zeigt einmal, warum der Funk ohne eigenes Zutun endete, und fragt den Zustand neu ab (z. B. Kontingent erschöpft).
    func noteEnd() {
        guard let reason = session.endReason else { return }
        session.clearEndReason()
        switch reason {
        case .connectionLost: toast = featureText("Der Funk wurde beendet (Verbindung unterbrochen).", "Voice chat ended (connection lost).")
        case .alone: toast = featureText("Der Funk wurde beendet, weil 5 Minuten niemand sonst dabei war.", "Voice chat ended because nobody else joined for 5 minutes.")
        case .timeLimit: toast = featureText("Der Funk endet nach 2 Stunden. Du kannst sofort wieder beitreten.", "Voice chat ends after 2 hours. You can rejoin right away.")
        case .closedByServer: toast = featureText("Der Funk wurde beendet (Zeit oder Kontingent aufgebraucht).", "Voice chat ended (time or allowance used up).")
        }
        Task { await load() }
    }

    private func apply(_ error: GroupVoiceError) {
        switch error.reason {
        case "VOICE_LIMIT_MONTH": availability = .limit(reason: "limit-month")
        case "VOICE_LIMIT_DAY": availability = .limit(reason: "limit-day")
        case "VOICE_DISABLED", "VOICE_NOT_CONFIGURED":
            // Die Anzeige „bald verfügbar“ ersetzt den Hinweis; kein zusätzlicher Toast.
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
