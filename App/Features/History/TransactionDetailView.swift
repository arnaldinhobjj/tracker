import CalendarKit
import MapKit
import SharedModels
import SwiftUI

/// The visit a payment was made at, and how sure the match is.
struct TransactionVisit: Equatable, Sendable {
    let visit: PlaceVisit
    let confidence: MatchConfidence
}

/// Finds the visit a transaction was made at, with the same rules that put payments on calendar
/// events (`VisitTransactionMatcher`). The app hands it its visits when it starts; without them
/// (or with location logging off) the transaction page has no map.
@MainActor
final class TransactionVisitLookup {
    static let shared = TransactionVisitLookup()

    /// Visits that started this long before or after the payment are considered.
    static let searchWindow: TimeInterval = 2 * 86_400

    var visits: VisitRepository?

    func visit(for transaction: BankTransaction, now: Date = Date()) -> TransactionVisit? {
        guard let visits else { return nil }
        let start = transaction.timestamp.addingTimeInterval(-Self.searchWindow)
        let end = transaction.timestamp.addingTimeInterval(Self.searchWindow)
        let nearby = visits.visits(since: start).map(\.domain).filter { $0.arrival <= end }
        return Self.visit(for: transaction, among: nearby, now: now)
    }

    /// The one visit among `visits` that the transaction is matched to, if any.
    nonisolated static func visit(for transaction: BankTransaction, among visits: [PlaceVisit],
                                  now: Date = Date()) -> TransactionVisit? {
        let matches = VisitTransactionMatcher().match(visits: visits, transactions: [transaction], now: now)
        for visit in visits {
            if let match = matches[visit.id]?.first(where: { $0.transaction.id == transaction.id }) {
                return TransactionVisit(visit: visit, confidence: match.confidence)
            }
        }
        return nil
    }
}

