import SwiftUI

/// Which tools "+" shows, and in what order.
enum ComposerToolOrder {
    static let primary = ["task", "journal", "habit", "timeBlock", "scan"]
    static let more = "more"

    /// The primary tools, then More. More gives way to the rest once tapped,
    /// and is absent when there is nothing behind it.
    static func visible(_ available: [String], showsAll: Bool) -> [String] {
        let first = primary.filter(available.contains)
        let rest = available.filter { primary.contains($0) == false }
        guard rest.isEmpty == false else { return first }
        return first + (showsAll ? rest : [more])
    }
}

/// The "+" tools, wrapping so none is cut off at the edge.
struct ComposerToolTray<Chip: View>: View {
    let toolIDs: [String]
    let reduceMotion: Bool
    @ViewBuilder let chip: (String) -> Chip
    @State private var showsAll = false

    var body: some View {
        OptionFlow(spacing: 8) {
            ForEach(Array(ComposerToolOrder.visible(toolIDs, showsAll: showsAll).enumerated()), id: \.element) { index, id in
                Group {
                    if id == ComposerToolOrder.more {
                        Button {
                            Haptic.pick.play()
                            showsAll = true
                        } label: {
                            ComposerToolLabel(title: String(localized: "More"), systemImage: "ellipsis")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("More tools")
                        .accessibilityIdentifier("lifeThread.composer.tool.more")
                    } else {
                        chip(id)
                    }
                }
                .modifier(ComposerToolStagger(index: index, reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
    }
}

struct ComposerToolLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Color(SemanticColorTokens.foundationSurfaceSolid), in: Capsule())
            .overlay { Capsule().stroke(Color(SemanticColorTokens.foundationHairline), lineWidth: 1) }
    }
}
