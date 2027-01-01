import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class NutritionTimelineStore {
    private(set) var foods: [FoodItem] = []
    /// The last meal of each recent food, for one-tap "Log again".
    private(set) var recentMeals: [NutritionLogEntry] = []
    private(set) var entries: [NutritionLogEntry] = []
    private(set) var weekEntries: [NutritionLogEntry] = []
    private(set) var goals: [NutritionGoal] = []
    /// The last meal logged, edited or removed, with its Undo.
    let receipts = UndoReceipts()
    private(set) var healthSnapshot: HealthMetricsSnapshot?
    private(set) var healthHistory: [HealthMetric: [HealthAggregateValue]] = [:]
    private(set) var isUpdatingAppleHealth = false
    var errorMessage: String?
    let repository: any NutritionRepository
    let healthMetrics: (any HealthMetricsReading)?
    private let barcodeReviewService: NutritionBarcodeReviewService

    init(
        repository: any NutritionRepository,
        healthMetrics: (any HealthMetricsReading)? = nil
    ) {
        self.repository = repository
        self.healthMetrics = healthMetrics
        barcodeReviewService = NutritionBarcodeReviewService(repository: repository)
    }

    func prepareHealth(now: Date = Date()) async {
        guard let healthMetrics else { return }
        await healthMetrics.requestAutomaticRefresh()
        await loadHealth(now: now)
    }

    func loadHealth(now: Date = Date()) async {
        guard let healthMetrics else { return }
        async let snapshot = healthMetrics.currentSnapshot(now: now)
        async let history = healthMetrics.cachedHistory(
            domain: .nutrition,
            range: .sevenDays,
            now: now
        )
        let values = await (snapshot, history)
        healthSnapshot = values.0
        healthHistory = values.1
    }

    func healthUpdates() async -> AsyncStream<HealthSyncEvent>? {
        await healthMetrics?.updates()
    }

    func applyHealthUpdate(_ event: HealthSyncEvent) async {
        guard event.metrics.contains(where: { $0.domain == .nutrition }) else { return }
        await loadHealth(now: event.completedAt)
        isUpdatingAppleHealth = false
    }

    func load() async {
        do {
            let calendar = Calendar.current
            let todayStart = calendar.startOfDay(for: Date())
            let weekStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
            async let foods = repository.foods(query: "")
            async let entries = repository.logs(from: todayStart, to: nil)
            async let weekEntries = repository.logs(from: weekStart, to: nil)
            async let goals = repository.goals()
            self.foods = try await foods
            self.entries = try await entries
            self.weekEntries = try await weekEntries
            self.goals = try await goals
            // Optional: a failure here only hides the shortcut row.
            recentMeals = ((try? await repository.logs(from: nil, to: nil)) ?? []).lastMealPerFood(limit: 8)
            errorMessage = nil
        } catch { errorMessage = String(localized: "Couldn’t load nutrition") }
    }

    /// Writes the daily target. The entity and repository write already existed;
    /// nothing in the app could reach them.
    func saveGoal(_ macros: NutritionMacros) async {
        do {
            let goal = NutritionGoal(id: goals.first?.id ?? UUID(), targetMacros: macros)
            try await repository.save(goal)
            goals = try await repository.goals()
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "Couldn’t save target")
        }
    }

    func log(
        food: FoodItem,
        serving: FoodServingDefinition,
        quantity: Double,
        slot: NutritionMealSlot,
        provenance: NutritionLogProvenance,
        sourceReference: String?
    ) async {
        do {
            try await repository.save(food)
            try await add(NutritionLogEntry(
                food: food,
                mealSlot: slot,
                quantity: quantity,
                serving: serving,
                provenance: provenance,
                sourceReference: sourceReference
            ))
        } catch { report(String(localized: "Couldn’t save meal.")) }
    }

    /// Validate all servings before committing. A retry reuses each draft ID.
    @discardableResult
    func saveMeal(_ drafts: [NutritionMealDraft]) async -> Bool {
        guard let first = drafts.first else { return false }
        if first.entry != nil { return drafts.count == 1 ? await save(first) : false }
        do {
            let reference = drafts.count > 1 ? "lifeboard.meal.v1/\(first.id.uuidString)" : nil
            let items = try drafts.map { draft -> NutritionMealItem in
                guard draft.entry == nil else { throw NutritionError.invalidFood }
                let meal = try draft.meal(at: first.loggedAt)
                let entry = try NutritionLogEntry(
                    id: draft.id, food: meal.food, mealSlot: first.slot, quantity: draft.quantity,
                    serving: meal.serving, loggedAt: first.loggedAt, provenance: draft.provenance,
                    sourceReference: draft.barcode ?? reference
                )
                return NutritionMealItem(food: meal.food, entry: entry)
            }
            try await repository.saveMeal(items)
            isUpdatingAppleHealth = healthSnapshot?.statuses[.nutrition]?.writeEnabled == true
            await settle()
            let ids = items.map(\.entry.id)
            let title = ids.count == 1
                ? String(localized: "\(items[0].entry.foodNameSnapshot) added to \(first.slot.displayName)")
                : String(localized: "\(ids.count) items added to \(first.slot.displayName)")
            receipts.offer(title) { [self] in
                do { try await repository.deleteLogs(ids: ids) } catch {
                    report(String(localized: "Couldn’t remove meal."))
                    return false
                }
                await load()
                SystemSurfaceRefresher.requestRefreshSoon()
                return true
            }
            return true
        } catch {
            report(String(localized: "Couldn’t save meal."))
            return false
        }
    }

    @discardableResult
    func save(_ draft: NutritionMealDraft) async -> Bool {
        guard let before = draft.entry else { return await saveMeal([draft]) }
        do {
            let edited = try draft.edited()
            try await repository.save(edited)
            await settle()
            receipts.offer(String(localized: "\(edited.foodNameSnapshot) updated")) { [self] in await restore(before) }
            return true
        } catch {
            report(String(localized: "Couldn’t save meal."))
            return false
        }
    }

    /// Logs the same serving again, at once.
    @discardableResult
    func logAgain(_ meal: NutritionLogEntry, now: Date = Date()) async -> Bool {
        do {
            try await add(meal.repeated(at: now))
            return true
        } catch {
            report(String(localized: "Couldn’t save meal."))
            return false
        }
    }

    func delete(_ entry: NutritionLogEntry) async {
        do {
            try await repository.deleteLog(id: entry.id)
            await settle()
            receipts.offer(String(localized: "\(entry.foodNameSnapshot) removed")) { [self] in await restore(entry) }
        } catch { report(String(localized: "Couldn’t remove meal.")) }
    }

    private func add(_ entry: NutritionLogEntry) async throws {
        try await repository.save(entry)
        isUpdatingAppleHealth = healthSnapshot?.statuses[.nutrition]?.writeEnabled == true
        await settle()
        receipts.offer(
            String(localized: "\(entry.foodNameSnapshot) added to \(entry.mealSlot.displayName)")
        ) { [self] in await takeBack(entry) }
    }

    private func settle() async {
        Haptic.commit.play()
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
    }

    /// Puts a removed or edited meal back exactly as it was.
    private func restore(_ entry: NutritionLogEntry) async -> Bool {
        do { try await repository.save(entry) } catch {
            report(String(localized: "Couldn’t restore meal."))
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    private func takeBack(_ entry: NutritionLogEntry) async -> Bool {
        do { try await repository.deleteLog(id: entry.id) } catch {
            report(String(localized: "Couldn’t remove meal."))
            return false
        }
        await load()
        SystemSurfaceRefresher.requestRefreshSoon()
        return true
    }

    private func report(_ message: String) {
        Haptic.fail.play()
        errorMessage = message
    }

    func entries(for slot: NutritionMealSlot) -> [NutritionLogEntry] {
        entries.filter { $0.mealSlot == slot }
    }

    struct DailyEnergy: Identifiable {
        let day: Date
        /// `nil` for a day with nothing logged — never `0`, which would claim
        /// the person ate nothing.
        let calories: Double?
        var id: Date { day }
    }

    /// Per-day energy totals over the trailing week for the report chart.
    var weeklyReport: [DailyEnergy] {
        if summary.source == .appleHealth,
           let values = healthHistory[.dietaryEnergy],
           values.isEmpty == false {
            return values
                .map { DailyEnergy(day: $0.start, calories: $0.value) }
                .sorted { $0.day < $1.day }
        }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        let grouped = Dictionary(grouping: weekEntries) { calendar.startOfDay(for: $0.loggedAt) }
        var report: [DailyEnergy] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: todayStart) else { continue }
            let entries = grouped[day] ?? []
            report.append(DailyEnergy(day: day, calories: NutritionTotal(entries).value(.calories)))
        }
        return report.reversed()
    }

    /// What to open after a scan. A code nobody has saved yet stays on the
    /// draft, so logging the meal by hand teaches the library that code.
    func draft(scanned barcode: String) async -> NutritionMealDraft? {
        guard let review = try? await barcodeReviewService.review(barcode: barcode, scope: .localOnly) else {
            report(String(localized: "Couldn’t read barcode."))
            return nil
        }
        return switch review.kind {
        case .noMatchRemoteDisabled:
            NutritionMealDraft(barcode: review.barcode)
        case .local(let food), .duplicate(let food, _):
            NutritionMealDraft(food: food, barcode: review.barcode, provenance: .barcodeLocal)
        case .remote(let food):
            NutritionMealDraft(food: food, barcode: review.barcode, provenance: .barcodeRemote)
        }
    }

    var total: NutritionTotal { NutritionTotal(entries) }

    var summary: NutritionSummaryProjection {
        HealthFirstNutritionSummaryResolver.resolve(
            health: healthSnapshot,
            local: total,
            localUpdatedAt: entries.map(\.updatedAt).max()
        )
    }
}
