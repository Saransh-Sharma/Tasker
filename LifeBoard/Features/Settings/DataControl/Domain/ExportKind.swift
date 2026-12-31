import Foundation

/// One list inside an export file: a stored record type and the name it has in
/// the file.
struct ExportSection: Sendable, Equatable {
    let name: String
    let entityName: String
    /// Attributes that are copies or bytes written elsewhere in the archive.
    var leavesOut: Set<String> = []
    /// Only records whose `source` starts with one of these.
    var sourcePrefixes: [String] = []
    /// Only the tasks inside project templates. The tasks list never holds them.
    var isTemplateTasks = false
}

/// One file in "Export everything".
///
/// `ExportArchiveTests` holds this list to the data model: a new record type
/// must be put in a kind here or named in `leftOut`, with the reason.
enum ExportKind: String, CaseIterable, Identifiable, Sendable {
    case tasks, projects, areas, habits, routines, goals, trackers
    case water, mood, sleep, fasting, medication, nutrition, weight
    case journal, notes, lifeMoments, weeklyReviews, dayCloses, focusSessions
    case settings

    var id: String { rawValue }

    var fileName: String {
        switch self {
        case .lifeMoments: "life-moments.json"
        case .weeklyReviews: "weekly-reviews.json"
        case .dayCloses: "day-closes.json"
        case .focusSessions: "focus-sessions.json"
        default: "\(rawValue).json"
        }
    }

    /// The first list is the kind itself; its length is the kind's count.
    var sections: [ExportSection] {
        switch self {
        case .tasks:
            [
                .init(name: "tasks", entityName: "TaskDefinition"),
                .init(name: "dependencies", entityName: "TaskDependency"),
                .init(name: "tags", entityName: "Tag"),
                .init(name: "tagLinks", entityName: "TaskTagLink"),
                .init(name: "reminders", entityName: "Reminder"),
                .init(name: "reminderTimes", entityName: "ReminderTrigger"),
                .init(name: "timeBlocks", entityName: "InternalTimeBlock")
            ]
        case .projects:
            [
                .init(name: "projects", entityName: "Project"),
                .init(name: "templateTasks", entityName: "TaskDefinition", isTemplateTasks: true),
                .init(name: "sections", entityName: "ProjectSection"),
                .init(name: "milestones", entityName: "ProjectMilestone")
            ]
        case .areas:
            [.init(name: "areas", entityName: "LifeArea")]
        case .habits:
            [
                .init(name: "habits", entityName: "HabitDefinition"),
                .init(name: "logs", entityName: "Occurrence"),
                .init(name: "logAnswers", entityName: "OccurrenceResolution"),
                .init(name: "schedules", entityName: "ScheduleTemplate"),
                .init(name: "scheduleRules", entityName: "ScheduleRule"),
                .init(name: "scheduleExceptions", entityName: "ScheduleException"),
                .init(name: "groups", entityName: "HabitGroup"),
                .init(name: "daysOff", entityName: "HabitResiliencePolicy")
            ]
        case .routines:
            [
                .init(name: "routines", entityName: "RoutineDefinition"),
                .init(name: "steps", entityName: "RoutineStep"),
                .init(name: "schedules", entityName: "RoutineSchedule"),
                .init(name: "runs", entityName: "RoutineRun"),
                .init(name: "stepAnswers", entityName: "RoutineStepEvent")
            ]
        case .goals:
            [
                .init(name: "goals", entityName: "GoalDefinition"),
                .init(name: "statusChanges", entityName: "GoalStatusEvent"),
                .init(name: "links", entityName: "GoalLink")
            ]
        case .trackers:
            // The names Track's own export uses.
            [
                .init(name: "definitions", entityName: "TrackerDefinition"),
                .init(name: "entries", entityName: "TrackerEntry")
            ]
        case .water:
            [
                .init(name: "logs", entityName: "HydrationLog"),
                .init(name: "targets", entityName: "HydrationTarget")
            ]
        case .mood:
            [.init(name: "checkIns", entityName: "MoodEnergyCheckIn")]
        case .sleep:
            [
                .init(name: "notes", entityName: "SleepNote"),
                .init(name: "nights", entityName: "SleepContextRecord")
            ]
        case .fasting:
            [
                .init(name: "fasts", entityName: "FastingSession"),
                .init(name: "templates", entityName: "FastingTemplate")
            ]
        case .medication:
            [
                .init(name: "medications", entityName: "MedicationDefinition"),
                .init(name: "schedules", entityName: "MedicationSchedule"),
                .init(name: "events", entityName: "MedicationEvent")
            ]
        case .nutrition:
            [
                .init(name: "logs", entityName: "NutritionLogEntry"),
                .init(name: "foods", entityName: "FoodItem"),
                .init(name: "goals", entityName: "NutritionGoal"),
                .init(name: "recipes", entityName: "Recipe"),
                .init(name: "recipeIngredients", entityName: "RecipeIngredient"),
                .init(name: "mealTemplates", entityName: "MealTemplate"),
                .init(name: "groceryLists", entityName: "GroceryList"),
                .init(name: "servings", entityName: "ServingMemory"),
                .init(name: "preferences", entityName: "NutritionPreference")
            ]
        case .weight:
            [
                .init(name: "measurements", entityName: "BodyMetricSample"),
                .init(name: "workouts", entityName: "WorkoutRecord"),
                .init(name: "movement", entityName: "MovementContextRecord")
            ]
        case .journal:
            [
                .init(name: "days", entityName: "JournalDay"),
                .init(name: "entries", entityName: "JournalBlock"),
                .init(name: "media", entityName: "JournalMediaAttachment", leavesOut: ["payloadData"])
            ]
        case .notes:
            [
                .init(name: "notes", entityName: "KnowledgeNote"),
                .init(name: "blocks", entityName: "KnowledgeBlock"),
                .init(name: "spaces", entityName: "KnowledgeSpace"),
                .init(name: "folders", entityName: "KnowledgeFolder"),
                .init(name: "tags", entityName: "KnowledgeTag"),
                .init(name: "tagLinks", entityName: "KnowledgeNoteTagLink"),
                .init(name: "links", entityName: "KnowledgeLink"),
                .init(name: "collections", entityName: "KnowledgeSmartCollection"),
                .init(name: "attachments", entityName: "KnowledgeAttachment", leavesOut: ["payloadData", "thumbnailData"])
            ]
        case .lifeMoments:
            [.init(name: "moments", entityName: "LifeMoment")]
        case .weeklyReviews:
            [
                .init(name: "reviews", entityName: "WeeklyReview"),
                .init(name: "plans", entityName: "WeeklyPlan"),
                .init(name: "outcomes", entityName: "WeeklyOutcome"),
                .init(name: "reflections", entityName: "ReflectionNote")
            ]
        case .dayCloses:
            [.init(
                name: "days", entityName: "PlanningMutationReceipt", leavesOut: ["undoData"],
                sourcePrefixes: [DayLoopLedger.closePrefix, DayLoopLedger.openPrefix]
            )]
        case .focusSessions:
            [.init(name: "sessions", entityName: "FocusSession", leavesOut: ["appliedCommandIDsData"])]
        case .settings:
            []
        }
    }

