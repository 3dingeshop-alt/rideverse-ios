import Foundation

/// Used only for new candidates. Existing page order stays stable during playback.
enum FeedDiversity {
    static func order<T>(_ candidates:[T],author:(T)->String,score:(T)->Double,discovery:(T)->Bool)->[T] {
        var remaining=candidates;var output:[T]=[]
        while !remaining.isEmpty {
            let recent=Set(output.suffix(3).map(author))
            var indices=remaining.indices.filter {!recent.contains(author(remaining[$0]))}
            if indices.isEmpty{indices=Array(remaining.indices)}
            if output.count % 5 == 4 {let fresh=indices.filter{discovery(remaining[$0])};if !fresh.isEmpty{indices=fresh}}
            let best=indices.dropFirst().reduce(indices[0]){score(remaining[$1])>score(remaining[$0]) ? $1:$0}
            output.append(remaining.remove(at:best))
        }
        return output
    }
}
