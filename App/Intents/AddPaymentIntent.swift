import AppIntents
import Foundation
import SharedModels

/// "Add a payment": records a cash payment (or one on a card DayLedger isn't linked to) from Siri,
/// Shortcuts or Spotlight, without opening the app. It is saved exactly like one added with
/// Today's + button (`TransactionRepository.saveManualPayment`), so it counts in spending, budgets
/// and the widgets, and syncs to the user's other devices.
struct AddPaymentIntent: AppIntent {
    static var title: LocalizedStringResource { "Add a payment" }
    static var description: IntentDescription {
        IntentDescription("Adds a cash payment, or one on a card DayLedger isn't linked to, to today's spending.")
    }

    @Parameter(title: "Amount", description: "How much you paid, in pounds.",
               requestValueDialog: "How much did you pay?")
    var amount: Double

    @Parameter(title: "Merchant", description: "Where you paid.",
               requestValueDialog: "Where did you pay?")
    var merchant: String

    @Parameter(title: "Category", description: "Leave empty for Other.")
    var category: BudgetCategoryOption?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) at \(\.$merchant)") {
            \.$category
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let service = ManualPaymentIntents.current else {
            return .result(dialog: "\(AddPaymentOutcome.notReady.text)")
        }
        let outcome = service.add(amount: amount, merchant: merchant, category: category?.spendCategory)
        return .result(dialog: "\(outcome.text)")
    }
}

/// What came of adding a payment from Siri or Shortcuts, and what Siri says about it.
enum AddPaymentOutcome: Equatable {
    case added(BankTransaction)
    /// No bank is connected. Today's + button only shows with one, so this asks for one too.
    case noBank
    /// Zero, negative or more than DayLedger takes.
    case invalidAmount
    case noMerchant
    /// The store refused the save.
    case failed
    /// The app hasn't set itself up yet (it shouldn't happen: the system launches the app first).
    case notReady

    var text: String {
        switch self {
        case .added(let payment):
            let amount = MoneyFormatting.string(minorUnits: payment.amountMinor, currencyCode: payment.currency)
            return String(localized: "Added \(amount) at \(payment.merchant) to \(payment.category.displayName).")
        case .noBank:
            return String(localized: "Connect a bank in DayLedger first, then you can add payments by hand.")
        case .invalidAmount:
            return String(localized: "That amount doesn't look right. Try an amount in pounds, like 4.50.")
        case .noMerchant:
            return String(localized: "Say where you paid, like Corner shop.")
        case .failed:
            return String(localized: "DayLedger couldn't save that payment. Try adding it in the app.")
        case .notReady:
            return String(localized: "Open DayLedger once, then try again.")
        }
    }
}

/// Saves payments asked for by `AddPaymentIntent`, and decides where the Control Centre's
/// "Add payment" control leads. Set up with the app's environment (`start(in:)`).
@MainActor
final class ManualPaymentIntents {
    static var current: ManualPaymentIntents?

    private let repository: TransactionRepository
    private let hasBankConnection: () -> Bool
    private let onChange: () -> Void

    init(repository: TransactionRepository, hasBankConnection: @escaping () -> Bool, onChange: @escaping () -> Void) {
        self.repository = repository
        self.hasBankConnection = hasBankConnection
        self.onChange = onChange
    }

    static func start(in environment: AppEnvironment) {
        let bank = environment.bankService
        let coordinator = environment.coordinator
        current = ManualPaymentIntents(
            repository: environment.transactionRepository,
            hasBankConnection: { !bank.connections().isEmpty },
            onChange: {
                // Today and Insights reload (as after the weekly review), then the widget,
                // calendar and cloud copy update: the same as a payment added from Today.
                WeeklyReviewLauncher.shared.noteSavedChanges()
                coordinator.schedule([.widget, .calendar, .cloud])
            }
        )
    }

    /// Whether the Add payment sheet can be offered (Today shows its + under the same rule).
    var canAddPayments: Bool { hasBankConnection() }

    /// Saves a payment of `amount` pounds at `merchant`, dated now.
    func add(amount: Double, merchant: String, category: SpendCategory?, now: Date = Date(),
             newID: () -> String = ManualPayment.makeID) -> AddPaymentOutcome {
        guard hasBankConnection() else { return .noBank }
        guard amount.isFinite, amount > 0, amount <= Double(GoalAmount.maximumMinor) / 100 else { return .invalidAmount }
        let chosen = category.flatMap { ManualPaymentDraft.categories.contains($0) ? $0 : nil } ?? .other
        var draft = ManualPaymentDraft(date: now, category: chosen)
        draft.amountText = GoalAmount.typedText(forMinorUnits: MoneyFormatting.minorUnits(fromMajor: amount))
        draft.merchant = merchant
        guard draft.amountMinor != nil else { return .invalidAmount }
        guard !draft.trimmedMerchant.isEmpty else { return .noMerchant }
        guard let payment = draft.transaction(newID: newID) else { return .invalidAmount }
        do {
            try repository.saveManualPayment(payment, now: now)
        } catch {
            return .failed
        }
        onChange()
        return .added(payment)
    }
}

/// The app's half of `OpenAddPaymentIntent` (Widget/OpenAddPaymentIntent.swift, compiled into the
/// app too): Today with the Add payment sheet over it, or just Today when no bank is connected
/// (Today then offers to connect one).
@MainActor
enum AddPaymentRoute {
    static func open(center: QuickActionCenter? = nil) {
        guard ManualPaymentIntents.current?.canAddPayments == true else {
            NotificationRouter.shared.handle(url: TransactionLink.todayURL)
            return
        }
        (center ?? .shared).request(sheet: .addPayment)
    }
}
