import Foundation

@main struct OnlinePresenceChecks {
    static func main() {
        var state = OnlineSessionState()
        precondition(!state.select(nil))
        precondition(state.select("one"))
        let first = state.connectionChanged(true)!
        precondition(state.accepts(first))
        precondition(state.connectionChanged(true) == nil)
        _ = state.connectionChanged(false)
        precondition(!state.accepts(first))
        let resumed = state.connectionChanged(true)!
        precondition(state.accepts(resumed) && !state.accepts(first))
        precondition(!state.select("one"))
        precondition(state.accepts(resumed))
        precondition(state.select(nil))
        precondition(!state.accepts(resumed))
        precondition(state.connectionChanged(true) == nil)
        precondition(state.select("two"))
        let second = state.connectionChanged(true)!
        precondition(second.uid == "two" && state.accepts(second) && !state.accepts(first))
        print("Passed online presence session, reconnect, duplicate and logout checks")
    }
}
