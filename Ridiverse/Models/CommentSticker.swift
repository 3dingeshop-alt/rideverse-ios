import Foundation

struct CommentSticker: Identifiable {
    let id: String
    let title: String
    var plus = false
    var command: String { "rv-sticker:\(id)" }
    static func fromId(_ id: String?) -> CommentSticker? {
        guard let id else { return nil }
        if let legacy = all.first(where: { $0.id == id }) { return legacy }
        guard id.range(of: "^(giphy_[A-Za-z0-9]{1,80}|own_[A-Za-z0-9_-]{1,128}_[a-f0-9]{32})$", options: .regularExpression) != nil else { return nil }
        return .init(id: id, title: "Sticker")
    }
    static func fromCommand(_ text: String) -> CommentSticker? {
        text.hasPrefix("rv-sticker:") ? fromId(String(text.dropFirst(11))) : nil
    }
    static let all: [CommentSticker] = [
        .init(id: "ride-on", title: "RIDE ON"), .init(id: "nice-ride", title: "NICE RIDE"), .init(id: "stay-safe", title: "STAY SAFE"),
        .init(id: "crew", title: "RIDE CREW", plus: true), .init(id: "boost", title: "FULL ENERGY", plus: true), .init(id: "respect", title: "RESPECT", plus: true)
    ]
}
