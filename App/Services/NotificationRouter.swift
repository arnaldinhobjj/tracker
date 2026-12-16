import SharedModels
import SwiftUI
import UIKit
import UserNotifications

/// Where a tapped notification, or one of its buttons, leads.
enum NotificationDestination: Equatable, Sendable {
    case today
    case insights
    /// Budgets, which are on Insights. The category the alert was about, when it's still known.
    case budgets(SpendCategory?)
    /// The payment a large-payment alert or refund reminder was about (`LargePaymentAlertService.key`).
    case transaction(key: String)
    /// Regular payments, which are on Insights. The payment the reminder was about.
    case regularPayments(paymentID: String)
    /// Settings, where the bank connections are listed with the days left on each and Renew.
    case bankConnections

    /// The tab the destination is on.
    var tab: RootView.Tab {
        switch self {
        case .today, .transaction: return .today
        case .insights, .budgets, .regularPayments: return .insights
        case .bankConnections: return .settings
        }
    }
}

/// Which notification leads where, and the buttons each kind carries. Worked out from the
/// notification's identifier, so nothing extra is stored in the notification itself.
enum NotificationRoute {
    static let dailySummaryID = "app.dayledger.daily-summary"
    static let weeklySummaryID = "app.dayledger.weekly-summary"
    static let budgetPrefix = "app.dayledger.budget."
    static let largePaymentPrefix = "app.dayledger.large."
    static let renewalPrefix = "app.dayledger.renewal."

    static let budgetCategoryID = "app.dayledger.category.budget"
    static let largePaymentCategoryID = "app.dayledger.category.large-payment"
    static let renewalCategoryID = "app.dayledger.category.renewal"
    static let summaryCategoryID = "app.dayledger.category.summary"

    static let viewBudgetAction = "app.dayledger.action.view-budget"
    static let changeCategoryAction = "app.dayledger.action.change-category"
    static let viewRegularPaymentsAction = "app.dayledger.action.view-regular-payments"
    static let viewInsightsAction = "app.dayledger.action.view-insights"

    /// Where tapping the notification with this identifier (or the button `actionIdentifier`)
    /// leads. Nil when it was dismissed, or isn't one of DayLedger's.
    static func destination(forNotificationID id: String,
                            actionIdentifier: String = UNNotificationDefaultActionIdentifier) -> NotificationDestination? {
        guard actionIdentifier != UNNotificationDismissActionIdentifier else { return nil }
        if id == dailySummaryID {
            return actionIdentifier == viewInsightsAction ? .insights : .today
        }
        if id == weeklySummaryID { return .insights }
        if let key = suffix(of: id, after: budgetPrefix) { return .budgets(budgetCategory(fromKey: key)) }
        if let key = suffix(of: id, after: largePaymentPrefix) { return .transaction(key: key) }
        if let key = RefundTrackerService.paymentKey(fromNotificationID: id) { return .transaction(key: key) }
        if let paymentID = suffix(of: id, after: renewalPrefix) { return .regularPayments(paymentID: paymentID) }
        if id.hasPrefix(BankExpiryReminderService.notificationPrefix) { return .bankConnections }
        if id.hasPrefix(LowBalanceAlertService.notificationPrefix) { return .insights }
        if let paymentID = SubscriptionChangeAlertService.paymentID(fromNotificationID: id) { return .regularPayments(paymentID: paymentID) }
        return nil
    }

    /// The set of buttons the notification with this identifier carries.
    static func categoryIdentifier(forNotificationID id: String) -> String? {
        if id == dailySummaryID || id == weeklySummaryID { return summaryCategoryID }
        if id.hasPrefix(budgetPrefix) { return budgetCategoryID }
        if id.hasPrefix(largePaymentPrefix) { return largePaymentCategoryID }
        if id.hasPrefix(renewalPrefix) { return renewalCategoryID }
        return nil
    }

