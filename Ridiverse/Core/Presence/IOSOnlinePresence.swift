import Foundation
import FirebaseAuth
import FirebaseDatabase
import UIKit

/// Foreground presence only. No location, heartbeat documents or persistent activity history.
@MainActor final class IOSOnlinePresence {
    static let shared = IOSOnlinePresence()
    private var storage: Database?
    private var authListener: AuthStateDidChangeListenerHandle?
    private var profileUID: String?
    private var foreground = UIApplication.shared.applicationState == .active
    private var observers: [NSObjectProtocol] = []
    private var session = OnlineSessionState()
    private var connectionHandle: DatabaseHandle?
    private var connectionReference: DatabaseReference?
    private var leaseReference: DatabaseReference?
    private var leaseHandle: DatabaseHandle?

    var database: Database {
        if let storage { return storage }
        let value = Database.database(url: OnlinePresenceConfiguration.databaseURL)
        // Disk persistence remains disabled, so an old online lease cannot survive a restart.
        storage = value
        return value
    }

    private init() {
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.foreground = true; self?.reconcile() }
        })
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.foreground = false; self?.reconcile() }
            })
        }
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in self?.reconcile() }
        }
    }

    func updateProfile(uid: String?) {
        profileUID = uid
        reconcile()
    }

    func stopForSignOut() async {
        profileUID = nil
        reconcile()
    }

    private func reconcile() {
        let user = Auth.auth().currentUser
        let desired = user.flatMap { user in
            user.isEmailVerified && foreground && profileUID == user.uid ? user.uid : nil
        }
        guard session.select(desired) else { return }
        stopTransport()
        guard let desired else { return }
        let epoch = session.session
        let reference = database.reference(withPath: ".info/connected")
        connectionReference = reference
        connectionHandle = reference.observe(.value, with: { [weak self] snapshot in
            let online = snapshot.value as? Bool == true
            Task { @MainActor in
                guard let self, self.session.session == epoch, self.session.uid == desired else { return }
                if !online {
                    _ = self.session.connectionChanged(false)
                    self.clearLeaseListener()
                    // Cancel queued online writes, retaining already-registered server cleanup.
                    self.database.purgeOutstandingWrites()
                    return
                }
                guard let lease = self.session.connectionChanged(true) else { return }
                self.publish(lease)
            }
        })
        database.goOnline()
    }

    private func publish(_ lease: OnlineSessionState.Lease) {
        let reference = database.reference(withPath: "onlineConnections").child(lease.uid).child("ios").childByAutoId()
        leaseReference = reference
        // Arm cleanup on the server BEFORE publishing the connection.
        reference.onDisconnectRemoveValue { [weak self] error, _ in
            Task { @MainActor in
                guard let self, error == nil, self.session.accepts(lease),
                      Auth.auth().currentUser?.uid == lease.uid else { return }
                // A small self-listener keeps the connection alive without heartbeat writes.
                self.leaseHandle = reference.observe(.value) { _ in }
                reference.setValue(true)
            }
        }
    }

    private func clearLeaseListener() {
        if let leaseReference, let leaseHandle { leaseReference.removeObserver(withHandle: leaseHandle) }
        leaseReference = nil
        leaseHandle = nil
    }

    private func stopTransport() {
        if let connectionReference, let connectionHandle { connectionReference.removeObserver(withHandle: connectionHandle) }
        connectionHandle = nil
        connectionReference = nil
        clearLeaseListener()
        storage?.purgeOutstandingWrites()
        storage?.goOffline()
    }
}
