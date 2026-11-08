import Foundation

@main struct RideRecognitionChecks {
    struct Event {
        let time: Double
        let order: Int
        let fields: [String: Any]
    }
    static func main() throws {
        let path = CommandLine.arguments.dropFirst().first ?? "Tests/RideDetectionScenarios.json"
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [[String: Any]]
        for item in cases {
            let name = item["name"] as! String
            var detector = RideRecognition()
            let raw = item["events"] as! [[String: Any]]
            var events: [Event] = []
            for (index, fields) in raw.enumerated() {
                let count = fields["repeat"] as? Int ?? 1
                for n in 0..<count {
                    events.append(Event(time: (fields["at"] as! Double) + Double(n) * (fields["step"] as? Double ?? 0), order: index * 100_000 + n, fields: fields))
                }
            }
            events.sort { $0.time == $1.time ? $0.order < $1.order : $0.time < $1.time }
            for event in events {
                let values = event.fields
                switch values["kind"] as! String {
                case "motion": detector.motion(at: event.time, g: values["g"] as! Double, ux: values["ux"] as? Double ?? .nan, uy: values["uy"] as? Double ?? .nan, uz: values["uz"] as? Double ?? .nan)
                case "fix": _ = detector.fix(at: event.time, speed: values["speed"] as? Double ?? .nan, accuracy: values["accuracy"] as? Double ?? 5, learnedAverage: 6)
                case "check":
                    let actual = detector.possibleFall(at: event.time)
                    guard actual == values["expected"] as! Bool else { throw NSError(domain: "RideRecognitionChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name) at \(event.time): unexpected fall result \(actual)"]) }
                default: fatalError("Unknown sensor test event")
                }
            }
            print("PASS: \(name)")
        }
        print("Passed \(cases.count) shared sensor scenarios.")
    }
}
