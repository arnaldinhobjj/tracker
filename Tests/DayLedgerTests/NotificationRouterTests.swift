import SharedModels
import UserNotifications
import XCTest
@testable import DayLedger

@MainActor
final class NotificationRouterTests: XCTestCase {
    private func payment(_ id: String, _ merchant: String, _ pence: Int, hoursAgo: Double, pending: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: .shopping, timestamp: Date().addingTimeInterval(-hoursAgo * 3_600),
                        hasTime: true, isPending: pending)
    }

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    func testEachNotificationLeadsToItsScreen() {
        let budgetKey = BudgetAlertPlanner.key(.eatingOut, .over, month: "2026-12")
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.budgetPrefix + budgetKey), .budgets(.eatingOut))
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.budgetPrefix + "unreadable"), .budgets(nil))

        let large = payment("1", "Currys", 60_000, hoursAgo: 1)
        let largeKey = LargePaymentAlertService.key(large)
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.largePaymentPrefix + largeKey),
                       .transaction(key: largeKey))

        XCTAssertEqual(NotificationRoute.destination(forNotificationID: RenewalReminderService.notificationID(id: "netflix|monthly")),
                       .regularPayments(paymentID: "netflix|monthly"))
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: DailySummaryService.notificationID), .today)
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: WeeklySummaryService.notificationID), .insights)
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: BankExpiryReminderService.notificationPrefix + "conn-1"),
                       .bankConnections)

        XCTAssertNil(NotificationRoute.destination(forNotificationID: "com.example.other"))
        XCTAssertNil(NotificationRoute.destination(forNotificationID: NotificationRoute.largePaymentPrefix), "No payment named")
    }

    func testDestinationsAreOnTheRightTab() {
        XCTAssertEqual(NotificationDestination.today.tab, .today)
        XCTAssertEqual(NotificationDestination.transaction(key: "k").tab, .today)
        XCTAssertEqual(NotificationDestination.insights.tab, .insights)
        XCTAssertEqual(NotificationDestination.budgets(.groceries).tab, .insights)
        XCTAssertEqual(NotificationDestination.regularPayments(paymentID: "p").tab, .insights)
        XCTAssertEqual(NotificationDestination.bankConnections.tab, .settings)
    }

    func testButtonsLeadWhereTheySayAndDismissingLeadsNowhere() {
        let budgetID = NotificationRoute.budgetPrefix + BudgetAlertPlanner.key(.groceries, .nearLimit, month: "2026-12")
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: budgetID, actionIdentifier: NotificationRoute.viewBudgetAction),
                       .budgets(.groceries))
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.largePaymentPrefix + "a|currys|60000",
                                                     actionIdentifier: NotificationRoute.changeCategoryAction),
                       .transaction(key: "a|currys|60000"))
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.renewalPrefix + "netflix|monthly",
                                                     actionIdentifier: NotificationRoute.viewRegularPaymentsAction),
                       .regularPayments(paymentID: "netflix|monthly"))
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.dailySummaryID,
                                                     actionIdentifier: NotificationRoute.viewInsightsAction), .insights)
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: NotificationRoute.weeklySummaryID,
                                                     actionIdentifier: NotificationRoute.viewInsightsAction), .insights)
        XCTAssertNil(NotificationRoute.destination(forNotificationID: budgetID, actionIdentifier: UNNotificationDismissActionIdentifier))
    }

    func testEachKindOfNotificationHasItsButton() {
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: NotificationRoute.budgetPrefix + "2026-12|coffee|over"),
                       NotificationRoute.budgetCategoryID)
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: NotificationRoute.largePaymentPrefix + "a|currys|60000"),
                       NotificationRoute.largePaymentCategoryID)
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: RenewalReminderService.notificationID(id: "netflix|monthly")),
                       NotificationRoute.renewalCategoryID)
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: DailySummaryService.notificationID),
                       NotificationRoute.summaryCategoryID)
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: WeeklySummaryService.notificationID),
                       NotificationRoute.summaryCategoryID)
        XCTAssertNil(NotificationRoute.categoryIdentifier(forNotificationID: "com.example.other"))

        let actions = Dictionary(uniqueKeysWithValues: NotificationRoute.categories.map { ($0.identifier, $0.actions) })
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(actions[NotificationRoute.budgetCategoryID]?.map(\.identifier), [NotificationRoute.viewBudgetAction])
        XCTAssertEqual(actions[NotificationRoute.budgetCategoryID]?.map(\.title), ["View budget"])
        XCTAssertEqual(actions[NotificationRoute.largePaymentCategoryID]?.map(\.identifier), [NotificationRoute.changeCategoryAction])
        XCTAssertEqual(actions[NotificationRoute.largePaymentCategoryID]?.map(\.title), ["Change category"])
        XCTAssertEqual(actions[NotificationRoute.renewalCategoryID]?.map(\.identifier), [NotificationRoute.viewRegularPaymentsAction])
        XCTAssertEqual(actions[NotificationRoute.summaryCategoryID]?.map(\.identifier), [NotificationRoute.viewInsightsAction])
        // Every button has to bring DayLedger to the front to show its screen.
        XCTAssertTrue(actions.values.joined().allSatisfy { $0.options.contains(.foreground) })
    }

    func testTheRouterAsksForTheTab() {
        let navigation = AppNavigation()
        let router = NotificationRouter(navigation: navigation)

        XCTAssertEqual(router.handle(notificationID: NotificationRoute.budgetPrefix + "2026-12|coffee|over"), .budgets(.coffee))
        XCTAssertEqual(navigation.requestedTab, .insights)

        XCTAssertEqual(router.handle(notificationID: DailySummaryService.notificationID), .today)
        XCTAssertEqual(navigation.requestedTab, .today)

        navigation.requestedTab = nil
        XCTAssertNil(router.handle(notificationID: DailySummaryService.notificationID,
                                   actionIdentifier: UNNotificationDismissActionIdentifier))
        XCTAssertNil(router.handle(notificationID: "com.example.other"))
        XCTAssertNil(navigation.requestedTab, "Nothing asked for")
    }

    func testALargePaymentAlertOpensThatPayment() throws {
        let repository = makeRepository()
        // The pending payment the alert was sent for, since settled under a new id.
        let pending = payment("p1", "Currys", 60_000, hoursAgo: 30, pending: true)
        let settled = payment("s1", "Currys", 60_000, hoursAgo: 20)
        try repository.apply([pending, settled, payment("2", "Tesco", 4_000, hoursAgo: 2)], refreshedAccountIDs: [])

        let navigation = AppNavigation()
        let router = NotificationRouter(navigation: navigation)
        var shown: [String] = []
        var changes = 0
        router.presentTransaction = { shown.append($0.id) }
        router.attach(repository: repository) { changes += 1 }

        let id = NotificationRoute.largePaymentPrefix + LargePaymentAlertService.key(pending)
        router.handle(notificationID: id, actionIdentifier: NotificationRoute.changeCategoryAction)
        XCTAssertEqual(shown, ["s1"], "The newest payment with that key")
        XCTAssertEqual(navigation.requestedTab, .today)

        // A payment DayLedger no longer has: Today, and nothing on top.
        router.handle(notificationID: NotificationRoute.largePaymentPrefix + "a|gone|99900")
        XCTAssertEqual(shown, ["s1"])
        XCTAssertEqual(changes, 0)
    }

    func testAPaymentAskedForBeforeTheDataIsReadyOpensOnceItIs() throws {
        let repository = makeRepository()
        let large = payment("1", "Currys", 60_000, hoursAgo: 1)
        try repository.apply([large], refreshedAccountIDs: [])

        let router = NotificationRouter(navigation: AppNavigation())
        var shown: [String] = []
        router.presentTransaction = { shown.append($0.id) }

        router.handle(notificationID: NotificationRoute.largePaymentPrefix + LargePaymentAlertService.key(large))
        XCTAssertTrue(shown.isEmpty)
        XCTAssertEqual(router.pendingTransactionKey, LargePaymentAlertService.key(large))

        router.attach(repository: repository) {}
        XCTAssertEqual(shown, ["1"])
        XCTAssertNil(router.pendingTransactionKey)
    }

    func testFindingThePaymentAnAlertWasAbout() {
        let old = payment("1", "Currys", 60_000, hoursAgo: 40)
        let new = payment("2", "Currys", 60_000, hoursAgo: 4)
        let other = payment("3", "Currys", 59_900, hoursAgo: 1)
        let key = LargePaymentAlertService.key(old)
        XCTAssertEqual(LargePaymentAlertService.transaction(forKey: key, in: [other, new, old])?.id, "2")
        XCTAssertNil(LargePaymentAlertService.transaction(forKey: key, in: [other]))
        XCTAssertNil(LargePaymentAlertService.transaction(forKey: key, in: []))
    }

    func testARefundIsNotThePaymentAnAlertWasAbout() {
        let bought = payment("1", "Currys", 60_000, hoursAgo: 40)
        var refund = payment("2", "Currys", 60_000, hoursAgo: 4)
        refund.direction = .credit
        let key = LargePaymentAlertService.key(bought)
        XCTAssertEqual(LargePaymentAlertService.transaction(forKey: key, in: [refund, bought])?.id, "1")
        XCTAssertNil(LargePaymentAlertService.transaction(forKey: key, in: [refund]))
    }
}
