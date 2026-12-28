import Foundation
import FirebaseAuth
import FirebaseFirestore

enum ChatError: LocalizedError {
    case notSignedIn
    case selfChat
    case empty
    case tooLong
    case requestStillPending
    case requestDeclined
    case profileMissing
    case blocked

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return featureText("Nicht angemeldet.", "Not signed in.")
        case .selfChat: return featureText("Du kannst dir nicht selbst schreiben.", "You cannot message yourself.")
        case .empty: return featureText("Bitte gib eine Nachricht ein.", "Please enter a message.")
        case .tooLong: return featureText("Die Nachricht ist zu lang (max. \(ChatMessage.maxLength) Zeichen).", "The message is too long (max. \(ChatMessage.maxLength) characters).")
        case .requestStillPending: return featureText("Deine Chat-Anfrage ist noch offen. Du kannst weiterschreiben, sobald sie angenommen wurde.", "Your chat request is still open. You can keep writing once it is accepted.")
        case .requestDeclined: return featureText("Diese Person hat deine Chat-Anfrage abgelehnt.", "This person declined your chat request.")
        case .profileMissing: return featureText("Dieses Profil gibt es nicht mehr.", "This profile no longer exists.")
        case .blocked: return featureText("Nachricht konnte nicht gesendet werden. Möglicherweise hat dich diese Person blockiert.", "The message could not be sent. This person may have blocked you.")
        }
    }
}

/// Private 1:1-Direktnachrichten mit Anfrage/Annahme (Pendant zu ChatRepositoryImpl.kt).
/// Absender und Teilnehmer kommen IMMER aus der live laufenden Firebase-Auth-Sitzung.
final class ChatRepository {
    private var db: Firestore { Firestore.firestore() }
    var myUid: String? { Auth.auth().currentUser?.uid }

    private func conversationRef(_ id: String) -> DocumentReference {
        db.collection("conversations").document(id)
    }

    // MARK: - Live-Listener

    /// Alle eigenen Konversationen (Chats + Anfragen), neueste zuerst. Ohne orderBy, damit kein
    /// zusammengesetzter Index nötig ist.
    func observeConversations(
        onChange: @escaping ([Conversation]) -> Void,
        onError: @escaping (Error) -> Void
    ) -> ListenerRegistration? {
        guard let me = myUid else {
            onChange([])
            return nil
        }
        return db.collection("conversations")
            .whereField("participants", arrayContains: me)
            .addSnapshotListener { snapshot, error in
                if let error {
                    onError(error)
                    return
                }
                let list = (snapshot?.documents ?? [])
                    .map { Conversation(id: $0.documentID, data: $0.data()) }
                    .sorted { $0.sortKey > $1.sortKey }
                onChange(list)
            }
    }

    func observeConversation(
        id: String,
        onChange: @escaping (Conversation?) -> Void,
        onError: @escaping (Error) -> Void
    ) -> ListenerRegistration {
        conversationRef(id).addSnapshotListener { snapshot, error in
            if let error {
                onError(error)
                return
            }
            guard let snapshot, snapshot.exists, let data = snapshot.data() else {
                onChange(nil)
                return
            }
            onChange(Conversation(id: snapshot.documentID, data: data))
        }
    }

    func observeMessages(
        id: String,
        onChange: @escaping ([ChatMessage]) -> Void,
        onError: @escaping (Error) -> Void
    ) -> ListenerRegistration {
        conversationRef(id).collection("messages")
            .order(by: "createdAtEpochMillis")
            .limit(toLast: 300)
            .addSnapshotListener { snapshot, error in
                if let error {
                    onError(error)
                    return
                }
                onChange((snapshot?.documents ?? []).filter { $0.data()["isHiddenByModerator"] as? Bool != true }.map { ChatMessage(id: $0.documentID, data: $0.data()) })
            }
    }

    // MARK: - Schreiben

