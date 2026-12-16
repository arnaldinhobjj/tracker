import SharedModels
import SwiftUI

/// The sheet for adding a payment by hand (cash, or a card DayLedger isn't linked to), or for
/// changing or deleting one added earlier: amount, merchant, category, date and (when adding) a
/// note.
struct AddTransactionView: View {
    let repository: TransactionRepository
    /// The payment being changed; nil adds a new one.
    let editing: BankTransaction?
    /// Called after the payment is saved or deleted (refresh screens and sync).
    var onChange: @MainActor () -> Void
    /// Called after the payment is deleted.
    var onDeleted: @MainActor () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ManualPaymentDraft
    @State private var isConfirmingDelete = false
    @State private var error: UserFacingError?
    @FocusState private var isAmountFocused: Bool

    init(repository: TransactionRepository, editing: BankTransaction? = nil, onChange: @escaping @MainActor () -> Void,
         onDeleted: @escaping @MainActor () -> Void = {}) {
        self.repository = repository
        self.editing = editing
        self.onChange = onChange
        self.onDeleted = onDeleted
        _draft = State(initialValue: editing.map(ManualPaymentDraft.init(editing:)) ?? ManualPaymentDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Money out or in", selection: moneyIn) {
                        Text("Money out").tag(false)
                        Text("Money in").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityIdentifier("manualPaymentDirection")
                }

                Section {
                    if draft.kind.isMoneyIn {
                        Picker("Type", selection: $draft.kind) {
                            Text("Income").tag(ManualPaymentDraft.Kind.income)
                            Text("Refund").tag(ManualPaymentDraft.Kind.refund)
                        }
                        .accessibilityIdentifier("manualPaymentMoneyInKind")
                    }
                    LabeledContent {
                        TextField("0.00", text: $draft.amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($isAmountFocused)
                            .accessibilityLabel(Text("Amount, in pounds"))
                            .accessibilityIdentifier("manualPaymentAmount")
                    } label: {
                        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                            Text("Amount")
                            if draft.isAmountInvalid {
                                Text("Enter an amount in pounds, like 4 or 12.50")
                                    .font(.caption)
                                    .foregroundStyle(Design.Palette.warning)
                            }
                        }
                    }
                    TextField(merchantPrompt, text: $draft.merchant)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .accessibilityLabel(Text("Merchant"))
                        .accessibilityIdentifier("manualPaymentMerchant")
                }

                Section {
                    if draft.kind != .income {
                        Picker("Category", selection: Binding(get: { draft.category }, set: { draft.choose($0) })) {
                            ForEach(ManualPaymentDraft.categories, id: \.self) { category in
                                Label(category.displayName, systemImage: category.symbolName).tag(category)
                            }
                        }
                        .accessibilityIdentifier("manualPaymentCategory")
                    }
                    DatePicker("Date", selection: $draft.date, in: ...max(Date(), draft.date))
                        .accessibilityIdentifier("manualPaymentDate")
                    if draft.kind == .moneyOut {
                        Toggle("Paid with cash I already took out", isOn: $draft.paidWithWithdrawnCash)
                            .accessibilityIdentifier("manualPaymentWithdrawnCash")
                    }
                } footer: {
                    if draft.kind == .moneyOut, draft.paidWithWithdrawnCash {
                        Text("The cash machine withdrawal already counted, so this stays in your history without counting twice.")
                    } else if draft.kind == .refund {
                        Text("A refund is taken off your spending in its category.")
                    }
                }

                Section {
                    // When editing, the note stays on the payment's page (which saves it itself), so
                    // two places never write it at once.
                    if editing == nil {
                        TextField("Note (optional)", text: $draft.note, axis: .vertical)
                            .lineLimit(1...4)
                            .accessibilityIdentifier("manualPaymentNote")
                    }
                } footer: {
                    Text("Payments you add count in your spending and budgets, and sync to your other devices if you use cloud sync. Refreshing your bank never changes or removes them.")
                }

                if editing != nil {
                    Section {
                        Button("Delete payment", role: .destructive) {
                            isConfirmingDelete = true
                        }
                        .accessibilityIdentifier("manualPaymentDelete")
                    }
                }
            }
            .navigationTitle(editing == nil ? Text("Add payment") : Text("Edit payment"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Add" : "Save") { save() }
                        .disabled(!draft.canSave)
                        .accessibilityIdentifier("manualPaymentSave")
                }
            }
            .confirmationDialog("Delete this payment?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete payment", role: .destructive) { delete() }
            } message: {
                Text("It's removed from your spending and from your other devices.")
            }
            .alert(Text(verbatim: error?.title ?? ""), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: error?.message ?? "")
            }
            .onAppear {
                if editing == nil { isAmountFocused = true }
            }
        }
    }

    /// The Money out / Money in switch: money in starts as income.
    private var moneyIn: Binding<Bool> {
        Binding(get: { draft.kind.isMoneyIn }, set: { draft.kind = $0 ? (draft.kind.isMoneyIn ? draft.kind : .income) : .moneyOut })
    }

    private var merchantPrompt: LocalizedStringKey {
        switch draft.kind {
        case .moneyOut: "Where you paid"
        case .income: "Who paid you"
        case .refund: "Who refunded you"
        }
    }

    private func save() {
        guard let transaction = draft.transaction(replacing: editing) else { return }
        do {
            try repository.saveManualPayment(transaction)
        } catch {
            self.error = UserFacingError(error)
            return
        }
        onChange()
        dismiss()
    }

    private func delete() {
        guard let editing else { return }
        // The saved copy (its category and note may be newer than the sheet's), for Undo.
        let removed = repository.transaction(id: editing.id) ?? editing
        let split = repository.split(forTransactionID: editing.id)
        do {
            try repository.deleteManualPayment(id: editing.id)
        } catch {
            self.error = UserFacingError(error)
            return
        }
        onChange()
        onDeleted()
        dismiss()
        let repository = repository
        let onChange = onChange
        UndoCenter.shared.offer(String(localized: "Payment deleted")) {
            Self.restore(removed, split: split, in: repository)
            onChange()
        }
    }

    /// Puts a deleted payment back as it was, split included.
    static func restore(_ payment: BankTransaction, split: TransactionSplit?, in repository: TransactionRepository) {
        try? repository.saveManualPayment(payment)
        if let split {
            _ = try? repository.setSplit(split, forTransactionID: payment.id)
        }
    }
}

