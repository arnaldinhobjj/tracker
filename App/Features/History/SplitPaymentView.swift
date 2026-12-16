import SharedModels
import SwiftUI

/// What the split form holds: 2 to 5 parts, each an amount as typed and a category, and the split
/// they make once they add up to the payment.
struct SplitPaymentDraft: Equatable {
    struct Part: Equatable, Identifiable {
        let id: UUID
        /// The amount as typed ("12.50", "£3", "4,99").
        var amountText: String
        var category: SpendCategory

        init(id: UUID = UUID(), amountMinor: Int, category: SpendCategory) {
            self.id = id
            amountText = GoalAmount.typedText(forMinorUnits: amountMinor)
            self.category = category
        }

        /// Nil when the text isn't a positive amount of pounds.
        var amountMinor: Int? { GoalAmount.minorUnits(fromTyped: amountText) }

        /// Something was typed that isn't an amount.
        var isAmountInvalid: Bool {
            !amountText.trimmingCharacters(in: .whitespaces).isEmpty && amountMinor == nil
        }
    }

    /// The payment's amount, which the parts must add up to.
    let totalMinor: Int
    var parts: [Part]

    /// The categories a part can be in: everything a payment out can be (not Income or Transfer).
    static var categories: [SpendCategory] { ManualPaymentDraft.categories }

    /// The form for `transaction`: its current split, or two even parts in its category (the
    /// second in Other, as that's usually what's split off).
    init(transaction: BankTransaction, split: TransactionSplit?) {
        totalMinor = transaction.amountMinor
        if let split, split.isValid(totalMinor: transaction.amountMinor) {
            parts = split.parts.map { Part(amountMinor: $0.amountMinor, category: $0.category) }
        } else {
            let first = Self.categories.contains(transaction.category) ? transaction.category : .other
            let even = TransactionSplit.even(totalMinor: transaction.amountMinor, count: TransactionSplit.minimumParts, category: first)
            parts = even.parts.enumerated().map { index, part in
                Part(amountMinor: part.amountMinor, category: index == 0 ? first : .other)
            }
        }
    }

    var canAddPart: Bool { parts.count < TransactionSplit.maximumParts }
    var canRemovePart: Bool { parts.count > TransactionSplit.minimumParts }

    /// Adds a part holding what's left to assign (empty when nothing is), in Other.
    mutating func addPart() {
        guard canAddPart else { return }
        parts.append(Part(amountMinor: max(leftMinor, 0), category: .other))
    }

    mutating func removePart(id: Part.ID) {
        guard canRemovePart else { return }
        parts.removeAll { $0.id == id }
    }

    /// The same parts and categories, with the amount shared out evenly (pennies to the first).
    mutating func splitEvenly() {
        let even = TransactionSplit.even(totalMinor: totalMinor, count: parts.count, category: .other)
        for index in parts.indices {
            parts[index].amountText = GoalAmount.typedText(forMinorUnits: even.parts[index].amountMinor)
        }
    }

    /// The amount typed so far (parts that aren't amounts yet count as nothing).
    var assignedMinor: Int { parts.reduce(0) { $0 + ($1.amountMinor ?? 0) } }

    /// What's still to put in a part; negative when the parts add up to too much.
    var leftMinor: Int { totalMinor - assignedMinor }

    /// The split to save; nil until every part has an amount and they add up to the payment.
    var split: TransactionSplit? {
        var parts: [TransactionSplit.Part] = []
        for part in self.parts {
            guard let amount = part.amountMinor else { return nil }
            parts.append(TransactionSplit.Part(amountMinor: amount, category: part.category))
        }
        let split = TransactionSplit(parts: parts)
        return split.isValid(totalMinor: totalMinor) ? split : nil
    }

    /// The line under the parts: what's left, too much, or that it adds up.
    var statusText: String {
        let left = leftMinor
        if left > 0 { return String(localized: "\(MoneyFormatting.string(minorUnits: left)) left to split") }
        if left < 0 { return String(localized: "\(MoneyFormatting.string(minorUnits: -left)) more than the payment") }
        return String(localized: "Adds up to \(MoneyFormatting.string(minorUnits: totalMinor))")
    }
}

/// The sheet that splits a payment into 2 to 5 parts, each with an amount and a category, that add
/// up to the payment. Each part then counts as a payment of its own in totals, budgets, charts,
/// widgets and exports. It can also put a split payment back together.
struct SplitPaymentView: View {
    let transaction: BankTransaction
    let repository: TransactionRepository
    /// Called after the split is saved or removed (refresh screens and sync).
    var onChange: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: SplitPaymentDraft
    @State private var error: UserFacingError?
    private let isSplit: Bool

    /// `split`: how the payment is split now (nil when it isn't).
    init(transaction: BankTransaction, split: TransactionSplit?, repository: TransactionRepository,
         onChange: @escaping @MainActor () -> Void) {
        self.transaction = transaction
        self.repository = repository
        self.onChange = onChange
        isSplit = split?.isValid(totalMinor: transaction.amountMinor) ?? false
        _draft = State(initialValue: SplitPaymentDraft(transaction: transaction, split: split))
    }