    /// The category in a budget alert's record ("2024-07|eatingOut|over").
    static func budgetCategory(fromKey key: String) -> SpendCategory? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        return SpendCategory(rawValue: String(parts[1]))
    }

    /// Each kind of notification's buttons. All of them open DayLedger.
    static var categories: Set<UNNotificationCategory> {
        func category(_ id: String, _ action: String, _ title: String) -> UNNotificationCategory {
            UNNotificationCategory(identifier: id,
                                   actions: [UNNotificationAction(identifier: action, title: title, options: [.foreground])],
                                   intentIdentifiers: [])
        }
        return [
            category(budgetCategoryID, viewBudgetAction, String(localized: "View budget")),
            category(largePaymentCategoryID, changeCategoryAction, String(localized: "Change category")),
            category(renewalCategoryID, viewRegularPaymentsAction, String(localized: "View regular payments")),
            category(summaryCategoryID, viewInsightsAction, String(localized: "View insights")),
        ]
    }

    private static func suffix(of id: String, after prefix: String) -> String? {
        guard id.hasPrefix(prefix), id.count > prefix.count else { return nil }
        return String(id.dropFirst(prefix.count))
    }
}

/// Opens the screen a tapped notification, widget row or search result is about: the tab through
/// `AppNavigation`, and, for a large payment or a transaction on the widget, that transaction's
/// page (where its category is changed) on top. A budget alert, a renewal reminder and a search
/// result lead to one exact item, which goes through `ItemLinkCenter`.
@MainActor
final class NotificationRouter {
    static let shared = NotificationRouter()

    /// How far back the payment an alert was about is looked for (an alert can be tapped days later,
    /// and a refund reminder comes 14 days after an older payment was marked).
    static let transactionSearchDays = 120

    private let navigation: AppNavigation
    private let items: ItemLinkCenter
    private var repository: TransactionRepository?
    private var onTransactionChanged: @MainActor () -> Void = {}
    /// A payment asked for before the app's data was ready.
    private(set) var pendingTransactionKey: String?
    /// A transaction a link asked for (by its id) before the app's data was ready.
    private(set) var pendingTransactionID: String?
    /// The page this router put on screen, so the next one replaces it instead of piling on top.
    private weak var presentedSheet: UIViewController?
    /// Shows a payment's page. Nil: present it over whatever is on screen.
    var presentTransaction: (@MainActor (BankTransaction) -> Void)?

    init(navigation: AppNavigation? = nil, items: ItemLinkCenter? = nil) {
        self.navigation = navigation ?? .shared
        self.items = items ?? .shared
    }

    /// Gives the router the app's data. `onTransactionChanged` runs after a payment opened from a
    /// notification is edited.
    func attach(repository: TransactionRepository, now: Date = Date(), onTransactionChanged: @escaping @MainActor () -> Void) {
        self.repository = repository
        self.onTransactionChanged = onTransactionChanged
        if let key = pendingTransactionKey {
            pendingTransactionKey = nil
            if let transaction = transaction(forKey: key, now: now) { show(transaction) }
        }
        if let id = pendingTransactionID {
            pendingTransactionID = nil
            if let transaction = repository.transaction(id: id) { show(transaction) }
        }
    }

    /// Goes where a link into the app leads: the widget opens `dayledger://today`, and each of its
    /// rows `dayledger://today?transaction=<id>`. Returns where that is (nil: not one of these
    /// links, so nothing happened). A transaction DayLedger no longer has leads to Today.
    @discardableResult
    func handle(url: URL) -> TransactionLink.Target? {
        guard let target = TransactionLink.target(for: url) else { return nil }
        navigation.requestedTab = .today
        items.close()
        if case .transaction(let id) = target {
            // A newer tap replaces an older one that is still waiting.
            pendingTransactionKey = nil
            pendingTransactionID = nil
            if let repository {
                if let transaction = repository.transaction(id: id) {
                    show(transaction)
                } else {
                    dismissPresentedTransaction()
                }
            } else {
                pendingTransactionID = id
            }
        } else {
            dismissPresentedTransaction()
        }
        return target
    }

