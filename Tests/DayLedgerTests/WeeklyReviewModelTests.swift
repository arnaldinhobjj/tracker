import SharedModels
import UserNotifications
import XCTest
@testable import DayLedger

@MainActor
final class WeeklyReviewModelTests: XCTestCase {
    private let now = Date()

    /// Counts how often the review passed a change on.
    @MainActor
    private final class Counter {
        var value = 0
    }

    private func payment(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory = .other,
                         daysAgo: Double = 1) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: now.addingTimeInterval(-daysAgo * 86_400),
                        hasTime: true, isPending: false)
    }

    private func makeRepository(_ transactions: [BankTransaction]) throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply(transactions, refreshedAccountIDs: [])
        return repository
    }

    // MARK: Opening it

    func testOnlyATapOnTheWeeklySummaryItselfOpensTheReview() {
        let weekly = WeeklySummaryService.notificationID
        XCTAssertTrue(WeeklyReviewLauncher.opensReview(notificationID: weekly, actionIdentifier: UNNotificationDefaultActionIdentifier))
        XCTAssertFalse(WeeklyReviewLauncher.opensReview(notificationID: weekly, actionIdentifier: NotificationRoute.viewInsightsAction),
                       "The View insights button goes to Insights only")
        XCTAssertFalse(WeeklyReviewLauncher.opensReview(notificationID: weekly, actionIdentifier: UNNotificationDismissActionIdentifier))
        XCTAssertFalse(WeeklyReviewLauncher.opensReview(notificationID: DailySummaryService.notificationID,
                                                        actionIdentifier: UNNotificationDefaultActionIdentifier))
    }

    func testTheTapStillLeadsToInsightsUnderneath() {
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: WeeklySummaryService.notificationID), .insights)
    }

    func testTheLauncherKeepsTheRequestUntilItIsTaken() {
        let launcher = WeeklyReviewLauncher(arguments: [])
        XCTAssertFalse(launcher.isRequested)
        XCTAssertFalse(launcher.handle(notificationID: DailySummaryService.notificationID))
        XCTAssertFalse(launcher.isRequested)
        XCTAssertTrue(launcher.handle(notificationID: WeeklySummaryService.notificationID))
        XCTAssertTrue(launcher.isRequested)
    }

    func testTheUITestArgumentAsksForTheReviewAtLaunch() {
        XCTAssertTrue(WeeklyReviewLauncher(arguments: ["DayLedger", WeeklyReviewLauncher.uiTestArgument]).isRequested)
    }

    // MARK: The review

    func testItListsTheWeeksPaymentsInOtherAndSortingOneKeepsItListed() throws {
        let repository = try makeRepository([
            payment("1", "Mystery Ltd", 4_000),
            payment("2", "Corner Shop", 900),
            payment("3", "Tesco", 2_000, .groceries),
            payment("old", "Long Ago Ltd", 9_000, daysAgo: 20),
        ])
        let changes = Counter()
        let model = WeeklyReviewModel(repository: repository, budgets: { [:] }, goals: { [] }, now: now) { changes.value += 1 }
        XCTAssertEqual(model.payments.map(\.id), ["1", "2"])
        XCTAssertEqual(model.paymentsLeftInOther, 2)
        XCTAssertEqual(model.paymentsNotListed, 0)

        model.setCategory(.shopping, for: model.payments[0])
        XCTAssertEqual(model.payments.map(\.id), ["1", "2"], "A sorted payment stays, so a slip can be put right")
        XCTAssertEqual(model.payments[0].category, .shopping)
        XCTAssertEqual(model.paymentsLeftInOther, 1)
        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .shopping)
        XCTAssertEqual(changes.value, 0, "Passed on when the review closes")

        model.close()
        model.close()
        XCTAssertEqual(changes.value, 1)
    }

    func testClosingWithoutAChangePassesNothingOn() throws {
        let changes = Counter()
        let model = WeeklyReviewModel(repository: try makeRepository([payment("1", "Mystery Ltd", 4_000)]),
                                      budgets: { [:] }, goals: { [] }, now: now) { changes.value += 1 }
        model.skip()
        model.close()
        XCTAssertEqual(changes.value, 0)
    }

    func testSortingAPaymentCanBringABudgetOntoTheList() throws {
        // Same day as now, so it is in this month whatever today's date is.
        let repository = try makeRepository([payment("1", "Mystery Ltd", 9_000, daysAgo: 0)])
        let model = WeeklyReviewModel(repository: repository, budgets: { [.shopping: 10_000] }, goals: { [] }, now: now)
        XCTAssertTrue(model.budgets.isEmpty)
        XCTAssertEqual(model.budgetCount, 1)

        model.setCategory(.shopping, for: model.payments[0])
        XCTAssertEqual(model.budgets.map(\.category), [.shopping])
        XCTAssertEqual(model.budgets.first?.level, .nearLimit)
    }

    func testGoalsAreListedAndEveryStepCanBeSkipped() throws {
        let goals = [SavingsGoal(id: "g", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)]
        let model = WeeklyReviewModel(repository: try makeRepository([]), budgets: { [:] }, goals: { goals }, now: now)
        XCTAssertEqual(model.goals, goals)
        XCTAssertEqual(model.progress.step, .otherPayments)

        model.skip()
        XCTAssertEqual(model.progress.step, .budgets)
        model.back()
        XCTAssertEqual(model.progress.step, .otherPayments)
        model.next()
        model.skip()
        XCTAssertEqual(model.progress.step, .goals)
        model.skip()
        XCTAssertTrue(model.progress.isFinished)
        XCTAssertEqual(model.progress.skipped, [.budgets, .goals])
    }
}
