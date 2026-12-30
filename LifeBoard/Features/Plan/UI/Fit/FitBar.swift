import SwiftUI

/// How far over today is, as words and as a bar against the line where the
/// working day ends. The scale never changes, so the line stands still and the
/// bar comes back to it.
struct FitBar: View {
    let fit: SlippingDay.Measure
    /// The work the screen opened with.
    let openingWork: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(FitCopy.headline(fit))
                .lifeboardFont(.headline)
                .monospacedDigit()
                .foregroundStyle(Color.lifeboard(.textPrimary))
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .fixedSize(horizontal: false, vertical: true)
            if fit.hasWorkingHours { bar }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeBoardMotion(.localState, value: fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(FitCopy.spokenHeadline(fit))
        .accessibilityAddTraits([.isHeader, .updatesFrequently])
        .accessibilityIdentifier("plan.fit.remainder")
    }

    private var bar: some View {
        GeometryReader { proxy in
            let scale = max(openingWork, fit.work, fit.timeLeft, 1)
            let unit = proxy.size.width / CGFloat(scale)
            let line = unit * CGFloat(fit.timeLeft)
            let within = unit * CGFloat(min(fit.work, fit.timeLeft))
            let over = unit * CGFloat(fit.over)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.lifeboard(.surfaceSecondary))
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.lifeboard(fit.fits ? .statusSuccess : .accentPrimary))
                        .frame(width: within)
                    Rectangle()
                        .fill(Color.lifeboard(.statusWarning))
                        .frame(width: fit.over >= 60 ? over : 0)
                }
                .clipShape(Capsule())
                Rectangle()
                    .fill(Color.lifeboard(.textPrimary))
                    .frame(width: 2)
                    .offset(x: min(max(0, line - 1), max(0, proxy.size.width - 2)))
            }
        }
        .frame(height: 12)
    }
}
