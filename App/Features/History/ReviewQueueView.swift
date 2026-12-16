import AIKit
import Observation
import SharedModels
import SwiftUI

/// What the category review needs from the running app: its preferences (for the payments that
/// were skipped) and what to do after a category changes. `AppEnvironment` sets both when it
/// is built, so sample data and the developer account keep their own.
@MainActor
enum CategoryReview {
    private(set) static var defaults: UserDefaults = .standard
    private static var onChanged: @MainActor () -> Void = {}

    /// `onChanged` runs after the review changes a category (to refresh the widget and sync).
    /// Screens that show the payments are refreshed by whoever opened the history
    /// (`HistoryView.onTransactionChanged`).
    static func attach(defaults: UserDefaults, onChanged: @escaping @MainActor () -> Void) {
        self.defaults = defaults
        self.onChanged = onChanged
    }

    static func categoriesChanged() {
        onChanged()
    }
}

/// Where the payments skipped in the category review are kept: on this device only, under
/// their own key. They aren't synced or uploaded, and "Delete all my data" removes them with
/// the app's other preferences.
struct ReviewSkipStore {
    static let key = "history.reviewSkipped"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The store for the data on screen (the running `AppEnvironment`'s preferences).
    @MainActor
    static func current() -> ReviewSkipStore {
        ReviewSkipStore(defaults: CategoryReview.defaults)
    }

    func load() -> ReviewSkips {
        ReviewSkips(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func save(_ skips: ReviewSkips) {
        if skips.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(skips.ids, forKey: Self.key)
        }
    }
}

/// A review of the payments whose category nobody has checked: confirm it, change it or skip
/// the payment, one at a time, with the last step undoable.
@MainActor
@Observable
final class ReviewQueueModel: Identifiable {
    /// What the last step did, so it can be undone.
    private struct Step {
        enum Change {
            case skipped
            /// `rule`: the merchant whose rule was set, and what it was before (nil: none).
            case categorised(rule: (merchant: String, previous: SpendCategory?)?)
        }

        /// The payments taken off the stack, top first.
        var transactions: [BankTransaction]
        var change: Change
    }

    private(set) var deck: CategoryReviewDeck
    /// A changed category is also used for the merchant's other payments in the review and for
    /// its new ones.
    var remembersMerchant = true
    var error: UserFacingError?
    private var lastStep: Step?

    private let repository: TransactionRepository
    private let skips: ReviewSkipStore
    private let calendar: Calendar
    private let now: () -> Date
    private let onChange: @MainActor () -> Void

    init(repository: TransactionRepository, skips: ReviewSkipStore? = nil, calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init, onChange: (@MainActor () -> Void)? = nil) {
        let skips = skips ?? .current()
        self.repository = repository
        self.skips = skips
        self.calendar = calendar
        self.now = now
        let whenChanged: @MainActor () -> Void = { CategoryReview.categoriesChanged() }
        self.onChange = onChange ?? whenChanged
        deck = CategoryReviewDeck(Self.waiting(in: repository, skips: skips, now: now(), calendar: calendar))
    }

    /// The payments waiting for a review, newest first.
    static func waiting(in repository: TransactionRepository, skips: ReviewSkipStore, now: Date,
                        calendar: Calendar = .current) -> [BankTransaction] {
        let start = CategoryReviewQueue.earliestDate(now: now, calendar: calendar)
        // Past the end of today; the queue itself leaves out anything dated later.
        let candidates = repository.transactions(from: start, to: now.addingTimeInterval(2 * 86_400))
        return CategoryReviewQueue.queue(from: candidates, skippedIDs: skips.load().idSet, now: now, calendar: calendar)
    }

    var canUndo: Bool { lastStep != nil }

    /// Why the top payment is in the review.
    var currentReason: CategoryReviewQueue.Reason? {
        deck.current.flatMap { CategoryReviewQueue.reason(for: $0, now: now(), calendar: calendar) }
    }

    /// Whether a rule for the top payment's merchant can be kept.
    var canRememberMerchant: Bool {
        guard let current = deck.current, repository.rules != nil else { return false }
        return TransactionRepository.canTakeRule(current)
    }

    /// The category is right: it becomes the user's own choice, which bank refreshes keep.
    func confirm() {
        guard let current = deck.current else { return }
        guard save(current.category, for: [current]) else { return }
        finish([current], .categorised(rule: nil))
    }

    /// Changes the top payment's category. With `remembersMerchant`, the merchant's other
    /// payments in the review change too and its new ones are sorted the same way. Picking the
    /// category it already has confirms it.
    func setCategory(_ category: SpendCategory) {
        guard let current = deck.current else { return }
        guard category != current.category else {
            confirm()
            return
        }
        let remembers = remembersMerchant && canRememberMerchant
        let changed = [current] + (remembers ? deck.othersFromCurrentMerchant : [])
        guard save(category, for: changed) else { return }
        var rule: (merchant: String, previous: SpendCategory?)?
        if remembers, let rules = repository.rules {
            rule = (merchant: current.merchant, previous: rules.category(for: current.merchant))
            rules.set(category, for: current.merchant)
        }
        finish(changed, .categorised(rule: rule))
    }

    /// Leaves the top payment as it is and doesn't offer it again.
    func skip() {
        guard let current = deck.current else { return }
        var skipped = skips.load()
        skipped.add(current.id)
        skips.save(skipped)
        finish([current], .skipped)
    }

    /// Takes back the last step and puts its payments back on top.
    func undo() {
        guard let step = lastStep else { return }
        switch step.change {
        case .skipped:
            var skipped = skips.load()
            for transaction in step.transactions { skipped.remove(transaction.id) }
            skips.save(skipped)
        case .categorised(let rule):
            // Exactly as they were: the category they had, and not the user's own choice.
            do {
                try repository.restoreCategories(from: step.transactions, now: now())
            } catch {
                self.error = UserFacingError(title: String(localized: "Couldn't undo the change"),
                                             message: error.localizedDescription, action: .none)
                return
            }
            if let rule { repository.rules?.set(rule.previous, for: rule.merchant) }
            onChange()
        }
        lastStep = nil
        deck.putBack(step.transactions)
    }

    private func finish(_ transactions: [BankTransaction], _ change: Step.Change) {
        deck.remove(ids: Set(transactions.map(\.id)))
        lastStep = Step(transactions: transactions, change: change)
        if case .categorised = change { onChange() }
    }

    /// False (with `error` set) when the change couldn't be saved.
    private func save(_ category: SpendCategory, for transactions: [BankTransaction]) -> Bool {
        do {
            try repository.setUserCategory(category, forTransactionIDs: transactions.map(\.id), now: now())
            return true
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't change the category"),
                                         message: error.localizedDescription, action: .none)
            return false
        }
    }
}

/// The category review: a stack of payments to go through one at a time. Swipe the top card
/// right (or tap Looks right) to confirm its category, left (or Skip) to leave it, or pick the
/// right category underneath. Every swipe has a button, so the review works with VoiceOver and
/// Switch Control.
struct ReviewQueueView: View {
    @State private var model: ReviewQueueModel
    /// How far the top card has been dragged sideways.
    @State private var dragOffset: CGFloat = 0

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var chipMinimumWidth: CGFloat = 104

