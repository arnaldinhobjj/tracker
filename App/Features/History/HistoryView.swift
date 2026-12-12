import SharedModels
import SwiftUI

/// All transactions, grouped by day, searchable and filterable by category. Tapping one opens it
/// to change its category (the destination is declared by the navigation stack's root, Today).
struct HistoryView: View {
    @State var model: HistoryViewModel

    var body: some View {
        List {
            if model.days.isEmpty {
                ContentUnavailableView {
                    Label(model.isFiltering ? "No matching transactions" : "No transactions yet",
                          systemImage: model.isFiltering ? "magnifyingglass" : "list.bullet.rectangle")
                } description: {
                    if model.isFiltering {
                        Text("Try another search or category.")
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Category", selection: $model.category) {
                        Text("All categories").tag(SpendCategory?.none)
                        ForEach(SpendCategory.allCases, id: \.self) { category in
                            Label(category.displayName, systemImage: category.symbolName).tag(Optional(category))
                        }
                    }
                } label: {
                    Image(systemName: model.category == nil
                          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .accessibilityLabel(Text("Filter by category"))
                        .accessibilityValue(Text(model.category?.displayName ?? String(localized: "All categories")))
                }
                .accessibilityIdentifier("categoryFilter")
            }
        }
        // Also after coming back from a transaction whose category changed.
        .onAppear { model.reload() }
    }
}