    /// Goes where the notification leads. Returns where that is (nil: nowhere).
    @discardableResult
    func handle(notificationID: String, actionIdentifier: String = UNNotificationDefaultActionIdentifier,
                now: Date = Date()) -> NotificationDestination? {
        guard let destination = NotificationRoute.destination(forNotificationID: notificationID,
                                                              actionIdentifier: actionIdentifier) else { return nil }
        navigation.requestedTab = destination.tab
        // A page an earlier search result or alert opened would cover the new destination.
        items.close()
        if case .transaction(let key) = destination {
            if repository == nil {
                pendingTransactionKey = key
                pendingTransactionID = nil
            } else if let transaction = transaction(forKey: key, now: now) {
                show(transaction)
            }
        }
        // The budget or regular payment itself, not only the tab it is on.
        switch destination {
        case .budgets(let category?): open(.budget(category))
        case .regularPayments(let paymentID): open(.regularPayment(id: paymentID))
        default: break
        }
        return destination
    }

    /// Goes where a result in iPhone search leads: a merchant's or a category's spending, or a
    /// regular payment on its page. `identifier` is the result's (`ItemLink.identifier`).
    /// Returns where that is (nil: not one of DayLedger's results, so nothing happened).
    @discardableResult
    func handle(searchItemIdentifier identifier: String) -> ItemLink? {
        guard let link = ItemLink(identifier: identifier) else { return nil }
        open(link)
        return link
    }

    /// Shows the item's page, on its tab, in place of a transaction an earlier tap opened.
    private func open(_ link: ItemLink) {
        if let tab = link.tab { navigation.requestedTab = tab }
        pendingTransactionKey = nil
        pendingTransactionID = nil
        dismissPresentedTransaction()
        items.open(link)
    }

    /// The payment a large-payment alert was about, if DayLedger still has it.
    func transaction(forKey key: String, now: Date = Date()) -> BankTransaction? {
        guard let repository else { return nil }
        let start = now.addingTimeInterval(-Double(Self.transactionSearchDays) * 86_400)
        return LargePaymentAlertService.transaction(forKey: key,
                                                    in: repository.transactions(from: start, to: now.addingTimeInterval(86_400)))
    }

    /// Closes the page an earlier tap opened, so a link to Today shows Today and not an
    /// unrelated transaction on top of it.
    /// Closes a payment's page this router presented (a widget row or a notification opened it),
    /// then runs `then` once it has gone, so a sheet can be shown in its place. Runs `then`
    /// straight away when no such page is open.
    func closePresentedTransaction(then: @escaping @MainActor () -> Void) {
        guard let earlier = presentedSheet, earlier.presentingViewController != nil else {
            then()
            return
        }
        presentedSheet = nil
        earlier.dismiss(animated: true) {
            MainActor.assumeIsolated { then() }
        }
    }

    private func dismissPresentedTransaction() {
        guard let earlier = presentedSheet, earlier.presentingViewController != nil else { return }
        presentedSheet = nil
        earlier.dismiss(animated: true)
    }

    private func show(_ transaction: BankTransaction) {
        if let presentTransaction {
            presentTransaction(transaction)
        } else {
            present(transaction, attempt: 0)
        }
    }

    /// Presents the payment's page as a sheet. Right after a tap the app may still be coming to
    /// the foreground, so it tries again for a few seconds.
    private func present(_ transaction: BankTransaction, attempt: Int) {
        guard let repository else { return }
        // A transaction's page from an earlier tap: close it first.
        if let earlier = presentedSheet, earlier.presentingViewController != nil {
            presentedSheet = nil
            earlier.dismiss(animated: false) { [weak self] in
                self?.present(transaction, attempt: attempt)
            }
            return
        }
        guard let top = Self.topViewController() else {
            guard attempt < 20 else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                self?.present(transaction, attempt: attempt + 1)
            }
            return
        }
        let model = TransactionDetailModel(transaction: transaction, repository: repository) { [weak self] in
            self?.onTransactionChanged()
        }
        let sheet = UIHostingController(rootView: NotificationTransactionSheet(model: model))
        presentedSheet = sheet
        top.present(sheet, animated: true)
    }

    /// The controller on top in the app's own window (not the lock cover's, which is above it).
    private static func topViewController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .filter { !$0.isHidden && $0.rootViewController != nil }
        guard let window = windows.min(by: { $0.windowLevel.rawValue < $1.windowLevel.rawValue }),
              var top = window.rootViewController, top.viewIfLoaded?.window != nil else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// A transaction's page opened from a notification or the widget, with a way to close it.
private struct NotificationTransactionSheet: View {
    let model: TransactionDetailModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TransactionDetailView(model: model)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}
