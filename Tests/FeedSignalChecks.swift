import Foundation

@main struct Checks {
    static func main() {
        func check(_ dwell: TimeInterval, _ duration: Int, _ category: Double, _ author: Double) {
            precondition(FeedSignals.watch(dwell: dwell, durationSeconds: duration) == InterestDelta(category: category, author: author), "\(dwell)/\(duration)")
        }
        // Gleiche Fälle wie Android `FeedRankingTest`.
        check(30, 15, 5, 7)
        check(15, 15, 3, 5)
        check(9, 15, 1, 2)
        check(3, 30, 0, 0)
        check(1, 15, -2, -3)
        check(1.5, 1, 3, 5)
        check(9, 0, 2, 3)
        check(3600, 15, 3, 5)
        print("Feed signal checks passed")
    }
}