    /// A drag this far sideways counts as a swipe.
    static let swipeDistance: CGFloat = 100

    init(model: ReviewQueueModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Design.Spacing.lg) {
                    if let current = model.deck.current {
                        review(current)
                    } else {
                        finished
                    }
                }
                .padding(Design.Spacing.lg)
            }
            .background(Design.Palette.screenBackground)
            .navigationTitle("Review categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("reviewDone")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        step { model.undo() }
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!model.canUndo)
                    .accessibilityIdentifier("reviewUndo")
                }
            }
            .alert(item: $model.error) { error in
                Alert(title: Text(error.title), message: Text(error.message))
            }
        }
    }

    // MARK: A payment to review

    @ViewBuilder
    private func review(_ current: BankTransaction) -> some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            Text("\(model.deck.position ?? model.deck.total) of \(model.deck.total)")
                .font(.subheadline)
                .foregroundStyle(Design.Palette.textSecondary)
                .accessibilityIdentifier("reviewProgress")
            ProgressView(value: model.deck.progress)
                .tint(Design.Palette.accent)
                .accessibilityHidden(true)
        }

        ReviewCard(transaction: current, reason: model.currentReason)
            .overlay(alignment: .top) { swipeHint }
            .offset(x: dragOffset)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragOffset) / 20))
            // Alongside the page's own scrolling, which keeps working over the card.
            .simultaneousGesture(swipe)
            .accessibilityAction(named: Text("Confirm category")) { step { model.confirm() } }
            .accessibilityAction(named: Text("Skip")) { step { model.skip() } }
            // The edge of the next card, so it reads as a stack.
            .background {
                if model.deck.next != nil {
                    RoundedRectangle(cornerRadius: Design.Radius.lg, style: .continuous)
                        .fill(Design.Palette.cardBackground)
                        .opacity(0.6)
                        .padding(.horizontal, Design.Spacing.md)
                        .offset(y: Design.Spacing.sm)
                }
            }
            .id(current.id)
            .padding(.bottom, Design.Spacing.sm)

        HStack(spacing: Design.Spacing.md) {
            Button {
                step { model.skip() }
            } label: {
                Label("Skip", systemImage: "arrow.left")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("reviewSkip")

            Button {
                step { model.confirm() }
            } label: {
                Label("Looks right", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("reviewConfirm")
        }
        .controlSize(.large)

        Text("Swipe right to confirm, left to skip.")
            .font(.caption)
            .foregroundStyle(Design.Palette.textSecondary)
            .accessibilityHidden(true)

        OnDeviceSuggestion(transaction: current) { category in
            step { model.setCategory(category) }
        }

        VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            Text("Or pick the right category")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipMinimumWidth), spacing: Design.Spacing.sm)],
                      spacing: Design.Spacing.sm) {
                ForEach(SpendCategory.allCases, id: \.self) { category in
                    Button {
                        step { model.setCategory(category) }
                    } label: {
                        ReviewCategoryChoice(category: category, isCurrent: category == current.category)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(category == current.category ? .isSelected : [])
                    .accessibilityIdentifier("reviewCategory-\(category.rawValue)")
                }
            }
            if model.canRememberMerchant {
                Toggle(isOn: $model.remembersMerchant) {
                    Text("Always use it for \(current.merchant)")
                    Text(rememberDetail)
                }
                .padding(.top, Design.Spacing.xs)
                .accessibilityIdentifier("reviewRememberMerchant")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Design.Spacing.sm)
    }

    private var rememberDetail: String {
        let others = model.deck.othersFromCurrentMerchant.count
        if others > 0 {
            return String(localized: "A new category also changes \(others) more in this review, and new payments are sorted the same way.")
        }
        return String(localized: "With a new category, new payments are sorted the same way.")
    }

    /// What letting go of the card now would do. Shown with words and a symbol, not colour alone.
    @ViewBuilder
    private var swipeHint: some View {
        if dragOffset != 0 {
            let confirms = dragOffset > 0
            Label(confirms ? "Looks right" : "Skip", systemImage: confirms ? "checkmark.circle.fill" : "arrow.left.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(confirms ? Design.Palette.positive : Design.Palette.textSecondary)
                .padding(Design.Spacing.md)
                .frame(maxWidth: .infinity, alignment: confirms ? .leading : .trailing)
                .opacity(min(1, Double(abs(dragOffset) / Self.swipeDistance)))
                .accessibilityHidden(true)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 15)
            .onChanged { value in
                // Sideways drags only, so dragging up and down still scrolls the page.
                guard dragOffset != 0 || abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = value.translation.width
            }
            .onEnded { _ in
                if dragOffset > Self.swipeDistance {
                    step { model.confirm() }
                } else if dragOffset < -Self.swipeDistance {
                    step { model.skip() }
                } else {
                    step {}
                }
            }
    }

    /// Runs one step of the review and puts the card back in the middle, animated unless
    /// Reduce Motion is on.
    private func step(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .snappy) {
            action()
            dragOffset = 0
        }
    }

    // MARK: Nothing left

    private var finished: some View {
        ContentUnavailableView {
            Label("All caught up", systemImage: "checkmark.circle")
        } description: {
            Text(model.deck.total == 0 ? "No payments need a look right now." : "Nothing left to review.")
                .accessibilityIdentifier("reviewFinished")
        } actions: {
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("reviewFinishedDone")
        }
        .padding(.top, Design.Spacing.xxl)
    }
}

