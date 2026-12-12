import SharedModels
import SwiftUI
import TipKit

/// All transactions, grouped by day, searchable and filterable with chips (category, amount and
/// period). Tapping one opens it to change its category (the destination is declared by the
/// navigation stack's root, Today). While payments are waiting for their category to be
/// checked, a Review button in the navigation bar opens the review.
struct HistoryView: View {
    @State var model: HistoryViewModel
    /// The category review changed a payment's category (refresh other screens and sync).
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

    var body: some View {
        List {
            // Shown once, above the chips it explains; gone for good once a filter is used.
            if showsFiltersTip {
                TipView(filtersTip, arrowEdge: .bottom)
                    .accessibilityIdentifier("historyFiltersTip")
            }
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
        .toolbar {
            if model.reviewCount > 0 {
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