    private var merchantName: String {
        MerchantRenameStore.displayName(for: transaction.merchant)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(merchantName, value: MoneyFormatting.string(minorUnits: transaction.amountMinor))
                        .accessibilityIdentifier("splitTotal")
                } footer: {
                    Text("Each part counts as a payment of its own in your spending, budgets and charts.")
                }

                ForEach($draft.parts) { $part in
                    let number = (draft.parts.firstIndex { $0.id == part.id } ?? 0) + 1
                    Section {
                        LabeledContent {
                            TextField("0.00", text: $part.amountText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(Text("Part \(number) amount, in pounds"))
                                .accessibilityIdentifier("splitPartAmount")
                        } label: {
                            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                                Text("Amount")
                                if part.isAmountInvalid {
                                    Text("Enter an amount in pounds, like 4 or 12.50")
                                        .font(.caption)
                                        .foregroundStyle(Design.Palette.warning)
                                }
                            }
                        }
                        Picker("Category", selection: $part.category) {
                            ForEach(SplitPaymentDraft.categories, id: \.self) { category in
                                Label(category.displayName, systemImage: category.symbolName).tag(category)
                            }
                        }
                        .accessibilityIdentifier("splitPartCategory")
                        if draft.canRemovePart {
                            Button("Remove part", role: .destructive) {
                                draft.removePart(id: part.id)
                            }
                            .accessibilityIdentifier("splitRemovePart")
                        }
                    } header: {
                        Text("Part \(number)")
                    }
                }

                Section {
                    Text(draft.statusText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(draft.leftMinor == 0 ? Design.Palette.textSecondary : Design.Palette.warning)
                        .accessibilityIdentifier("splitStatus")
                    if draft.canAddPart {
                        Button("Add a part", systemImage: "plus") { draft.addPart() }
                            .accessibilityIdentifier("splitAddPart")
                    }
                    Button("Split evenly", systemImage: "equal") { draft.splitEvenly() }
                        .accessibilityIdentifier("splitEvenly")
                } footer: {
                    Text("Up to \(TransactionSplit.maximumParts) parts. If your bank changes this payment's amount, the split is removed and its page says so.")
                }

                if isSplit {
                    Section {
                        Button("Don't split this payment", role: .destructive) { save(nil) }
                            .accessibilityIdentifier("splitRemove")
                    }
                }
            }
            .navigationTitle(Text("Split payment"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(draft.split) }
                        .disabled(draft.split == nil)
                        .accessibilityIdentifier("splitSave")
                }
            }
            .alert(Text(verbatim: error?.title ?? ""), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: error?.message ?? "")
            }
        }
    }

    private func save(_ split: TransactionSplit?) {
        do {
            try repository.setSplit(split, forTransactionID: transaction.id)
        } catch {
            self.error = UserFacingError(error)
            return
        }
        Haptics.play(.categoryChanged)
        onChange()
        dismiss()
    }
}

/// On a payment's page: the parts it's split into (or that a bank update removed its split), and
/// the button that splits it.
struct SplitPaymentSection: View {
    let transaction: BankTransaction
    let split: TransactionSplit?
    let onEdit: () -> Void
    let onDismissNotice: () -> Void

    var body: some View {
        if let split, split.isValid(totalMinor: transaction.amountMinor) {
            Section {
                ForEach(Array(split.parts.enumerated()), id: \.offset) { _, part in
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: part.amountMinor))
                            .monospacedDigit()
                    } label: {
                        if part.countsInSpending {
                            Label(part.category.displayName, systemImage: part.category.symbolName)
                        } else {
                            // Others' share of a bill split from a receipt.
                            Label("Others' share · Not counted", systemImage: "person.2")
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("splitPart")
                }
                Button("Change split", systemImage: "square.split.2x1", action: onEdit)
                    .accessibilityIdentifier("splitPayment")
            } header: {
                Text("Split into \(split.parts.count) parts")
            } footer: {
                Text("Each part counts in its own category. The category below is used only if the split is removed.")
            }
        } else {
            Section {
                if let removed = split?.removedFromAmountMinor {
                    Label {
                        Text("Your bank changed this payment from \(MoneyFormatting.string(minorUnits: removed)) to \(MoneyFormatting.string(minorUnits: transaction.amountMinor)), so its split was removed.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(Design.Palette.warning)
                    }
                    .accessibilityIdentifier("splitRemovedNotice")
                    Button("OK", action: onDismissNotice)
                        .accessibilityIdentifier("splitDismissNotice")
                }
                if TransactionSplit.canSplit(transaction) {
                    Button(split?.removedFromAmountMinor == nil ? LocalizedStringKey("Split payment") : LocalizedStringKey("Split again"),
                           systemImage: "square.split.2x1",
                           action: onEdit)
                        .accessibilityIdentifier("splitPayment")
                }
            } footer: {
                if TransactionSplit.canSplit(transaction) {
                    Text("Divide it into parts with their own categories, like groceries and home from one shop.")
                }
            }
        }
    }
}
