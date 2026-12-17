import SharedModels
import SwiftUI
import TipKit

/// All transactions, grouped by day, searchable and filterable with chips (category, amount and
/// period). Tapping one opens it to change its category (the destination is declared by the
/// navigation stack's root, Today). While payments are waiting for their category to be
/// checked, a Review button in the navigation bar opens the review.
///
/// Select turns taps into picks: the bar at the bottom then moves the picked payments to another
/// category, or counts them in spending or leaves them out, all at once.
struct HistoryView: View {
    @State var model: HistoryViewModel
    /// The category review or a change to many payments changed something (refresh other screens
    /// and sync).
    var onTransactionChanged: @MainActor () -> Void = {}
    /// The category review on screen, if any.
    @State private var reviewQueue: ReviewQueueModel?

    private let filtersTip = HistoryFiltersTip()
    /// Whether the filters tip is showing; an inline tip that isn't would leave an empty row.
    @State private var showsFiltersTip = false
    private let reviewTip = ReviewQueueTip()
    private let swipeTip = SwipeToReviewTip()
    /// Whether the swipe tip is showing. An empty TipView still sits in the review's bottom inset
    /// (with its identifier), so it is only added while TipKit says it should show.
    @State private var showsSwipeTip = false
    /// The category list for the picked payments is open.
    @State private var isChoosingCategory = false

    var body: some View {
        List {
            // Shown once, above the chips it explains; gone for good once a filter is used.
            if showsFiltersTip {
                TipView(filtersTip, arrowEdge: .bottom)
                    .accessibilityIdentifier("historyFiltersTip")
            }
            HistoryFilterBar(model: model)
            if let summary = model.bulkSummary {
                Label {
                    Text(verbatim: summary)
                } icon: {
                    // The symbol reads "Selected" to VoiceOver: the line says it all.
                    Image(systemName: "checkmark.circle.fill")
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bulkEditSummary")
            }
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
                        if model.isSelecting {
                            SelectableTransactionRow(transaction: transaction,
                                                     isSelected: model.selection.contains(transaction.id)) {
                                model.toggleSelection(of: transaction.id)
                            }
                        } else {
                            NavigationLink(value: transaction) {
                                TransactionRow(transaction: transaction)
                            }
                            .accessibilityIdentifier("historyRow")
                        }
                    }
                } header: {
                    HStack {
                        Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .minimumScaleFactor(0.7)
                        Spacer()
                        // The day's total never gives way: the date shrinks instead.
                        Text(MoneyFormatting.string(minorUnits: day.spentMinor))
                            .monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityLabel(Text("Spent \(MoneyFormatting.string(minorUnits: day.spentMinor))"))
                    }
                }
            }
            if model.hasMore {
                // Lists draw rows lazily: this appears as the user nears the end of the page.
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .onAppear { model.loadMore() }
                    .accessibilityIdentifier("historyLoadingMore")
            }
            if model.isTruncated {
                Text("Showing the latest \(HistoryViewModel.limit). Search to find older transactions.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .undoBar()
        .navigationTitle("All transactions")
        .searchable(text: $model.search, prompt: Text("Merchant, category or amount (>50)"))
        .searchSuggestions {
            // Offered while the field is empty; typing goes straight to results.
            if model.search.isEmpty {
                RecentSearchSuggestions(model: model)
            }
        }
        .onSubmit(of: .search) { model.rememberSearch() }
        .toolbar {
            if model.isSelecting || !model.days.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(model.isSelecting ? String(localized: "Done") : String(localized: "Select")) {
                        withAnimation { model.isSelecting.toggle() }
                    }
                    .fontWeight(model.isSelecting ? .semibold : .regular)
                    .accessibilityIdentifier("historySelect")
                }
            }
            if model.reviewCount > 0, !model.isSelecting {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        reviewTip.invalidate(reason: .actionPerformed)
                        reviewQueue = model.makeReviewQueue(onChange: onTransactionChanged)
                    } label: {
                        Label(reviewTitle, systemImage: "rectangle.stack")
                            .labelStyle(.titleAndIcon)
                    }
                    .popoverTip(reviewTip, arrowEdge: .top)
                    .accessibilityLabel(Text("Review categories"))
                    .accessibilityValue(Text("\(model.reviewCount) payments to check"))
                    .accessibilityIdentifier("reviewQueue")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.isSelecting {
                BulkEditBar(model: model) { isChoosingCategory = true } onCountsAsSpending: { counts in
                    model.setCountsAsSpendingForSelection(counts, onChange: onTransactionChanged)
                }
            }
        }
        .sheet(isPresented: $isChoosingCategory) {
            BulkCategorySheet(count: model.selection.count) { category, includingFuturePayments in
                model.setCategoryForSelection(category, includingFuturePayments: includingFuturePayments,
                                              onChange: onTransactionChanged)
            }
        }
        .alert(item: $model.bulkError) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
        .onChange(of: model.bulkSummary) { _, summary in
            if let summary { AccessibilityNotification.Announcement(summary).post() }
        }
        .sheet(item: $reviewQueue, onDismiss: {
            // Categories may have changed, and fewer payments are waiting.
            model.reload()
            model.reloadReviewCount()
            // Whether or not anything was swiped, the review has been seen.
            swipeTip.invalidate(reason: .actionPerformed)
        }) { queue in
            ReviewQueueView(model: queue)
                // How the card stack works, the first time it opens.
                .safeAreaInset(edge: .bottom) {
                    if showsSwipeTip {
                        TipView(swipeTip)
                            .padding(.horizontal)
                            .accessibilityIdentifier("swipeToReviewTip")
                    }
                }
                .task {
                    for await shows in swipeTip.shouldDisplayUpdates {
                        showsSwipeTip = shows
                    }
                }
        }
        .task {
            for await shows in filtersTip.shouldDisplayUpdates {
                showsFiltersTip = shows
            }
        }
        .onChange(of: model.hasActiveFilters) { _, hasFilters in
            if hasFilters { filtersTip.invalidate(reason: .actionPerformed) }
        }
        // Also after coming back from a transaction whose category changed.
        .onAppear {
            model.reload()
            model.reloadReviewCount()
        }
        // Opening a result counts as having searched for it.
        .onDisappear { model.rememberSearch() }
    }

    /// "Review 12", or "Review 50+" when the review is full.
    private var reviewTitle: String {
        let count = model.reviewCount
        return count >= CategoryReviewQueue.limit
            ? String(localized: "Review \(count)+")
            : String(localized: "Review \(count)")
    }
}

