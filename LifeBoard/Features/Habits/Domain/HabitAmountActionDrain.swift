import Foundation
import LifeBoardContracts

/// Applies waiting habit widget taps, oldest first, each to the day it was
/// tapped and each at most once.
@MainActor
final class HabitAmountActionDrain {
    enum Outcome { case applied, impossible, retryLater }
    typealias Apply = @MainActor (HabitAmountActionCommand) async -> Outcome

    private static let appliedKey = "lifeboard.widget.habitAmount.appliedCommandIDs"
    private static let rememberedCount = 200

    private let read: () -> [HabitAmountActionCommand]
    private let remove: (Set<UUID>) -> Void
    private let defaults: UserDefaults
    private let apply: Apply
    private var isRunning = false

    init(
        read: @escaping () -> [HabitAmountActionCommand],
        remove: @escaping (Set<UUID>) -> Void,
        defaults: UserDefaults = .standard,
        apply: @escaping Apply
    ) {
        self.read = read
        self.remove = remove
        self.defaults = defaults
        self.apply = apply
    }

    /// - Returns: how many taps changed a habit.
    @discardableResult
    func run() async -> Int {
        guard isRunning == false else { return 0 }
        isRunning = true
        defer { isRunning = false }
        var appliedCount = 0
        var attempted: Set<UUID> = []
        // Read again each time: a tap can arrive while an earlier one saves.
        while let command = read().first(where: { attempted.contains($0.commandID) == false }) {
            attempted.insert(command.commandID)
            var applied = defaults.stringArray(forKey: Self.appliedKey) ?? []
            if command.isExpired == false, applied.contains(command.commandID.uuidString) == false {
                switch await apply(command) {
                case .applied:
                    appliedCount += 1
                    applied.append(command.commandID.uuidString)
                    defaults.set(Array(applied.suffix(Self.rememberedCount)), forKey: Self.appliedKey)
                case .impossible:
                    break
                case .retryLater:
                    continue
                }
            }
            remove([command.commandID])
        }
        return appliedCount
    }
}
