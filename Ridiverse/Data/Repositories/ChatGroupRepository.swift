import Foundation
import FirebaseAuth
import FirebaseFirestore

enum ChatGroupError: LocalizedError {
    case notSignedIn
    case emptyName
    case nameTooLong
    case noMembers
    case tooManyMembers
    case notInvited
    case profileMissing

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Nicht angemeldet."
        case .emptyName: return "Bitte einen Gruppennamen eingeben."
        case .nameTooLong: return "Der Gruppenname ist zu lang (max. \(ChatGroup.maxNameLength) Zeichen)."
        case .noMembers: return "Bitte mindestens eine Person auswählen."
        case .tooManyMembers: return "Höchstens \(ChatGroup.maxInvites) Personen pro Gruppe."
        case .notInvited: return "Du bist nicht (mehr) eingeladen."
        case .profileMissing: return "Dieses Profil gibt es nicht mehr."
        }
    }
}

/// Gruppenchats aus bereits angenommenen 1:1-Kontakten (Pendant zu ChatGroupRepositoryImpl.kt).
final class ChatGroupRepository {
    private var db: Firestore { Firestore.firestore() }
    var myUid: String? { Auth.auth().currentUser?.uid }

    private func groupRef(_ id: String) -> DocumentReference { db.collection("groups").document(id) }

    /// Alle Gruppen, in denen ich Mitglied bin ODER eingeladen wurde (zwei Listener, da Firestore
    /// kein OR über zwei whereField(arrayContains:) erlaubt).
    func observeGroups(onChange: @escaping ([ChatGroup]) -> Void) -> [ListenerRegistration] {
        guard let me = myUid else { onChange([]); return [] }
        var members: [ChatGroup] = [], invited: [ChatGroup] = []
        func emit() {
            let merged = (members + invited).reduce(into: [String: ChatGroup]()) { acc, g in acc[g.id] = g }
            onChange(Array(merged.values).sorted { $0.sortKey > $1.sortKey })
        }
        let r1 = db.collection("groups").whereField("members", arrayContains: me).addSnapshotListener { snapshot, _ in
            members = (snapshot?.documents ?? []).map { ChatGroup(id: $0.documentID, data: $0.data()) }
            emit()
        }
        let r2 = db.collection("groups").whereField("invited", arrayContains: me).addSnapshotListener { snapshot, _ in
            invited = (snapshot?.documents ?? []).map { ChatGroup(id: $0.documentID, data: $0.data()) }
            emit()
        }
        return [r1, r2]
    }

    func observeGroup(id: String, onChange: @escaping (ChatGroup?) -> Void, onError: @escaping (Error) -> Void) -> ListenerRegistration {
        groupRef(id).addSnapshotListener { snapshot, error in
            if let error { onError(error); return }
            guard let snapshot, snapshot.exists, let data = snapshot.data() else { onChange(nil); return }
            onChange(ChatGroup(id: snapshot.documentID, data: data))
        }
    }

    func observeMessages(id: String, onChange: @escaping ([ChatMessage]) -> Void, onError: @escaping (Error) -> Void) -> ListenerRegistration {
        groupRef(id).collection("messages").order(by: "createdAtEpochMillis").limit(toLast: 300)
            .addSnapshotListener { snapshot, error in
                if let error { onError(error); return }
                onChange((snapshot?.documents ?? []).map { ChatMessage(id: $0.documentID, data: $0.data()) })
            }
    }

    /// Legt eine neue Gruppe an; [memberUids] werden eingeladen (müssen selbst noch zustimmen).
    func createGroup(name raw: String, memberUids: [String]) async throws -> String {
        guard let me = myUid else { throw ChatGroupError.notSignedIn }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ChatGroupError.emptyName }
        guard name.count <= ChatGroup.maxNameLength else { throw ChatGroupError.nameTooLong }
        let invited = Array(Set(memberUids.filter { $0 != me }))
        guard !invited.isEmpty else { throw ChatGroupError.noMembers }
        guard invited.count <= ChatGroup.maxInvites else { throw ChatGroupError.tooManyMembers }

