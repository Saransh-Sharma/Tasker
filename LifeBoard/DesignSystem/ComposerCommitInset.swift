import SwiftUI

/// Reserves room for the commit bar, and none when there is no bar.
///
/// `EmptyView` has no size of its own, so as an inset it takes all the space it
/// is offered: a whole screen that the form could then scroll into.
struct ComposerCommitInset<Commit: View>: ViewModifier {
    let commit: Commit

    @ViewBuilder
    func body(content: Content) -> some View {
        if Commit.self == EmptyView.self {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) { commit }
        }
    }
}
