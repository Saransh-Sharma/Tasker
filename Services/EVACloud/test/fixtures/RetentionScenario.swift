import Foundation

/// Synthetic data only. Compile alongside the actual client reducer. The JSON
/// output is consumed in memory, never written to a fixture or sent anywhere.
@main
struct RetentionScenario {
    static func main() throws {
        let start = Date(timeIntervalSince1970: 1_798_804_800) // 2027-01-01 12:00 UTC
        let zone = TimeZone(secondsFromGMT: 0)!
        var rows = [RetentionMilestones.Milestone]()
        var retries = [RetentionMilestones.Milestone]()
        for index in 0..<10 {
            var state = RetentionMilestones(start: start, timeZone: zone, entryBuild: "11",
                                            platform: .iPhone, eligible: true, enabled: true)!
            for (day, count) in [(0, 6), (3, 4), (7, 2)] where index < count {
                let time = start.addingTimeInterval(Double(86_400 * day + 30))
                state.record(at: time)
            }
            rows += state.milestones(at: start.addingTimeInterval(8 * 86_400))
            let data = try JSONEncoder().encode(state)
            let restored = try JSONDecoder().decode(RetentionMilestones.self, from: data)
            retries += restored.milestones(at: start.addingTimeInterval(31 * 86_400))
        }
        FileHandle.standardOutput.write(try JSONEncoder().encode([rows, retries]))
    }
}
