import SwiftUI
import Foundation

struct ProfileBio: View {
    let text: String
    private var linkedText: AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil, url.user == nil,
                  let range = Range(match.range, in: text),
                  let attributedRange = Range(range, in: result) else { continue }
            result[attributedRange].link = url
        }
        return result
    }
    var body: some View {
        Text(linkedText).font(.subheadline).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
    }
}
