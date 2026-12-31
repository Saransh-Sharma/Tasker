import SwiftUI

/// One saved memory: its words, when it was saved, and when it is forgotten.
struct EvaMemoryRow: View {
    let entry: EvaMemoryStatement
    @Binding var text: String
    let onForgetAfter: (EvaMemoryForgetAfter) -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                TextField("Memory", text: $text, axis: .vertical)
                    .font(.lifeboard(.callout))
                    .foregroundStyle(Color.lifeboard(.textPrimary))
                    .lineLimit(2...4)
                    .accessibilityIdentifier("eva.memory.text")
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "minus.circle")
                        .lifeboardFont(.headline)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove memory")
                .accessibilityIdentifier("eva.memory.remove")
            }
            Text(Self.fact(for: entry))
                .font(.lifeboard(.caption2))
                .foregroundStyle(Color.lifeboard(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            forgetAfter
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.lifeboard(.surfaceSecondary))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.lifeboard(.strokeHairline), lineWidth: 1)
        )
    }

    private var forgetAfter: some View {
        LabeledContent {
            Picker("Forget after", selection: choice) {
                ForEach(EvaMemoryForgetAfter.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Color.lifeboard(.accentPrimary))
            .accessibilityIdentifier("eva.memory.forgetAfter")
        } label: {
            Text("Forget after")
                .font(.lifeboard(.callout))
                .foregroundStyle(Color.lifeboard(.textPrimary))
        }
        .frame(minHeight: 44)
    }

    private var choice: Binding<EvaMemoryForgetAfter> {
        Binding(get: { entry.forgetAfter ?? .never }, set: onForgetAfter)
    }

    /// "Saved Dec 3 · Added by you · Forgets Mar 3".
    static func fact(for entry: EvaMemoryStatement, now: Date = Date()) -> String {
        var facts = [
            String(localized: "Saved \(day(entry.effectiveFrom, now: now))"),
            entry.provenance == .userStated ? String(localized: "Added by you") : String(localized: "Suggested by Eva")
        ]
        if let expiresAt = entry.expiresAt {
            facts.append(String(localized: "Forgets \(day(expiresAt, now: now))"))
        }
        return facts.joined(separator: " · ")
    }

    private static func day(_ date: Date, now: Date) -> String {
        let isThisYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return isThisYear
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
