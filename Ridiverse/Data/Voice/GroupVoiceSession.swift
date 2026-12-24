import Foundation
import UIKit
import FirebaseAuth
import LiveKit

/// Ein Teilnehmer im Voice-Raum (Identität = Firebase-UID, siehe Token-Vertrag).
struct VoiceParticipant: Identifiable, Equatable {
    let id: String
    let name: String
    let isSpeaking: Bool
    let isMuted: Bool
    let isLocal: Bool
}

/// Kapselt die LiveKit-Verbindung zum Funk einer Gruppe. Nur Audio, kein Video, keine Daten.
/// Es gibt genau eine Sitzung für die ganze App: Sie läuft bei ausgeschaltetem Bildschirm und außerhalb des Chats weiter
/// (`GroupActivityBanner` zeigt das an) und endet durch Verlassen, Abmelden, 5 Minuten allein oder nach 2 Stunden.
/// Bewusst ohne Delegate-Protokoll: ein kurzer Abgleich liest Teilnehmer und Verbindungsstatus aus dem Room.
@MainActor
final class GroupVoiceSession: ObservableObject {
    static let shared = GroupVoiceSession()

    enum Phase: Equatable { case idle, connecting, connected }
    /// Ende ohne eigenes Zutun.
    enum EndReason: Equatable { case connectionLost, alone, timeLimit, closedByServer }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var participants: [VoiceParticipant] = []
    @Published private(set) var micOn = false
    @Published private(set) var reconnecting = false
    /// Telefonanruf, Siri o. Ä.: Der Funk pausiert und läuft danach von selbst weiter.
    @Published private(set) var interrupted = false
    @Published private(set) var endReason: EndReason?
    @Published private(set) var groupId: String?
    @Published private(set) var groupName = ""

    private var room: Room?
    private var pollTask: Task<Void, Never>?
    private var observer: VoiceAudioObserver?
    private var startedAt: TimeInterval = 0
    private var aloneSince: TimeInterval?
    private static let aloneSeconds: TimeInterval = 5 * 60
    private static let maximumSeconds: TimeInterval = 2 * 60 * 60

