import XCTest
import SharedModels

final class WidgetPanelsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: direction,
                        bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true, isPending: false)
    }

    private func snapshot(now: Date, transactions: [BankTransaction] = []) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot.make(from: transactions, now: now, calendar: calendar,
                                           hasBankConnection: true, needsReconnect: false)
        snapshot.budgets = WidgetSnapshot.Budgets(month: date(3, 1, 0), entries: [
            .init(category: SpendCategory.groceries.rawValue, limitMinor: 20_000, spentMinor: 10_000),
            .init(category: SpendCategory.eatingOut.rawValue, limitMinor: 10_000, spentMinor: 12_000),
            .init(category: SpendCategory.coffee.rawValue, limitMinor: 4_000, spentMinor: 3_600),
        ])
        snapshot.monthTotal = WidgetSnapshot.MonthTotal(month: date(3, 1, 0), spentMinor: 30_000, byCategory: [
            SpendCategory.groceries.rawValue: 10_000,
            SpendCategory.eatingOut.rawValue: 12_000,
            SpendCategory.coffee.rawValue: 3_600,
            SpendCategory.shopping.rawValue: 4_400,
        ])
        return snapshot
    }

    func testSnapshotKeepsTodaysSpendingPerCategory() {
        let now = date(3, 6)
        let made = WidgetSnapshot.make(from: [
            tx("1", 500, date(3, 6, 9), .coffee), tx("2", 300, date(3, 6, 10), .coffee),
            tx("3", 2_000, date(3, 6, 11), .groceries), tx("4", 200, date(3, 6, 11), .groceries, direction: .credit),
            tx("old", 9_999, date(3, 5, 9), .shopping),
        ], now: now, calendar: calendar, hasBankConnection: true, needsReconnect: false)
        XCTAssertEqual(made.todayByCategory, [SpendCategory.coffee.rawValue: 800, SpendCategory.groceries.rawValue: 1_800])
        XCTAssertEqual(made.displayed(at: date(3, 7, 0), calendar: calendar).todayByCategory, [:], "A new day starts empty")
    }

    func testOlderSnapshotsWithoutPerCategoryTotalsStillLoad() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(WidgetSnapshot.largePlaceholder)) as? [String: Any])
        json["todayByCategory"] = nil
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.todayByCategory)
        XCTAssertEqual(decoded.categoryFigures(for: .groceries, at: decoded.day).todayMinor, 0)
    }

    func testBudgetsAreListedClosestToTheirLimitFirst() {
        let budgets = snapshot(now: date(3, 6)).displayedBudgets(at: date(3, 6), calendar: calendar)
        XCTAssertEqual(budgets.map(\.category), [.eatingOut, .coffee, .groceries])
        XCTAssertEqual(budgets.first?.level, .over)
    }

    func testBudgetsStartAgainInANewMonth() {
        let budgets = snapshot(now: date(3, 31)).displayedBudgets(at: date(4, 1, 0), calendar: calendar)
        XCTAssertEqual(budgets.map(\.spentMinor), [0, 0, 0])
        XCTAssertEqual(Set(budgets.map(\.limitMinor)), [20_000, 10_000, 4_000], "The limits carry over")
    }

    func testNoBudgetsShowsNone() {
        var plain = snapshot(now: date(3, 6))
        plain.budgets = nil
        XCTAssertTrue(plain.displayedBudgets(at: date(3, 6), calendar: calendar).isEmpty)
    }

    func testUpcomingPaymentsDropOnceTheirDayHasPassed() {
        var snap = snapshot(now: date(3, 6))
        snap.upcoming = [
            .init(merchant: "Spotify", amountMinor: 1_199, date: date(3, 9, 0)),
            .init(merchant: "Netflix", amountMinor: 1_099, date: date(3, 7, 0)),
            .init(merchant: "Gym", amountMinor: 2_499, date: date(3, 6, 0)),
        ]
        XCTAssertEqual(snap.displayedUpcoming(at: date(3, 6, 18), calendar: calendar).map(\.merchant),
                       ["Gym", "Netflix", "Spotify"], "Soonest first, and today's still shows")
        XCTAssertEqual(snap.displayedUpcoming(at: date(3, 8, 0), calendar: calendar).map(\.merchant), ["Spotify"])
        snap.upcoming = nil
        XCTAssertTrue(snap.displayedUpcoming(at: date(3, 6), calendar: calendar).isEmpty)
    }

    func testCategoryFiguresCombineTodayMonthAndBudget() {
        let now = date(3, 6)
        let snap = snapshot(now: now, transactions: [tx("1", 450, date(3, 6, 9), .coffee)])
        let coffee = snap.categoryFigures(for: .coffee, at: now, calendar: calendar)
        XCTAssertEqual(coffee.todayMinor, 450)
        XCTAssertEqual(coffee.monthMinor, 3_600)
        XCTAssertEqual(coffee.budget?.remainingMinor, 400)

        let shopping = snap.categoryFigures(for: .shopping, at: now, calendar: calendar)
        XCTAssertEqual(shopping, CategoryFigures(category: .shopping, todayMinor: 0, monthMinor: 4_400, budget: nil))
    }

    func testCategoryFiguresAfterMidnightAndInANewMonth() {
        let snap = snapshot(now: date(3, 31), transactions: [tx("1", 450, date(3, 31, 9), .coffee)])
        let tomorrow = snap.categoryFigures(for: .coffee, at: date(4, 1, 0), calendar: calendar)
        XCTAssertEqual(tomorrow.todayMinor, 0)
        XCTAssertEqual(tomorrow.monthMinor, 0, "A new month starts at nothing spent")
        XCTAssertEqual(tomorrow.budget?.spentMinor, 0)
        XCTAssertEqual(tomorrow.budget?.limitMinor, 4_000)
    }

    func testRefundsEarlierInTheMonthCanLeaveTheMonthBelowToday() {
        let now = date(3, 6)
        var snap = snapshot(now: now, transactions: [tx("1", 10_000, date(3, 6, 9), .shopping)])
        // An £80 refund earlier in the month, then £100 today: £20 net for the month.
        snap.monthTotal?.byCategory?[SpendCategory.shopping.rawValue] = 2_000
        let shopping = snap.categoryFigures(for: .shopping, at: now, calendar: calendar)
        XCTAssertEqual(shopping.todayMinor, 10_000)
        XCTAssertEqual(shopping.monthMinor, 2_000)
    }

    func testTodayStandsInForTheMonthWhenThereIsNoMonthData() {
        let now = date(3, 6)
        var snap = snapshot(now: now, transactions: [tx("1", 450, date(3, 6, 9), .shopping)])
        snap.monthTotal = nil
        XCTAssertEqual(snap.categoryFigures(for: .shopping, at: now, calendar: calendar).monthMinor, 450)
    }

    func testCategoryFiguresFallBackToTheBudgetWithoutPerCategoryMonthTotals() {
        var snap = snapshot(now: date(3, 6))
        snap.monthTotal = WidgetSnapshot.MonthTotal(month: date(3, 1, 0), spentMinor: 30_000)
        XCTAssertEqual(snap.categoryFigures(for: .groceries, at: date(3, 6), calendar: calendar).monthMinor, 10_000)
    }

    func testCategoryChoicesAreSpendingCategoriesOnly() {
        let choices = WidgetSnapshot.categoryWidgetChoices
        XCTAssertFalse(choices.contains(.income))
        XCTAssertFalse(choices.contains(.transfer))
        XCTAssertTrue(choices.contains(.groceries))
    }

    func testLargePlaceholderHasEverySection() {
        let placeholder = WidgetSnapshot.largePlaceholder
        XCTAssertEqual(placeholder.displayedBudgets(at: Date()).count, 3)
        XCTAssertEqual(placeholder.displayedUpcoming(at: Date()).count, 3)
        XCTAssertGreaterThan(placeholder.categoryFigures(for: .groceries, at: Date()).todayMinor, 0)
    }
}
