import Foundation

/// Anzeige-Daten eines Chat-Teilnehmers (denormalisiert in conversations/{id}.participantInfo).
struct ChatParticipant: Equatable {
    var uid: String
    var username: String = ""
    var avatarUrl: String? = nil
    var isVerified: Bool = false

    var asFirestoreData: [String: Any] {
        ["username": username, "avatarUrl": avatarUrl ?? NSNull(), "isVerified": isVerified]
    }
}

/// Firestore-Dokument: conversations/{uidA_uidB} – private 1:1-Konversation. Spiegelt
/// data/model/Chat.kt (Android). Die Dokument-ID besteht aus beiden UIDs (sortiert, mit "_"
/// verbunden). Die erste Nachricht erzeugt die Konversation als Chat-Anfrage ("pending"); erst wenn
/// die angefragte Person annimmt ("accepted"), können beide frei schreiben. "declined" = abgelehnt.
struct Conversation: Identifiable, Equatable {
    static let statusPending = "pending"
    static let statusAccepted = "accepted"
    static let statusDeclined = "declined"

    var id: String
    var participants: [String]
    var status: String
    var requestedBy: String
    var requestedTo: String
    var participantInfo: [String: ChatParticipant]
    var lastMessageText: String
    var lastMessageSenderUid: String
    var lastMessageAtEpochMillis: Int64
    var createdAtEpochMillis: Int64
    var updatedAtEpochMillis: Int64
    var readAt: [String: Int64]
    var isSystemConversation: Bool
    /// Gewinner-Chat des Adventskalenders: In der Liste dieses Kontos (Admin) komplett rot markiert.
    var highlightFor: String?

    init(id: String, data: [String: Any]) {
        self.id = id
        highlightFor = data.str("highlightFor")
        isSystemConversation = data.bool("isSystemConversation")
        participants = data.strings("participants")
        status = data.str("status") ?? Conversation.statusPending
        requestedBy = data.string("requestedBy")
        requestedTo = data.string("requestedTo")
        var info: [String: ChatParticipant] = [:]
        if let raw = data["participantInfo"] as? [String: Any] {
            for (uid, value) in raw {
                guard let map = value as? [String: Any] else { continue }
                info[uid] = ChatParticipant(
                    uid: uid,
                    username: map.string("username"),
                    avatarUrl: map.str("avatarUrl"),
                    isVerified: map.bool("isVerified")
                )
            }
        }
        participantInfo = info
        lastMessageText = data.string("lastMessageText")
        lastMessageSenderUid = data.string("lastMessageSenderUid")
        lastMessageAtEpochMillis = data.int64("lastMessageAtEpochMillis")
        createdAtEpochMillis = data.int64("createdAtEpochMillis")
        updatedAtEpochMillis = data.int64("updatedAtEpochMillis")
        var read: [String: Int64] = [:]
        if let raw = data["readAt"] as? [String: Any] {
            for (uid, value) in raw {
                read[uid] = (value as? NSNumber)?.int64Value ?? 0
            }
        }
        readAt = read
    }

    static func id(_ uidA: String, _ uidB: String) -> String {
        [uidA, uidB].sorted().joined(separator: "_")
    }

    var isPending: Bool { status == Conversation.statusPending }
    var isAccepted: Bool { status == Conversation.statusAccepted }
    var isDeclined: Bool { status == Conversation.statusDeclined }
    var sortKey: Int64 { max(updatedAtEpochMillis, lastMessageAtEpochMillis) }

    func otherUid(_ me: String) -> String {
        participants.first { $0 != me } ?? ""
    }

    func other(_ me: String) -> ChatParticipant {
        let uid = otherUid(me)
        return participantInfo[uid] ?? ChatParticipant(uid: uid)
    }

    /// Ungelesen = letzte Nachricht kam von der anderen Person und ist neuer als mein Lesezeitpunkt.
    func isUnread(for me: String) -> Bool {
        !lastMessageSenderUid.isEmpty && lastMessageSenderUid != me && lastMessageAtEpochMillis > (readAt[me] ?? 0)
    }
}

/// Ein geteilter Standort (einmalig, kein laufendes Tracking) – Punkt in Zeit, keine Live-Aktualisierung.
struct SharedLocation: Equatable {
    var lat: Double
    var lng: Double

    var asFirestoreData: [String: Any] { ["lat": lat, "lng": lng] }