    private init() {
        // Abmelden oder Kontowechsel: Der Funk gehört zum bisherigen Konto.
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor in
                guard let self, self.phase != .idle, uid != self.accountUid else { return }
                await self.leave()
            }
        }
    }
    private var accountUid: String?

    /// true, wenn genau diese Gruppe gerade funkt.
    func isActive(in groupId: String) -> Bool { phase != .idle && self.groupId == groupId }

    /// Verbindet mit dem Raum. `wantsMic`: Mikrofon gleich einschalten (nur wenn die Freigabe vorliegt).
    func connect(groupId: String, groupName: String, url: String, token: String, wantsMic: Bool) async throws {
        guard phase == .idle else { return }
        phase = .connecting
        endReason = nil
        accountUid = Auth.auth().currentUser?.uid
        self.groupId = groupId
        self.groupName = groupName
        do { try VoiceAudioSession.activate() } catch { reset(); throw error }

        let newRoom = Room()
        room = newRoom
        do {
            try await newRoom.connect(url: url, token: token)
        } catch {
            guard room === newRoom else { return }   // inzwischen abgebrochen
            await leave()
            throw error
        }
        guard room === newRoom else { await newRoom.disconnect(); return }   // während des Verbindens verlassen

        phase = .connected
        startedAt = ProcessInfo.processInfo.systemUptime
        observer = VoiceAudioObserver(
            onInterruption: { began in Task { @MainActor in GroupVoiceSession.shared.interruption(began: began) } },
            onCategoryChange: { Task { @MainActor in GroupVoiceSession.shared.reclaimAudio() } }
        )
        if wantsMic { _ = await setMicrophone(true) }
        refresh(newRoom)
        startPolling(newRoom)
    }

    /// Schaltet das eigene Mikrofon. Gibt false zurück, wenn das System es nicht erlaubt.
    @discardableResult
    func setMicrophone(_ on: Bool) async -> Bool {
        guard let room, phase == .connected else { return false }
        do {
            _ = try await room.localParticipant.setMicrophone(enabled: on)
            micOn = on
            return true
        } catch {
            micOn = room.localParticipant.isMicrophoneEnabled()
            return false
        }
    }

    /// Verlässt den Raum und räumt Audio-Session und Abgleich auf. Mehrfaches Aufrufen ist unkritisch.
    func leave() async {
        // Ohne aktive Sitzung nichts anfassen (sonst würde die Audio-Session laufender Feed-Videos zurückgesetzt).
        guard phase != .idle || room != nil else { return }
        let old = room
        reset()
        if let old { await old.disconnect() }
        // Inzwischen schon wieder beigetreten: Die neue Sitzung behält ihre Audio-Session.
        if phase == .idle { VoiceAudioSession.restorePlayback() }
    }

    func clearEndReason() { endReason = nil }

    private func reset() {
        pollTask?.cancel()
        pollTask = nil
        observer = nil
        room = nil
        phase = .idle
        participants = []
        micOn = false
        reconnecting = false
        interrupted = false
        aloneSince = nil
        groupId = nil
        groupName = ""
    }

    private func end(_ reason: EndReason) {
        guard phase != .idle else { return }
        endReason = reason
        Task { await leave() }
    }

    // MARK: Unterbrechungen

    private func interruption(began: Bool) {
        guard phase == .connected else { return }
        interrupted = began
        guard !began else { return }
        resumeAudio()
    }

    private func resumeAudio() {
        try? VoiceAudioSession.activate()
        // Die Aufnahme neu anstoßen; nach einem Telefonat steht sie sonst je nach Gerät still.
        guard micOn else { return }
        Task {
            await setMicrophone(false)
            await setMicrophone(true)
        }
    }

    /// Feed und Storys stellen die Audio-Session auf reine Wiedergabe um; bei laufendem Funk zurückholen.
    private func reclaimAudio() {
        guard phase == .connected, micOn, !interrupted, !VoiceAudioSession.allowsRecording else { return }
        try? VoiceAudioSession.activate()
    }

    // MARK: Abgleich

    private func startPolling(_ room: Room) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                // Ohne sichtbare Sprechanzeige genügt ein seltener Abgleich (Akku, Wärme).
                let visible = UIApplication.shared.applicationState == .active
                do { try await Task.sleep(nanoseconds: visible ? 500_000_000 : 5_000_000_000) } catch { return }
                guard let self else { return }
                self.refresh(room)
            }
        }
    }

    private func refresh(_ room: Room) {
        guard self.room === room, phase == .connected else { return }
        switch room.connectionState {
        case .connected:
            if reconnecting { reconnecting = false }
        case .disconnected:
            let type = room.disconnectError?.type
            end(type == .participantRemoved || type == .roomDeleted ? .closedByServer : .connectionLost)
            return
        default:
            if !reconnecting { reconnecting = true }
        }
        // iOS meldet das Ende einer Unterbrechung nicht immer: Wer die App wieder benutzt, telefoniert nicht mehr.
        if interrupted, UIApplication.shared.applicationState == .active, (try? VoiceAudioSession.activate()) != nil { interruption(began: false) }

        var list = [participant(room.localParticipant, isLocal: true)]
        list += room.remoteParticipants.values
            .map { participant($0, isLocal: false) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if list != participants { participants = list }
        let mic = room.localParticipant.isMicrophoneEnabled()
        if mic != micOn { micOn = mic }
        checkLimits(isAlone: room.remoteParticipants.isEmpty)
    }

    /// Spart Freiminuten. Der Server trennt zusätzlich selbst (`sweepGroupVoice`), auch bei älteren Apps.
    private func checkLimits(isAlone: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if !isAlone { aloneSince = nil } else if aloneSince == nil { aloneSince = now }
        if let aloneSince, now - aloneSince >= Self.aloneSeconds { end(.alone) }
        else if now - startedAt >= Self.maximumSeconds { end(.timeLimit) }
    }

    private func participant(_ source: Participant, isLocal: Bool) -> VoiceParticipant {
        VoiceParticipant(
            id: source.identity?.stringValue ?? (isLocal ? "local" : "unknown"),
            name: source.name ?? "",
            isSpeaking: source.isSpeaking,
            isMuted: !source.isMicrophoneEnabled(),
            isLocal: isLocal
        )
    }
}
