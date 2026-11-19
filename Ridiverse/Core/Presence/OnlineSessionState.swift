import Foundation

/// Callback generations prevent an old connection from publishing after logout or backgrounding.
struct OnlineSessionState {
    struct Lease: Equatable {
        let uid: String
        let session: Int
        let connection: Int
    }
    private(set) var uid: String?
    private(set) var session = 0
    private(set) var connection = 0
    private(set) var connected = false

    mutating func select(_ next: String?) -> Bool {
        guard next != uid else { return false }
        uid = next
        session += 1
        connection += 1
        connected = false
        return true
    }
    mutating func connectionChanged(_ online: Bool) -> Lease? {
        guard let uid, connected != online else { return nil }
        connected = online
        connection += 1
        return online ? Lease(uid: uid, session: session, connection: connection) : nil
    }
    func accepts(_ lease: Lease) -> Bool {
        connected && uid == lease.uid && session == lease.session && connection == lease.connection
    }
}