        let now = Int64.nowMillis
        let mine = try await participant(me)
        let ref = db.collection("groups").document()
        try await ref.setData([
            "name": name,
            "createdBy": me,
            "members": [me],
            "invited": invited,
            "memberInfo": [me: mine.asFirestoreData],
            "lastMessageText": "",
            "lastMessageSenderUid": "",
            "lastMessageAtEpochMillis": Int64(0),
            "createdAtEpochMillis": now,
            "updatedAtEpochMillis": now,
            "readAt": [me: now],
        ])
        return ref.documentID
    }

    func accept(id: String) async throws {
        guard let me = myUid else { throw ChatGroupError.notSignedIn }
        let snapshot = try await groupRef(id).getDocument()
        guard let data = snapshot.data() else { throw ChatGroupError.profileMissing }
        let group = ChatGroup(id: id, data: data)
        guard group.isInvited(me) else { throw ChatGroupError.notInvited }
        let now = Int64.nowMillis
        try await groupRef(id).updateData([
            "invited": group.invited.filter { $0 != me },
            "members": group.members + [me],
            "updatedAtEpochMillis": now,
            "readAt.\(me)": now,
        ])
    }

    func decline(id: String) async throws {
        guard let me = myUid else { throw ChatGroupError.notSignedIn }
        let snapshot = try await groupRef(id).getDocument()
        guard let data = snapshot.data() else { return }
        let group = ChatGroup(id: id, data: data)
        try await groupRef(id).updateData(["invited": group.invited.filter { $0 != me }, "updatedAtEpochMillis": Int64.nowMillis])
    }

    func leave(id: String) async throws {
        guard let me = myUid else { throw ChatGroupError.notSignedIn }
        let snapshot = try await groupRef(id).getDocument()
        guard let data = snapshot.data() else { return }
        let group = ChatGroup(id: id, data: data)
        try await groupRef(id).updateData(["members": group.members.filter { $0 != me }, "updatedAtEpochMillis": Int64.nowMillis])
    }

    func markRead(id: String) async {
        guard let me = myUid else { return }
        try? await groupRef(id).updateData(["readAt.\(me)": Int64.nowMillis])
    }

    func sendMessage(groupId: String, text raw: String) async throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ChatError.empty }
        guard text.count <= ChatMessage.maxLength else { throw ChatError.tooLong }
        try await writeMessage(groupId: groupId, fields: ["text": text], preview: String(text.prefix(200)))
    }

    func shareLocation(groupId: String, lat: Double, lng: Double) async throws {
        try await writeMessage(groupId: groupId, fields: ["text": "", "location": ["lat": lat, "lng": lng]], preview: featureText("📍 Standort geteilt", "📍 Location shared"))
    }

    private func writeMessage(groupId: String, fields: [String: Any], preview: String) async throws {
        guard let me = myUid else { throw ChatGroupError.notSignedIn }
        let now = Int64.nowMillis
        var messageData = fields
        messageData["senderUid"] = me
        messageData["createdAtEpochMillis"] = now
        let batch = db.batch()
        batch.setData(messageData, forDocument: groupRef(groupId).collection("messages").document())
        batch.updateData([
            "lastMessageText": preview,
            "lastMessageSenderUid": me,
            "lastMessageAtEpochMillis": now,
            "updatedAtEpochMillis": now,
            "readAt.\(me)": now,
        ], forDocument: groupRef(groupId))
        try await batch.commit()
    }

    private func participant(_ uid: String) async throws -> ChatParticipant {
        let snapshot = try await db.collection("users").document(uid).getDocument()
        guard let data = snapshot.data() else { throw ChatGroupError.profileMissing }
        return ChatParticipant(uid: uid, username: data.string("username"), avatarUrl: data.str("avatarUrl"), isVerified: data.bool("isVerified"))
    }
}