    /// Schreibt [otherUid] an. Ohne bestehende Konversation entsteht eine Chat-Anfrage mit dieser
    /// ersten Nachricht; eine Anfrage an mich wird durch das Antworten angenommen.
    /// `messageId` (optional, vom Gerät erzeugt): damit die sofort angezeigte Nachricht wiedererkannt wird.
    func send(to otherUid: String, text raw: String, messageId: String? = nil) async throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ChatError.empty }
        guard text.count <= ChatMessage.maxLength else { throw ChatError.tooLong }
        try await writeMessage(to: otherUid, fields: ["text": text], preview: String(text.prefix(200)), messageId: messageId)
    }

    /// V3: Ende-zu-Ende-verschlüsselte Nachricht (siehe `ChatE2E`). Der Server und die Chatliste sehen nur einen Hinweis.
    func sendSealed(to otherUid: String, sealed: String, messageId: String? = nil) async throws {
        guard ChatE2E.isEncrypted(sealed), sealed.count <= ChatMessage.maxLength else { throw ChatError.tooLong }
        try await writeMessage(to: otherUid, fields: ["text": sealed], preview: ChatE2E.previewText, messageId: messageId)
    }

    /// Einmaliges Standort-Teilen (kein laufendes Tracking – dafür die bestehende „Freunde-Karte“).
    func shareLocation(to otherUid: String, lat: Double, lng: Double) async throws {
        try await writeMessage(to: otherUid, fields: ["text": "", "location": ["lat": lat, "lng": lng]], preview: featureText("📍 Standort geteilt", "📍 Location shared"))
    }

    /// Gemeinsamer Ablauf für Text- und Standort-Nachrichten (Pendant zu writeMessage in ChatRepositoryImpl.kt).
    private func writeMessage(to otherUid: String, fields: [String: Any], preview: String, messageId: String? = nil) async throws {
        guard let me = myUid else { throw ChatError.notSignedIn }
        guard !otherUid.isEmpty, otherUid != me else { throw ChatError.selfChat }

        let id = Conversation.id(me, otherUid)
        let ref = conversationRef(id)
        let now = Int64.nowMillis
        var messageData = fields
        messageData["senderUid"] = me
        messageData["createdAtEpochMillis"] = now

        do {
            let snapshot = try await ref.getDocument()
            if !snapshot.exists {
                // Konversation + Anfrage-Nachricht in EINEM Batch (die Regel prüft per getAfter).
                let mine = try await participant(me)
                let other = try await participant(otherUid)
                let batch = db.batch()
                batch.setData([
                    "participants": [me, otherUid].sorted(),
                    "status": Conversation.statusPending,
                    "requestedBy": me,
                    "requestedTo": otherUid,
                    "participantInfo": [me: mine.asFirestoreData, otherUid: other.asFirestoreData],
                    "lastMessageText": preview,
                    "lastMessageSenderUid": me,
                    "lastMessageAtEpochMillis": now,
                    "createdAtEpochMillis": now,
                    "updatedAtEpochMillis": now,
                    "readAt": [me: now, otherUid: Int64(0)],
                ], forDocument: ref)
                batch.setData(messageData, forDocument: ref.collection("messages").document(ChatMessage.requestMessageId))
                try await batch.commit()
                return
            }

            let conversation = Conversation(id: id, data: snapshot.data() ?? [:])
            if conversation.isPending && conversation.requestedBy == me { throw ChatError.requestStillPending }
            if conversation.isDeclined && conversation.requestedBy == me { throw ChatError.requestDeclined }
            if !conversation.isAccepted { try await accept(id: id) }

            let batch = db.batch()
            let messages = ref.collection("messages")
            batch.setData(messageData, forDocument: messageId.map { messages.document($0) } ?? messages.document())
            batch.updateData([
                "lastMessageText": preview,
                "lastMessageSenderUid": me,
                "lastMessageAtEpochMillis": now,
                "updatedAtEpochMillis": now,
                "readAt.\(me)": now,
            ], forDocument: ref)
            try await batch.commit()
        } catch let error as NSError where error.domain == FirestoreErrorDomain && error.code == 7 {
            // 7 = PERMISSION_DENIED: typischerweise blockiert.
            throw ChatError.blocked
        }
    }

    func accept(id: String) async throws {
        guard let me = myUid else { throw ChatError.notSignedIn }
        let now = Int64.nowMillis
        try await conversationRef(id).updateData([
            "status": Conversation.statusAccepted,
            "updatedAtEpochMillis": now,
            "readAt.\(me)": now,
        ])
    }

    func decline(id: String) async throws {
        guard let me = myUid else { throw ChatError.notSignedIn }
        let now = Int64.nowMillis
        try await conversationRef(id).updateData([
            "status": Conversation.statusDeclined,
            "updatedAtEpochMillis": now,
            "readAt.\(me)": now,
        ])
    }

    func markRead(id: String) async {
        guard let me = myUid else { return }
        try? await conversationRef(id).updateData(["readAt.\(me)": Int64.nowMillis])
    }

    private func participant(_ uid: String) async throws -> ChatParticipant {
        let snapshot = try await db.collection("users").document(uid).getDocument()
        guard let data = snapshot.data() else { throw ChatError.profileMissing }
        return ChatParticipant(
            uid: uid,
            username: data.string("username"),
            avatarUrl: data.str("avatarUrl"),
            isVerified: data.bool("isVerified")
        )
    }
}
