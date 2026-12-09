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

/// A transaction's details, and its category (the user's choice is kept when the bank refreshes).
struct TransactionDetailView: View {
    @State var model: TransactionDetailModel
    @State private var includeSameMerchant = false
    @State private var noteText = ""
    @FocusState private var noteFocused: Bool

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.transaction.merchant)
                        .font(.title2.weight(.semibold))
                    Text(MoneyFormatting.signedString(for: model.transaction))
                        .font(.title3.monospacedDigit())
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                LabeledContent("Date", value: dateText)
                if model.transaction.isPending {
                    LabeledContent("Status", value: String(localized: "Pending"))
                }
                LabeledContent("On your statement", value: model.transaction.rawDescription)
                if let history = merchantHistoryText {
                    Text(history)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("merchantHistory")
                }
                // Rows only, no value links inside, so a view destination is safe in any stack.
                NavigationLink {
                    SpendingHistoryView(model: SpendingHistoryModel(scope: .merchant(model.transaction.merchant), repository: model.repository))
                } label: {
                    Label("All spending with \(model.transaction.merchant)", systemImage: "storefront")
                }
                .accessibilityIdentifier("merchantPage")
            }

            if !model.possibleDuplicates.isEmpty {
                Section {
                    Label {
                        Text(duplicateText)
                    } icon: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.orange)
                    }
                    .accessibilityIdentifier("possibleDuplicate")
                    ForEach(model.possibleDuplicates) { other in
                        TransactionRow(transaction: other)
                    }
                } header: {
                    Text("Charged twice?")
                } footer: {
                    Text("Sometimes it's two real purchases. If not, contact \(model.transaction.merchant) or your bank.")
                }
            }

            Section {
                Picker("Category", selection: Binding(
                    get: { model.transaction.category },
                    set: { model.setCategory($0, includingSameMerchant: includeSameMerchant) }
                )) {
                    ForEach(SpendCategory.allCases, id: \.self) { category in
                        Label(category.displayName, systemImage: category.symbolName).tag(category)
                    }
                }
                .pickerStyle(.navigationLink)
                .accessibilityIdentifier("transactionCategory")
                Toggle(isOn: $includeSameMerchant) {
                    if model.sameMerchantCount > 0 {
                        Text("Also change \(model.sameMerchantCount) other \(model.transaction.merchant) transactions, and new ones")
                    } else {
                        Text("Also use for new \(model.transaction.merchant) transactions")
                    }
                }
                .accessibilityIdentifier("includeSameMerchant")
                if model.isCategoryChosenByUser {
                    Button("Use the automatic category") {
                        model.setCategory(nil, includingSameMerchant: includeSameMerchant)
                    }
                }
            } header: {
                Text("Category")
            } footer: {
                Text("Your choice is kept when your bank updates the transaction, and syncs to your other devices if you use cloud sync. Rules for new transactions are in Settings → Category rules.")
            }

            Section {
                TextField("Add a note", text: $noteText, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($noteFocused)
                    .submitLabel(.done)
                    .onSubmit { model.saveNote(noteText) }
                    .accessibilityIdentifier("transactionNote")
                Toggle("Count in spending", isOn: Binding(
                    get: { model.countsAsSpending },
                    set: { model.setCountsAsSpending($0) }
                ))
                .accessibilityIdentifier("countsAsSpending")
            } header: {
                Text("Note")
            } footer: {
                Text("Turn off Count in spending for money you'll get back, like a shared bill or a work expense. It stays in your history but not in totals or budgets.")
            }
        }
        .onAppear { noteText = model.transaction.note ?? "" }
        .onChange(of: noteFocused) { _, focused in
            if !focused { model.saveNote(noteText) }
        }
        // Also saved when leaving the screen while still typing.
        .onDisappear { model.saveNote(noteText) }
        .navigationTitle("Transaction")
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: $model.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private var duplicateText: String {
        let amount = MoneyFormatting.string(minorUnits: model.transaction.amountMinor)
        return model.possibleDuplicates.count == 1
            ? String(localized: "Another \(amount) payment to \(model.transaction.merchant) was made within a day of this one.")
            : String(localized: "\(model.possibleDuplicates.count) other \(amount) payments to \(model.transaction.merchant) were made within a day of this one.")
    }

    /// "Paid 12 times · last before this on 3 March"; nil for a first payment.
    private var merchantHistoryText: String? {
        let history = model.merchantHistory
        guard history.paymentCount > 1 || history.previousPayment != nil else { return nil }
        var parts = [history.paymentCount == 1 ? String(localized: "Paid once")
                                                : String(localized: "Paid \(history.paymentCount) times")]
        if let previous = history.previousPayment {
            parts.append(String(localized: "last before this on \(previous.formatted(date: .long, time: .omitted))"))
        }
        if SpendingCalculator.isSpend(model.transaction),
           let change = history.changeFromPreviousMinor(model.transaction.amountMinor) {
            if change == 0 {
                parts.append(String(localized: "the same as last time"))
            } else {
                let amount = MoneyFormatting.string(minorUnits: abs(change))
                parts.append(change > 0 ? String(localized: "\(amount) more than last time")
                                        : String(localized: "\(amount) less than last time"))
            }
        }
        return parts.joined(separator: " · ")
    }

    private var dateText: String {
        model.transaction.hasTime
            ? model.transaction.timestamp.formatted(date: .long, time: .shortened)
            : model.transaction.timestamp.formatted(date: .long, time: .omitted)
    }
}
