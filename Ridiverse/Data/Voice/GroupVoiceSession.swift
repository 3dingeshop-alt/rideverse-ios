import Foundation
import AVFoundation
import LiveKit

/// Ein Teilnehmer im Voice-Raum (Identität = Firebase-UID, siehe Token-Vertrag).
struct VoiceParticipant: Identifiable, Equatable {
    let id: String
    let name: String
    let isSpeaking: Bool
    let isMuted: Bool
    let isLocal: Bool
}

/// Audio-Session für den Voice Chat. Beim Verlassen wird der Zustand wiederhergestellt, den `RidiverseApp` beim Start setzt
/// (.playback / .moviePlayback), damit Feed-Videos danach wieder normal laufen.
enum VoiceAudioSession {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)
    }

    static func restorePlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// true, wenn der Nutzer die Mikrofonfreigabe erteilt hat (fragt bei „noch nicht entschieden“ nach).
    static func requestMicrophone() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted: return true
        case .denied: return false
        default:
            return await withCheckedContinuation { continuation in
                session.requestRecordPermission { continuation.resume(returning: $0) }
            }
        }
    }
}

/// Kapselt die LiveKit-Verbindung zu einem Gruppen-Voice-Raum. Nur Audio, kein Video, keine Daten.
/// Bewusst ohne Delegate-Protokoll: ein 0,5-s-Abgleich liest Teilnehmer und Verbindungsstatus aus dem Room.
@MainActor
final class GroupVoiceSession: ObservableObject {
    enum Phase: Equatable { case idle, connecting, connected }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var participants: [VoiceParticipant] = []
    @Published private(set) var micOn = false
    @Published private(set) var reconnecting = false
    /// true, wenn die Verbindung ohne eigenes Zutun endete (Netz weg, Raum geschlossen).
    @Published private(set) var droppedUnexpectedly = false

    private var room: Room?
    private var pollTask: Task<Void, Never>?
    private static let pollNanoseconds: UInt64 = 500_000_000

    /// Verbindet mit dem Raum. `wantsMic`: Mikrofon gleich einschalten (nur wenn die Freigabe vorliegt).
    func connect(url: String, token: String, wantsMic: Bool) async throws {
        guard phase == .idle else { return }
        phase = .connecting
        droppedUnexpectedly = false
        do { try VoiceAudioSession.activate() } catch { phase = .idle; throw error }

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
        if wantsMic { _ = await setMicrophone(true) }
        refresh(newRoom)
        startPolling(newRoom)
    }

    /// Schaltet das eigene Mikrofon. Gibt false zurück, wenn das System es nicht erlaubt.
    @discardableResult
    func setMicrophone(_ on: Bool) async -> Bool {
        guard let room, phase == .connected else { return false }
        do {
            try await room.localParticipant.setMicrophone(enabled: on)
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
        pollTask?.cancel()
        pollTask = nil
        let old = room
        room = nil
        phase = .idle
        participants = []
        micOn = false
        reconnecting = false
        if let old { await old.disconnect() }
        VoiceAudioSession.restorePlayback()
    }

    // MARK: Abgleich

    private func startPolling(_ room: Room) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: GroupVoiceSession.pollNanoseconds)
                guard let self, !Task.isCancelled else { return }
                self.refresh(room)
            }
        }
    }

    private func refresh(_ room: Room) {
        guard self.room === room, phase == .connected else { return }
        switch room.connectionState {
        case .connected:
            reconnecting = false
        case .disconnected:
            droppedUnexpectedly = true
            Task { await leave() }
            return
        default:
            reconnecting = true
        }
        var list = [participant(room.localParticipant, isLocal: true)]
        list += room.remoteParticipants.values
            .map { participant($0, isLocal: false) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if list != participants { participants = list }
        let mic = room.localParticipant.isMicrophoneEnabled()
        if mic != micOn { micOn = mic }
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
