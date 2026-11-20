import FirebaseAuth
import FirebaseFirestore

/// One server-owned signal document while visible. Cached signals never start an alarm.
@MainActor final class SafetyInbox {
    static let shared=SafetyInbox()
    private var listener:ListenerRegistration?
    private var listeningUid:String?
    private var accountUid:String?
    func start(uid:String){
        guard listeningUid != uid else{return}
        if let previous=accountUid,previous != uid{CountdownAudio.shared.stopAll();ReceivedSafetyRouter.shared.incidentId=nil}
        accountUid=uid
        stop();listeningUid=uid
        listener=Firestore.firestore().document("users/\(uid)/privateSignals/safety").addSnapshotListener{snapshot,error in
            guard error == nil,let snapshot,!snapshot.metadata.isFromCache else{return}
            let rows=snapshot.data()?["alarms"] as? [[String:Any]] ?? []
            Task { @MainActor in
                guard Auth.auth().currentUser?.uid==uid else{return}
                for row in rows {
                    guard let id=row["id"] as? String else{continue}
                    if row["status"] as? String == "STOPPED" {ReceivedSafetyRouter.shared.stop(id)}
                    else if let until=row["alarmUntil"] as? NSNumber {ReceivedSafetyRouter.shared.ring(id,until:until.doubleValue)}
                }
            }
        }
    }
    func stop(){listener?.remove();listener=nil;listeningUid=nil}
}
