import LifeBoardTokens
import LifeBoardUI
import SwiftUI

extension EnvironmentValues {
    /// Opt in only for section titles printed directly on the landscape.
    @Entry var sectionTitlesOnScenery = false
}

/// A title, an optional count, and at most one trailing action.
///
/// `DESIGN.md` asks for one type size and one spacing across the product, and
/// says a section header that has been individually restyled is a defect. Before
/// this existed there were roughly thirty ad-hoc `Text(…).font(…)` pairs, using
/// four different vocabularies, with the trailing action sometimes a `Button`,
/// sometimes a tappable `Text`, and sometimes below the title.
///
/// The count is deliberately a separate parameter rather than something the
/// caller interpolates into the title: it renders as quiet metadata beside the
/// title rather than competing with it, and it stays out of the accessibility
/// label's leading position, where it would be read before the thing it counts.
public struct SectionHeader<Trailing: View>: View {
    private let title: String
    private let symbol: String?
    private let count: Int?
    private let trailing: Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.sectionTitlesOnScenery) private var onScenery
    @Environment(\.sceneryIsUnderPaper) private var isUnderPaper
    @Environment(\.lifeBoardAtmosphereSnapshot) private var sky

    public init(
        _ title: String,
        symbol: String? = nil,
        count: Int? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.symbol = symbol
        self.count = count
        self.trailing = trailing()
    }

    public var body: some View {
        let exposed = onScenery && !isUnderPaper
        let inverse = exposed && AtmosphereDescriptor.usesInverseHeaderInk(for: sky.phase)
        let ink = Color(inverse ? SemanticColorTokens.foundationOnScenicDark : SemanticColorTokens.inkPrimary)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))

        layout {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let symbol {
                    Image(systemName: symbol)
                        .lifeboardFont(.support)
                        .foregroundStyle(exposed ? ink : Color.lifeboard(.textSecondary))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .lifeboardFont(.sectionTitle)
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let count {
                    Text(count.formatted())
                        .lifeboardFont(.meta)
                        .monospacedDigit()
                        .foregroundStyle(exposed ? ink : Color.lifeboard(.textTertiary))
                }
            }
            .background { if exposed { ScenicReadingLight(inverse: inverse) } }
            if dynamicTypeSize.isAccessibilitySize == false {
                Spacer(minLength: 8)
            }

            if Trailing.self == EmptyView.self {
                trailing
            } else {
                // The trailing action is usually a short text button ("See all",
                // "Edit") whose drawn glyphs are ~20pt tall. The component owns
                // the 44pt target so no call site can ship a small one.
                trailing
                    .minimumHitTarget()
                    .tint(ink)
                    .background { if exposed { ScenicReadingLight(inverse: inverse) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(.isHeader)
    }
}

public extension SectionHeader where Trailing == EmptyView {
    init(_ title: String, symbol: String? = nil, count: Int? = nil) {
        self.init(title, symbol: symbol, count: count) { EmptyView() }
    }
}
