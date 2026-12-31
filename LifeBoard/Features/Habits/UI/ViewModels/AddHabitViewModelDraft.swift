import Foundation

extension AddHabitViewModel {
    /// The new habit in the shape the editor form edits, so a new and a saved
    /// habit share one form.
    var draft: HabitEditorDraft {
        get {
            var draft = HabitEditorDraft()
            draft.title = habitName
            draft.notes = habitNotes
            draft.kind = selectedKind
            draft.trackingMode = selectedTrackingMode
            draft.cadence = selectedCadence
            draft.targetConfig = targetConfig
            draft.lifeAreaID = selectedLifeAreaID
            draft.projectID = selectedProjectID
            draft.reminderWindowStart = reminderWindowStart
            draft.reminderWindowEnd = reminderWindowEnd
            draft.iconSearchQuery = iconSearchQuery
            draft.selectedIconSymbolName = selectedIconSymbolName
            draft.colorHex = selectedColorHex
            draft.daysOff = daysOff
            return draft
        }
        set {
            // Each of these is published: only what changed is written.
            let old = draft
            if newValue.title != old.title { habitName = newValue.title }
            if newValue.notes != old.notes { habitNotes = newValue.notes }
            if newValue.kind != old.kind { selectedKind = newValue.kind }
            if newValue.trackingMode != old.trackingMode { selectedTrackingMode = newValue.trackingMode }
            if newValue.cadence != old.cadence { selectedCadence = newValue.cadence }
            if newValue.targetConfig != old.targetConfig { targetConfig = newValue.targetConfig }
            if newValue.lifeAreaID != old.lifeAreaID { selectedLifeAreaID = newValue.lifeAreaID }
            if newValue.projectID != old.projectID { selectedProjectID = newValue.projectID }
            if newValue.reminderWindowStart != old.reminderWindowStart { reminderWindowStart = newValue.reminderWindowStart }
            if newValue.reminderWindowEnd != old.reminderWindowEnd { reminderWindowEnd = newValue.reminderWindowEnd }
            if newValue.iconSearchQuery != old.iconSearchQuery { iconSearchQuery = newValue.iconSearchQuery }
            if newValue.selectedIconSymbolName != old.selectedIconSymbolName {
                selectedIconSymbolName = newValue.selectedIconSymbolName
            }
            if newValue.colorHex != old.colorHex { selectedColorHex = newValue.colorHex }
            if newValue.daysOff != old.daysOff { daysOff = newValue.daysOff }
        }
    }
}
