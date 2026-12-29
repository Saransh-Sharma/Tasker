import LifeBoardTokens
import LifeBoardUI
import SwiftUI

/// What Sleep says in one line, on its tile and at the top of its screen.
enum SleepFact {
    /// "7 hr, 10 min · Apple Health", or "7 hr, 10 min" when logged by hand.
    static func text(_ night: SleepNight) -> String {
        let duration = LifeBoardDuration.text(seconds: night.asleep)
        return night.isImported ? String(localized: "\(duration) · Apple Health") : duration
    }
}

/// Last night, or the way to log it. An imported night can be rated.
struct SleepLastNightCard: View {
    let night: SleepNight?
    let addTitle: String
    let onAdd: () -> Void
    let onRate: (SleepNote) -> Void

    @Environment(PresentationPreferences.self) private var preferences
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Last night")
                    .lifeboardFont(.meta)
                    .foregroundStyle(Color(SemanticColorTokens.inkSecondary))
                Text(night.map(SleepFact.text) ?? String(localized: "Not logged"))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("wellness.sleep.lastNight")
            if let night, night.isImported {
                rating(night)
            } else {
                Button(action: onAdd) {
                    Label(addTitle, systemImage: "plus.circle.fill")
                }
                .buttonStyle(.lifeBoardPrimary)
                .accessibilityIdentifier("wellness.hero.action")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .featureHeaderArtwork(.sleep)
        .lifeBoardHeroSurface(palette: DaypartTokens.appearancePalette(
            for: preferences.resolvedDaypart(), colorScheme: colorScheme
        ))
        .accessibilityElement(children: .contain)
        .privacySensitive()
    }

    private func rating(_ night: SleepNight) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How rested?")
                .lifeboardFont(.bodyStrong)
                .foregroundStyle(Color(SemanticColorTokens.inkPrimary))
                .accessibilityAddTraits(.isHeader)
            LevelChips(
                selected: night.rating,
                identifierPrefix: "wellness.sleep.rested",
                spoken: { String(localized: "Rested \($0) of 5") },
                onPick: { level in
                    guard var note = night.ratedNote else { return }
                    // The chosen level again takes the rating off.
                    note.quality = note.quality == level ? nil : level
                    note.updatedAt = Date()
                    onRate(note)
                }
            )
        }
    }
}