    /// What sync keeps to remember a deletion.
    private enum DeletionMark { static let entityName = "Tombstone" }

    /// Record types no file holds: copies the app rebuilds, its own
    /// housekeeping, and what README.txt names as not included.
    static let leftOut: Set<String> = [
        // Not included, and README.txt says so.
        "GamificationProfile", "XPEvent", "AchievementUnlock", "DailyXPAggregate",
        "AssistantActionRun", "KnowledgeNoteSecurePayload", "KnowledgeSecureAttachmentPayload",
        "JournalDraft", "KnowledgeNoteDraft", "KnowledgeNoteRevision",
        // Home layout and working hours the app sets up again.
        "DashboardLayout", "DashboardWidgetPlacement", "WorkingHoursProfile", "StarterPackInstallation",
        // Links to other apps and to Apple Health.
        "ExternalContainerMap", "ExternalItemMap", "HealthSyncAnchor", "HealthSyncCorrespondence",
        "HealthSyncOperation", "HealthSyncVersion", "HealthSyncPreference", "HealthAggregateCache",
        "HealthMigrationCheckpoint",
        // Rebuilt or temporary.
        "JournalDerivedIndex", "KnowledgeAttachmentJob", "KnowledgeGraphPosition", "WatchImportReceipt",
        "DerivedBlobStore", "FoodSearchIndexEntry", "FoodLookupCache", "ReminderDelivery", DeletionMark.entityName,
        "RoutineLinkedMutationReceipt", "FrictionFinding"
    ]
}

/// What the person chose on the export sheet.
struct ExportOptions: Sendable, Equatable {
    /// True only while the journal is unlocked.
    var includesJournal: Bool
    var includesSensitiveNames = false
    var redactsJournal = false
}

/// The finished archive. `ExportArchiver.discard(_:)` removes it.
struct ExportArchive: Identifiable, Sendable, Equatable {
    let id: UUID
    let url: URL
    let counts: [ExportKind: Int]

    var leftOutJournal: Bool { counts[.journal] == nil }
}