/// A transaction's page, pushed from Today or History. For a payment the user added it also has
/// an Edit button (amount, merchant, date and so on can change, and it can be deleted); the page
/// shows the saved changes, and closes when the payment is deleted.
struct TransactionDestinationView: View {
    let repository: TransactionRepository
    var onChange: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var transaction: BankTransaction
    @State private var isEditing = false
    @State private var wasDeleted = false

    init(transaction: BankTransaction, repository: TransactionRepository, onChange: @escaping @MainActor () -> Void) {
        self.repository = repository
        self.onChange = onChange
        _transaction = State(initialValue: repository.parentTransaction(of: transaction)) // A part edits its whole payment.
    }

    var body: some View {
        TransactionDetailView(model: TransactionDetailModel(transaction: transaction, repository: repository, onChange: onChange))
            // A new page (and model) for the saved payment.
            .id(transaction)
            .toolbar {
                if transaction.isManual {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { isEditing = true }
                            .accessibilityIdentifier("manualPaymentEdit")
                    }
                }
            }
            // Back to the list once the sheet has gone, when the payment was deleted.
            .sheet(isPresented: $isEditing, onDismiss: { if wasDeleted { dismiss() } }) {
                // The page's own changes (category, note) may be newer than the copy it opened with.
                AddTransactionView(repository: repository, editing: repository.transaction(id: transaction.id) ?? transaction) {
                    if let saved = repository.transaction(id: transaction.id) { transaction = saved }
                    onChange()
                } onDeleted: {
                    wasDeleted = true
                }
            }
    }
}
