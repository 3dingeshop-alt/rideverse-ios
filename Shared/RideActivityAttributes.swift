import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct RideActivityAttributes:ActivityAttributes {
    struct ContentState:Codable,Hashable {
        var speed:String
        var status:String
    }
    var startedAt:Date
}
