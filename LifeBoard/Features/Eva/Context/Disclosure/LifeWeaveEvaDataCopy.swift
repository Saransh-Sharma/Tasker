import Foundation

extension LifeWeaveCopy {
    /// Onboarding's "How Eva uses your data", read from the consent list.
    enum EvaData {
        static let title = String(localized: "How Eva uses your data")
        static let manage = String(localized: "Change this anytime in Settings › Eva.")

        static var bullets: [String] {
            [
                String(localized: "Eva stays off until you turn it on."),
                String(localized: "Requests pass through LifeBoard to OpenAI.")
            ]
                + EvaDisclosure.alwaysIncluded.map(\.title)
                + EvaDisclosure.choices.map { String(localized: "\($0.title) · your choice") }
        }
    }
}
