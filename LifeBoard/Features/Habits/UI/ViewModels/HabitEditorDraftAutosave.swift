import Foundation

extension HabitEditorDraft {
    /// How to save what changed since `old`: after a pause while someone is
    /// still typing or turning a dial, at once for a single choice. Nil when
    /// nothing that is stored changed.
    ///
    /// Every stored field is compared in one place. The screen used to watch
    /// them one by one, and the target was not on its list.
    func autosaveDebounce(since old: HabitEditorDraft) -> Bool? {
        let choiceChanged = kind != old.kind
            || trackingMode != old.trackingMode
            || cadence != old.cadence
            || lifeAreaID != old.lifeAreaID
            || projectID != old.projectID
            || reminderWindowStart != old.reminderWindowStart
            || reminderWindowEnd != old.reminderWindowEnd
            || selectedIconSymbolName != old.selectedIconSymbolName
            || colorHex != old.colorHex
        if choiceChanged { return false }
        // The target's own notes are a copy of the habit's, written on save.
        let targetChanged = targetConfig.effectiveTarget != old.targetConfig.effectiveTarget
            || targetConfig.minimumTarget != old.targetConfig.minimumTarget
            || targetConfig.ruleTarget != old.targetConfig.ruleTarget
        return title != old.title || notes != old.notes || targetChanged ? true : nil
    }
}
