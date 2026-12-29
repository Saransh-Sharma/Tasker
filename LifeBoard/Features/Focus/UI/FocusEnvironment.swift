import SwiftUI

extension EnvironmentValues {
    /// Starts focus on a task. Nil where the focus commands are not wired.
    @Entry var focusQuickStart: FocusQuickStart? = nil
    /// What Focus may do to its task. Nil hides the steps and "Mark done".
    @Entry var focusTasks: FocusTaskCapability? = nil
}
