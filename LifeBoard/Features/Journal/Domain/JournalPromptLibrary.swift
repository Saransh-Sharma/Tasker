import Foundation

/// A small library of prompts by intent, reusing the persisted `promptID` on
/// text blocks. Each can be answered with one real thing. Set and prompt ids are
/// stored with entries, so they stay as they shipped whatever the words say.
struct JournalPromptSet: Identifiable, Equatable {
    let id: String
    let title: String
    let systemImage: String
    let prompts: [JournalPrompt]
}

enum JournalPromptLibrary {
    static let sets: [JournalPromptSet] = [
        JournalPromptSet(id: "morning", title: String(localized: "Morning"), systemImage: "sunrise", prompts: [
            JournalPrompt(id: "morning.one", title: String(localized: "What has to happen today?"), supportiveCopy: String(localized: "One, not the list.")),
        ]),
        JournalPromptSet(id: "gratitude", title: String(localized: "Good parts"), systemImage: "sun.max", prompts: [
            // copy:allow(length) approved prompt: the whole question
            JournalPrompt(id: "gratitude.small", title: String(localized: "Best ten minutes of the day?"), supportiveCopy: String(localized: "Big or small.")),
            JournalPrompt(id: "gratitude.person", title: String(localized: "Who did you talk to?"), supportiveCopy: String(localized: "A name is enough.")),
        ]),
        JournalPromptSet(id: "weekly", title: String(localized: "Time"), systemImage: "clock", prompts: [
            // copy:allow(length) approved prompt: the whole question
            JournalPrompt(id: "weekly.friction", title: String(localized: "What took longer than it should have?"), supportiveCopy: String(localized: "One thing.")),
        ]),
        JournalPromptSet(id: "reframe", title: String(localized: "Loose ends"), systemImage: "tray", prompts: [
            JournalPrompt(id: "reframe.thought", title: String(localized: "What did you put off?"), supportiveCopy: String(localized: "It can wait.")),
        ]),
        JournalPromptSet(id: "evening", title: String(localized: "Evening"), systemImage: "moon.stars", prompts: [
            // copy:allow(length) approved prompt: the whole question
            JournalPrompt(id: "evening.kept", title: String(localized: "What do you want to remember about today?"), supportiveCopy: String(localized: "What stood out.")),
            JournalPrompt(id: "evening.tomorrow", title: String(localized: "What’s one thing for tomorrow?"), supportiveCopy: String(localized: "A sentence, not a plan.")),
        ]),
    ]

    static var all: [JournalPrompt] { sets.flatMap(\.prompts) }

    static func prompt(id: String) -> JournalPrompt? {
        all.first { $0.id == id }
    }
}