/// A payment in Select mode: a tap picks it (or un-picks it) instead of opening it.
private struct SelectableTransactionRow: View {
    let transaction: BankTransaction
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Design.Spacing.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Design.Palette.accent : Color.secondary)
                    .accessibilityHidden(true)
                TransactionRow(transaction: transaction)
            }
            .contentShape(Rectangle())
            // One element for the whole row, under its own identifier (the row inside has one too).
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("historySelectableRow")
        }
        .buttonStyle(.plain)
    }
}

/// The bar under the list in Select mode: pick everything shown, and change the picked payments.
private struct BulkEditBar: View {
    let model: HistoryViewModel
    let onChooseCategory: () -> Void
    let onCountsAsSpending: (Bool) -> Void

    var body: some View {
        let nothingPicked = model.selection.isEmpty
        VStack(spacing: Design.Spacing.sm) {
            HStack {
                Button(model.allShownSelected ? String(localized: "Deselect all") : String(localized: "Select all shown")) {
                    model.toggleSelectAllShown()
                }
                .disabled(model.shownIDs.isEmpty)
                .accessibilityIdentifier("historySelectAll")
                Spacer()
                Text("\(model.selection.count) selected")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("historySelectedCount")
            }
            HStack(spacing: Design.Spacing.sm) {
                Button(action: onChooseCategory) {
                    Label("Category…", systemImage: "tag")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("bulkCategory")
                Menu {
                    Button {
                        onCountsAsSpending(true)
                    } label: {
                        Label("Count in spending", systemImage: "checkmark.circle")
                    }
                    .accessibilityIdentifier("bulkCountInSpending")
                    Button {
                        onCountsAsSpending(false)
                    } label: {
                        Label("Don't count in spending", systemImage: "minus.circle")
                    }
                    .accessibilityIdentifier("bulkDontCountInSpending")
                } label: {
                    Label("Count in spending", systemImage: "sum")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("bulkSpending")
            }
            .disabled(nothingPicked)
        }
        .padding(.horizontal)
        .padding(.vertical, Design.Spacing.sm)
        .background(.bar)
    }
}

/// The categories the picked payments can move to, with the switch that makes it the rule for
/// their merchants' new payments too (off until switched on).
private struct BulkCategorySheet: View {
    let count: Int
    let onChoose: (SpendCategory, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var includingFuturePayments = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Also for future payments from these merchants", isOn: $includingFuturePayments)
                        .accessibilityIdentifier("bulkIncludeFuture")
                } footer: {
                    Text("Other payments already there from these merchants keep their category. Rules for new payments are in Settings → Categories.")
                }
                Section {
                    ForEach(SpendCategory.allCases, id: \.self) { category in
                        Button {
                            onChoose(category, includingFuturePayments)
                            dismiss()
                        } label: {
                            Label {
                                Text(verbatim: category.displayName)
                                    .foregroundStyle(Design.Palette.textPrimary)
                            } icon: {
                                Image(systemName: category.symbolName)
                                    .foregroundStyle(category.tint(or: Design.Palette.accent))
                            }
                        }
                        .accessibilityIdentifier("bulkCategory-\(category.rawValue)")
                    }
                } header: {
                    Text("Move to")
                }
            }
            .navigationTitle(Text("Move \(count) payments"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("bulkCategoryCancel")
                }
            }
        }
    }
}
