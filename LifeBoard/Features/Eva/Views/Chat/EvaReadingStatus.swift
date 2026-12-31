import Foundation

/// How many tasks are in the context a turn was given.
enum EvaReadingStatus {
    static func taskCount(inContextPayload payload: String) -> Int? {
        guard let start = payload.firstIndex(of: "{"),
              let end = payload.lastIndex(of: "}"),
              start < end,
              let object = try? JSONSerialization.jsonObject(with: Data(payload[start...end].utf8)),
              let context = object as? [String: Any] else { return nil }
        let ids = ["today", "overdue", "upcoming"].flatMap { slice -> [String] in
            let tasks = (context[slice] as? [String: Any])?["tasks"] as? [[String: Any]]
            return (tasks ?? []).compactMap { $0["id"] as? String }
        }
        return ids.isEmpty ? nil : Set(ids).count
    }
}
