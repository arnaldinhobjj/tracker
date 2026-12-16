import Foundation
@testable import SharedModels
import XCTest

final class BudgetHistoryTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ amount: Int, _ when: Date, _ category: SpendCategory = .groceries) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: amount,
                        direction: .debit, bankCategory: "PURCHASE", category: category, timestamp: when,
                        hasTime: true, isPending: false)
    }

    private func freshDefaults(_ name: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        BudgetRollover.register(defaults: defaults)
        return defaults
    }

    func testRecordingKeepsEachMonthAndOnlyTheLastTwoYears() {
        var stored: BudgetHistory.Stored = [:]
        for month in 1...12 {
            stored = BudgetHistory.recording([.groceries: month * 1_000], for: date(2025, month, 1), in: stored, calendar: calendar)
            stored = BudgetHistory.recording([.groceries: month * 2_000], for: date(2026, month, 1), in: stored, calendar: calendar)
        }
        stored = BudgetHistory.recording([.coffee: 500], for: date(2027, 1, 3), in: stored, calendar: calendar)
        XCTAssertEqual(stored.count, BudgetHistory.keptMonths)
        XCTAssertNil(stored["2025-01"], "The oldest month goes")
        XCTAssertEqual(BudgetHistory.setAmounts(for: date(2026, 3, 20), in: stored, calendar: calendar), [.groceries: 6_000])
        XCTAssertNil(BudgetHistory.setAmounts(for: date(2024, 3, 20), in: stored, calendar: calendar))
    }

    func testRolloverUsesLastMonthsOwnAmount() {
        _ = freshDefaults("BudgetHistoryTests.rollover")
        BudgetRollover.setEnabled(true, for: .groceries)
        // November's budget was £300 and £250 went: £50 carries into December, though the budget
        // is £200 now.
        BudgetHistory.record([.groceries: 30_000], for: date(2026, 11, 1), calendar: calendar)
        let transactions = [tx(25_000, date(2026, 11, 10))]
        let december = SpendingInsights.month(containing: date(2026, 12, 5), calendar: calendar)
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000], into: december, calendar: calendar,
                                             now: date(2026, 12, 5)) { start, end in
            transactions.filter { $0.timestamp >= start && $0.timestamp < end }
        }
        XCTAssertEqual(carries, [.groceries: 5_000])
        XCTAssertEqual(BudgetHistory.setAmounts(for: date(2026, 12, 1), calendar: calendar), [.groceries: 20_000],
                       "December's amounts are recorded as it's worked out")
    }

    func testWithoutHistoryTodaysAmountIsUsedAndANewBudgetCarriesNothing() {
        _ = freshDefaults("BudgetHistoryTests.fallback")
        let december = SpendingInsights.month(containing: date(2026, 12, 5), calendar: calendar)
        XCTAssertEqual(BudgetRollover.lastMonthAmounts([.groceries: 20_000], before: december, calendar: calendar), [.groceries: 20_000])
        BudgetHistory.record([.coffee: 3_000], for: date(2026, 11, 1), calendar: calendar)
        XCTAssertEqual(BudgetRollover.lastMonthAmounts([.groceries: 20_000, .coffee: 4_000], before: december, calendar: calendar),
                       [.coffee: 3_000], "Groceries had no budget in November")
    }

    func testPastMonthsAreNotRecorded() {
        _ = freshDefaults("BudgetHistoryTests.past")
        let october = SpendingInsights.month(containing: date(2026, 10, 5), calendar: calendar)
        _ = BudgetRollover.carries(budgets: [.groceries: 20_000], into: october, calendar: calendar, now: date(2026, 12, 5)) { _, _ in [] }
        XCTAssertNil(BudgetHistory.setAmounts(for: date(2026, 10, 1), calendar: calendar))
    }

    func testTheWidgetStartsANewMonthsBudgetsAtMidnight() {
        let november = SpendingInsights.month(containing: date(2026, 11, 5), calendar: calendar).start
        let budgets = WidgetSnapshot.Budgets(month: november, entries: [
            .init(category: "groceries", limitMinor: 25_000, spentMinor: 18_000, setMinor: 20_000, rollsOver: true),
            .init(category: "coffee", limitMinor: 3_000, spentMinor: 3_500, setMinor: 3_000, rollsOver: false),
            .init(category: "transport", limitMinor: 5_000, spentMinor: 1_000), // From an older snapshot.
        ])
        XCTAssertEqual(budgets.current(at: date(2026, 11, 30, 23), calendar: calendar), budgets, "Same month: unchanged")

        let firstOfDecember = calendar.startOfDay(for: date(2026, 12, 1))
        let december = budgets.current(at: firstOfDecember, calendar: calendar)
        XCTAssertEqual(december.month, firstOfDecember)
        XCTAssertEqual(december.entries.map(\.spentMinor), [0, 0, 0])
        XCTAssertEqual(december.entries.map(\.limitMinor), [22_000, 3_000, 5_000],
                       "Groceries: £200 + £20 left; coffee doesn't roll over; transport keeps its limit")

        let january = budgets.current(at: date(2027, 1, 2), calendar: calendar)
        XCTAssertEqual(january.entries.map(\.limitMinor), [20_000, 3_000, 5_000], "Two months on, nothing carries")
    }

    func testOldSnapshotsStillDecode() throws {
        let json = #"{"month":0,"entries":[{"category":"groceries","limitMinor":100,"spentMinor":20}]}"#
        let decoded = try JSONDecoder().decode(WidgetSnapshot.Budgets.self, from: Data(json.utf8))
        XCTAssertNil(decoded.entries.first?.setMinor)
        XCTAssertNil(decoded.entries.first?.rollsOver)
    }
}
