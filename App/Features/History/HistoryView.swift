import SharedModels
import SwiftUI

/// All transactions, grouped by day, searchable and filterable with chips (category, amount and
/// period). Tapping one opens it to change its category (the destination is declared by the
/// navigation stack's root, Today).
struct HistoryView: View {
    @State var model: HistoryViewModel

    var body: some View {
        List {
            HistoryFilterBar(model: model)
            if model.days.isEmpty {
                ContentUnavailableView {
                    Label(model.isFiltering ? "No matching transactions" : "No transactions yet",
                          systemImage: model.isFiltering ? "magnifyingglass" : "list.bullet.rectangle")
                } description: {
                    if model.isFiltering {
                        Text("Try another search or fewer filters.")
                    }
                }
            }
            ForEach(model.days) { day in
                Section {
                    ForEach(day.transactions) { transaction in
                        NavigationLink(value: transaction) {
                            TransactionRow(transaction: transaction)
                        }
                        .accessibilityIdentifier("historyRow")
                    }
                } header: {
                    HStack {
                        Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        Spacer()
                        Text(MoneyFormatting.string(minorUnits: day.spentMinor))
                            .monospacedDigit()
                            .accessibilityLabel(Text("Spent \(MoneyFormatting.string(minorUnits: day.spentMinor))"))
                    }
                }
            }
            if model.isTruncated {
                Text("Showing the latest \(HistoryViewModel.limit). Search to find older transactions.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("All transactions")
        .searchable(text: $model.search, prompt: Text("Merchant, category or amount (>50)"))
        .searchSuggestions {
            // Offered while the field is empty; typing goes straight to results.
            if model.search.isEmpty {
                RecentSearchSuggestions(model: model)
            }
        }
        .onSubmit(of: .search) { model.rememberSearch() }
        // Also after coming back from a transaction whose category changed.
        .onAppear { model.reload() }
        // Opening a result counts as having searched for it.
        .onDisappear { model.rememberSearch() }
    }
}