    init(lat: Double, lng: Double) { self.lat = lat; self.lng = lng }
    init?(_ data: [String: Any]?) {
        guard let data, let lat = (data["lat"] as? NSNumber)?.doubleValue, let lng = (data["lng"] as? NSNumber)?.doubleValue else { return nil }
        self.lat = lat; self.lng = lng
    }
}

/// Firestore-Dokument: conversations/{id}/messages/{messageId} bzw. groups/{id}/messages/{messageId}.
/// Die Anfrage-Nachricht (nur 1:1) heißt "request". Ein Standort-Teilen hat `location` gesetzt und
/// dafür leeren `text` (siehe SharedLocation).
struct ChatMessage: Identifiable, Equatable {
    static let requestMessageId = "request"
    static let maxLength = 2000

    var id: String
    var senderUid: String
    var text: String
    var createdAtEpochMillis: Int64
    var location: SharedLocation?
    var photoId: String?
    var photoExpiresAt: Int64 = 0

    var isLocationShare: Bool { location != nil }

    init(id: String, data: [String: Any]) {
        self.id = id
        senderUid = data.string("senderUid")
        text = data.string("text")
        createdAtEpochMillis = data.int64("createdAtEpochMillis")
        location = SharedLocation(data["location"] as? [String: Any])
        photoId = data["photoId"] as? String
        photoExpiresAt = (data["photoExpiresAt"] as? NSNumber)?.int64Value ?? 0
    }
}

/// Firestore-Dokument: groups/{groupId} – ein Gruppenchat aus bereits angenommenen 1:1-Kontakten.
/// `members` sind beigetreten, `invited` eingeladen (müssen selbst noch zustimmen). Spiegelt
/// data/model/ChatGroup.kt (Android).
struct ChatGroup: Identifiable, Equatable {
    static let maxNameLength = 60
    static let maxInvites = 49

    var id: String
    var name: String
    var createdBy: String
    var members: [String]
    var invited: [String]
    var memberInfo: [String: ChatParticipant]
    var lastMessageText: String
    var lastMessageSenderUid: String
    var lastMessageAtEpochMillis: Int64
    var createdAtEpochMillis: Int64
    var updatedAtEpochMillis: Int64
    var readAt: [String: Int64]

    init(id: String, data: [String: Any]) {
        self.id = id
        name = data.string("name")
        createdBy = data.string("createdBy")
        members = data.strings("members")
        invited = data.strings("invited")
        var info: [String: ChatParticipant] = [:]
        if let raw = data["memberInfo"] as? [String: Any] {
            for (uid, value) in raw {
                guard let map = value as? [String: Any] else { continue }
                info[uid] = ChatParticipant(uid: uid, username: map.string("username"), avatarUrl: map.str("avatarUrl"), isVerified: map.bool("isVerified"))
            }
        }
        memberInfo = info
        lastMessageText = data.string("lastMessageText")
        lastMessageSenderUid = data.string("lastMessageSenderUid")
        lastMessageAtEpochMillis = data.int64("lastMessageAtEpochMillis")
        createdAtEpochMillis = data.int64("createdAtEpochMillis")
        updatedAtEpochMillis = data.int64("updatedAtEpochMillis")
        var read: [String: Int64] = [:]
        if let raw = data["readAt"] as? [String: Any] {
            for (uid, value) in raw { read[uid] = (value as? NSNumber)?.int64Value ?? 0 }
        }
        readAt = read
    }

    func isMember(_ uid: String) -> Bool { members.contains(uid) }
    func isInvited(_ uid: String) -> Bool { invited.contains(uid) }
    var sortKey: Int64 { max(updatedAtEpochMillis, lastMessageAtEpochMillis) }
    func isUnread(for me: String) -> Bool {
        !lastMessageSenderUid.isEmpty && lastMessageSenderUid != me && lastMessageAtEpochMillis > (readAt[me] ?? 0)
    }
}

/// Kurzform eines Zeitpunkts wie in iOS-Nachrichtenlisten: "14:05", "Gestern", "Mo." bzw. "12.03.26".
func chatTimeLabel(_ epochMillis: Int64) -> String {
    guard epochMillis > 0 else { return "" }
    let date = Date(timeIntervalSince1970: TimeInterval(epochMillis) / 1000)
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "de_DE")
    if calendar.isDateInToday(date) {
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
    if calendar.isDateInYesterday(date) { return "Gestern" }
    if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 {
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
    formatter.dateFormat = "dd.MM.yy"
    return formatter.string(from: date)
}
