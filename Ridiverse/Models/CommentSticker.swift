import Foundation

struct CommentSticker: Identifiable {
    let id: String
    let title: String
    var plus = false
    var command: String { "rv-sticker:\(id)" }
    static let all: [CommentSticker] = [
        .init(id: "ride-on", title: "RIDE ON"), .init(id: "nice-ride", title: "NICE RIDE"), .init(id: "stay-safe", title: "STAY SAFE"),
        .init(id: "crew", title: "RIDE CREW", plus: true), .init(id: "boost", title: "FULL ENERGY", plus: true), .init(id: "respect", title: "RESPECT", plus: true)
    ]
}