/// The card on top of the stack: who was paid, how much, when, and the category to check.
private struct ReviewCard: View {
    let transaction: BankTransaction
    let reason: CategoryReviewQueue.Reason?

    @ScaledMetric(relativeTo: .title3) private var avatarSize: CGFloat = 56

    var body: some View {
        VStack(spacing: Design.Spacing.sm) {
            // Decoration: the merchant and category are written under it.
            MerchantAvatarView(merchant: transaction.merchant, category: transaction.category, diameter: avatarSize)
            Text(transaction.merchant)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(MoneyFormatting.string(minorUnits: transaction.amountMinor, currencyCode: transaction.currency))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(transaction.timestamp.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.footnote)
                .foregroundStyle(Design.Palette.textSecondary)
            Label(transaction.category.displayName, systemImage: transaction.category.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.accent)
                .padding(.horizontal, Design.Spacing.md)
                .padding(.vertical, Design.Spacing.sm)
                .background(Design.Palette.accentSoft, in: Capsule())
                .padding(.top, Design.Spacing.xs)
            Text(reason == .unsorted ? "DayLedger couldn't tell what this was for." : "Sorted automatically. Is it right?")
                .font(.footnote)
                .foregroundStyle(Design.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .designCard(padding: Design.Spacing.xl)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reviewCard")
    }
}

/// One category to pick. The payment's current one is tinted and ticked.
private struct ReviewCategoryChoice: View {
    let category: SpendCategory
    let isCurrent: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous)
        HStack(spacing: Design.Spacing.xs) {
            Image(systemName: isCurrent ? "checkmark" : category.symbolName)
            Text(category.displayName)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
        .foregroundStyle(isCurrent ? Design.Palette.accent : Design.Palette.textPrimary)
        .padding(.horizontal, Design.Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget)
        .background(isCurrent ? Design.Palette.accentSoft : Design.Palette.cardBackground, in: shape)
        .overlay(shape.strokeBorder(isCurrent ? Design.Palette.accent : Design.Palette.separator, lineWidth: Design.Size.hairline))
        .contentShape(shape)
    }
}

/// A category suggested by Apple's on-device model for the payment on top, shown only when the
/// model is available on this iPhone and it suggests something other than the current category.
/// Nothing is sent anywhere; it's a suggestion to confirm with a tap.
private struct OnDeviceSuggestion: View {
    let transaction: BankTransaction
    let onPick: (SpendCategory) -> Void
    @State private var suggestion: SpendCategory?

    var body: some View {
        // Something always on screen (an empty Group would never start the task).
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
            if let suggestion, suggestion != transaction.category {
                Button {
                    onPick(suggestion)
                } label: {
                    Label {
                        Text("Suggested on this iPhone: \(suggestion.displayName)")
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityHint(Text("Changes the category. Worked out on this iPhone; nothing is sent."))
                .accessibilityIdentifier("reviewOnDeviceSuggestion")
            }
        }
        .task(id: transaction.id) {
            suggestion = nil
            guard OnDeviceCategoriser.isAvailable else { return }
            suggestion = await OnDeviceCategoriser.suggestion(merchant: transaction.merchant,
                                                              statement: transaction.rawDescription)
        }
    }
}
