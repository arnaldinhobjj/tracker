import SharedModels
import SwiftUI

/// The payments whose notes may hold a tag. Tags aren't stored anywhere: they are read from the
/// notes each time (only notes with a # are kept, so the rest of the history isn't converted).
@MainActor
enum TaggedPayments {
    static func all(in repository: TransactionRepository) -> [BankTransaction] {
        repository.allStored().filter { $0.note?.contains("#") == true }.map(\.domain)
    }
}

/// Every tag used in the notes, A to Z, with what was spent on it and how many payments carry it
/// this year. Tapping a tag shows All transactions filtered by it. Opened from the Tag chip's
/// "All tags" in the history.
struct TagsView: View {
    let repository: TransactionRepository
    /// The tag in the history's filter now, ticked in the list.
    let selected: TransactionTag?
    /// Filters the history by the tag tapped.
    let onSelect: (TransactionTag) -> Void
    var now: Date = Date()
    var calendar: Calendar = .current

    @State private var summaries: [TransactionTags.Summary] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if summaries.isEmpty {
                    ContentUnavailableView {
                        Label("No tags yet", systemImage: "number")
                    } description: {
                        Text("Add a word starting with # to a payment's note, like #holiday, and it shows up here.")
                    }
                } else {
                    Section {
                        ForEach(summaries) { summary in
                            Button {
                                onSelect(summary.tag)
                                dismiss()
                            } label: {
                                row(summary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("tagRow")
                        }
                    } header: {
                        Text("This year")
                    } footer: {
                        Text("Tags are words starting with # in your notes. Spending leaves out income, transfers and payments that don't count.")
                    }
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                summaries = TransactionTags.summaries(of: TaggedPayments.all(in: repository), now: now, calendar: calendar)
            }
        }
    }

    private func row(_ summary: TransactionTags.Summary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                Text(verbatim: summary.tag.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Design.Palette.textPrimary)
                Text("\(summary.paymentCount) tagged payments")
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            Spacer()
            Text(MoneyFormatting.string(minorUnits: summary.spentMinor))
                .monospacedDigit()
                .foregroundStyle(Design.Palette.textPrimary)
            if summary.tag == selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Design.Palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Design.Size.minimumTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tag \(summary.tag.name)"))
        .accessibilityValue(Text("\(MoneyFormatting.string(minorUnits: summary.spentMinor)), \(summary.paymentCount) tagged payments"))
        .accessibilityAddTraits(summary.tag == selected ? [.isSelected] : [])
        .accessibilityHint(Text("Shows these payments"))
    }
}