/// A transaction's page: who was paid and how much, a one-tap category change, where it was
/// bought (when a logged visit matches), earlier payments to the same merchant, and a note.
/// The category the user picks is kept when the bank refreshes.
struct TransactionDetailView: View {
    @State var model: TransactionDetailModel
    @State private var includeSameMerchant = false
    @State private var noteText = ""
    @State private var visit: TransactionVisit?
    @State private var pastPayments: [BankTransaction] = []
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var split: TransactionSplit?
    @State private var isSplitting = false
    @FocusState private var noteFocused: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var avatarSize: CGFloat = 56
    @ScaledMetric(relativeTo: .caption2) private var chipMinimumWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .body) private var mapHeight: CGFloat = 160

    init(model: TransactionDetailModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Form {
            Section {
                hero
                // Rows only, no value links inside, so a view destination is safe in any stack.
                NavigationLink {
                    SpendingHistoryView(model: SpendingHistoryModel(scope: .merchant(model.transaction.merchant), repository: model.repository))
                } label: {
                    Label("All spending with \(merchantName)", systemImage: "storefront")
                }
                .accessibilityIdentifier("merchantPage")
                renameButton
            } footer: {
                if MerchantRenameStore.current?.customName(for: model.transaction.merchant) != nil {
                    Text("Renamed by you. Your bank calls it \(model.transaction.merchant).")
                }
            }

            SplitPaymentSection(transaction: model.transaction, split: split, onEdit: { isSplitting = true }, onDismissNotice: {
                _ = try? model.repository.setSplit(nil, forTransactionID: model.transaction.id)
                reloadSplit()
            })

            categorySection

            if let visit {
                visitSection(visit)
            }

            if !model.possibleDuplicates.isEmpty {
                Section {
                    Label {
                        Text(duplicateText)
                    } icon: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(Design.Palette.warning)
                    }
                    .accessibilityIdentifier("possibleDuplicate")
                    ForEach(model.possibleDuplicates) { other in
                        TransactionRow(transaction: other)
                    }
                } header: {
                    Text("Charged twice?")
                } footer: {
                    Text("Sometimes it's two real purchases. If not, contact \(merchantName) or your bank.")
                }
            }

            if merchantHistoryText != nil || !pastPayments.isEmpty {
                Section {
                    if let history = merchantHistoryText {
                        Text(history)
                            .font(.footnote)
                            .foregroundStyle(Design.Palette.textSecondary)
                            .accessibilityIdentifier("merchantHistory")
                    }
                    ForEach(pastPayments) { payment in
                        PastPaymentRow(transaction: payment)
                    }
                } header: {
                    Text("Earlier with \(merchantName)")
                }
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

            if let receipts = ReceiptStore.current {
                ReceiptSection(transactionID: model.transaction.id, store: receipts, payment: model.transaction,
                               repository: model.repository, onSplit: { reloadSplit(); model.onChange() })
            }

            if model.transaction.direction == .debit, let refunds = RefundTrackerService.current {
                ExpectedRefundSection(transaction: model.transaction, service: refunds, merchantName: merchantName)
            }

            Section {
                LabeledContent("On your statement", value: model.transaction.rawDescription)
                    .accessibilityIdentifier("statementText")
            }
        }
        .onAppear {
            noteText = model.transaction.note ?? ""
            visit = TransactionVisitLookup.shared.visit(for: model.transaction)
            loadPastPayments()
            split = model.repository.split(forTransactionID: model.transaction.id)
        }
        .undoBar()
        .sheet(isPresented: $isSplitting, onDismiss: reloadSplit) {
            SplitPaymentView(transaction: model.transaction, split: split, repository: model.repository, onChange: model.onChange)
        }
        // A likely match depends on the category (a subscription isn't bought in person).
        .onChange(of: model.transaction.category) { _, _ in
            visit = TransactionVisitLookup.shared.visit(for: model.transaction)
        }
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

    // MARK: Who and how much

    /// The merchant as the user named it, or as the bank did.
    private var merchantName: String {
        MerchantRenameStore.displayName(for: model.transaction.merchant)
    }

    /// "Rename merchant": one name for every payment from this merchant. The bank's text stays
    /// under On your statement.
    private var renameButton: some View {
        Button {
            renameText = MerchantRenameStore.current?.customName(for: model.transaction.merchant) ?? model.transaction.merchant
            isRenaming = true
        } label: {
            Label("Rename merchant", systemImage: "pencil")
        }
        .accessibilityIdentifier("renameMerchant")
        .alert("Rename merchant", isPresented: $isRenaming) {
            TextField("Name", text: $renameText)
                .accessibilityIdentifier("merchantNameField")
            Button("Save") {
                MerchantRenameStore.current?.rename(model.transaction.merchant, to: renameText)
            }
            .accessibilityIdentifier("saveMerchantName")
            if MerchantRenameStore.current?.customName(for: model.transaction.merchant) != nil {
                Button("Use the bank's name") {
                    MerchantRenameStore.current?.rename(model.transaction.merchant, to: nil)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Shown for every payment from \(model.transaction.merchant). Search finds both names.")
        }
    }

    private var hero: some View {
        let transaction = model.transaction
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Design.Spacing.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Design.Spacing.lg))
        return layout {
            MerchantAvatarView(merchant: merchantName, category: transaction.category, diameter: avatarSize)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(merchantName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(MoneyFormatting.signedString(for: transaction))
                    .font(.title.weight(.bold).monospacedDigit())
                    .foregroundStyle(transaction.direction == .credit ? Design.Palette.positive : Design.Palette.textPrimary)
                Text(heroCaption)
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Design.Spacing.xs)
        .accessibilityElement(children: .combine)
        // Colour alone doesn't say money came in: VoiceOver says so.
        .accessibilityValue(transaction.direction == .credit ? Text("Money in") : Text(""))
        .accessibilityIdentifier("transactionHero")
    }

    /// "12 December 2026 at 14:05 · Pending · Not counted".
    private var heroCaption: String {
        var parts = [dateText]
        if model.transaction.isPending { parts.append(String(localized: "Pending")) }
        if model.transaction.isExcludedFromSpending { parts.append(String(localized: "Not counted")) }
        return parts.joined(separator: " · ")
    }

    private var dateText: String {
        model.transaction.hasTime
            ? model.transaction.timestamp.formatted(date: .long, time: .shortened)
            : model.transaction.timestamp.formatted(date: .long, time: .omitted)
    }

    // MARK: Category

    private var categorySection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipMinimumWidth), spacing: Design.Spacing.sm)],
                      spacing: Design.Spacing.sm) {
                ForEach(SpendCategory.allCases, id: \.self) { category in
                    CategoryChip(category: category, isSelected: category == model.transaction.category) {
                        choose(category)
                    }
                }
            }
            .padding(.vertical, Design.Spacing.xs)
            Toggle(isOn: $includeSameMerchant) {
                if model.sameMerchantCount > 0 {
                    Text("Also change \(model.sameMerchantCount) other \(merchantName) transactions, and new ones")
                } else {
                    Text("Also use for new \(merchantName) transactions")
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
            Text("Tap a category to change it. Your choice is kept when your bank updates the transaction, and syncs to your other devices if you use cloud sync. Rules for new transactions, and your own categories, are in Settings → Categories.")
        }
    }

    /// One tap changes the category. Tapping the current one does nothing, unless the merchant's
    /// other transactions are to follow it.
    private func choose(_ category: SpendCategory) {
        guard category != model.transaction.category || includeSameMerchant else { return }
        model.setCategory(category, includingSameMerchant: includeSameMerchant)
    }

    // MARK: Where

    @ViewBuilder
    private func visitSection(_ found: TransactionVisit) -> some View {
        let coordinate = CLLocationCoordinate2D(latitude: found.visit.latitude, longitude: found.visit.longitude)
        let name = found.visit.placeName ?? String(localized: "A place you visited")
        Section {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 500, longitudinalMeters: 500)),
                interactionModes: []) {
                Marker(name, coordinate: coordinate)
            }
            .frame(height: mapHeight)
            .clipShape(RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous))
            .allowsHitTesting(false)
            // The place is named in the row below.
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(name)
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(visitCaption(found.visit))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("transactionVisit")
        } header: {
            Text("Where you were")
        } footer: {
            switch found.confidence {
            case .strong:
                Text("The place's name matches this payment, and your visit fits when you paid.")
            case .likely:
                Text("A likely match: you were here when you paid, but the place's name doesn't match the merchant.")
            }
        }
    }

    /// "Cafe · 12 Dec 2026, 12:05 to 12:40".
    private func visitCaption(_ visit: PlaceVisit) -> String {
        let arrival = visit.arrival.formatted(date: .abbreviated, time: .shortened)
        let time: String
        if let departure = visit.departure {
            let left = Calendar.current.isDate(departure, inSameDayAs: visit.arrival)
                ? departure.formatted(date: .omitted, time: .shortened)
                : departure.formatted(date: .abbreviated, time: .shortened)
            time = String(localized: "\(arrival) to \(left)")
        } else {
            time = String(localized: "From \(arrival)")
        }
        return [visit.categoryName, time].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Split

    private func reloadSplit() {
        let before = split
        split = model.repository.split(forTransactionID: model.transaction.id)
        guard split != before else { return }
        if before?.removedFromAmountMinor != nil {
            model.onChange() // A dismissed notice: nothing to undo.
        } else {
            offerSplitUndo(before: before, after: split)
        }
    }

    /// The Undo bar after splitting, changing a split or putting a payment back together.
    private func offerSplitUndo(before: TransactionSplit?, after: TransactionSplit?) {
        let message = after == nil ? String(localized: "Split removed")
            : before == nil ? String(localized: "Payment split") : String(localized: "Split changed")
        let model = model
        let id = model.transaction.id
        UndoCenter.shared.offer(message) {
            do {
                try model.repository.setSplit(before, forTransactionID: id)
            } catch {
                model.error = UserFacingError(title: String(localized: "Couldn't undo the change"),
                                              message: error.localizedDescription, action: .none)
                return
            }
            split = model.repository.split(forTransactionID: id)
            model.onChange()
        }
    }

    // MARK: Earlier payments

    private func loadPastPayments() {
        pastPayments = SpendingInsights.pastPayments(
            before: model.transaction, others: model.repository.otherTransactions(sameMerchantAs: model.transaction))
    }

    private var duplicateText: String {
        let amount = MoneyFormatting.string(minorUnits: model.transaction.amountMinor)
        return model.possibleDuplicates.count == 1
            ? String(localized: "Another \(amount) payment to \(merchantName) was made within a day of this one.")
            : String(localized: "\(model.possibleDuplicates.count) other \(amount) payments to \(merchantName) were made within a day of this one.")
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
}

/// One category in the transaction page's grid (built-in and the user's own). The current one is
/// outlined and ticked, so it doesn't stand out by colour alone.
private struct CategoryChip: View {
    let category: SpendCategory
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous)
        Button(action: action) {
            VStack(spacing: Design.Spacing.xs) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : category.symbolName)
                    .font(.body.weight(.medium))
                    // The user's own categories show their colour (the name says which it is).
                    .foregroundStyle(isSelected ? Design.Palette.accent : category.tint(or: Design.Palette.textPrimary))
                Text(verbatim: category.displayName)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(isSelected ? Design.Palette.accent : Design.Palette.textPrimary)
            .padding(.horizontal, Design.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget + Design.Spacing.sm)
            .background(isSelected ? Design.Palette.accentSoft : Design.Palette.nestedBackground, in: shape)
            .overlay {
                if isSelected {
                    shape.strokeBorder(Design.Palette.accent, lineWidth: 1.5)
                }
            }
            .contentShape(shape)
        }
        // Each button in the row takes its own taps (a plain row would trigger them all).
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: category.displayName))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(isSelected ? "transactionCategory" : "categoryChip")
    }
}

/// An earlier payment to the same merchant: when, and how much.
private struct PastPaymentRow: View {
    let transaction: BankTransaction

    var body: some View {
        HStack(spacing: Design.Spacing.md) {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(transaction.timestamp.formatted(date: .abbreviated, time: .omitted))
                    .foregroundStyle(Design.Palette.textPrimary)
                if transaction.isPending {
                    Text("Pending")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            }
            Spacer(minLength: Design.Spacing.sm)
            Text(MoneyFormatting.signedString(for: transaction))
                .font(.body.monospacedDigit())
                .foregroundStyle(transaction.direction == .credit ? Design.Palette.positive : Design.Palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(transaction.direction == .credit ? Text("Money in") : Text(""))
        .accessibilityIdentifier("pastPayment")
    }
}
