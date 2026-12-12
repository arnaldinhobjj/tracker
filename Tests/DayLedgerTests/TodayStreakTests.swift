import BankKit
import SharedModels
import XCTest
@testable import DayLedger

/// The streak card's figures on Today.
@MainActor
final class TodayStreakTests: XCTestCase {
    private func makeModel(budgets: [SpendCategory: Int]) -> (TodayViewModel, TransactionRepository) {
        let bank = MockBankService(connected: true)
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        let sync = TransactionSyncService(bank: bank, repository: repository, defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        return (TodayViewModel(repository: repository, bank: bank, sync: sync, budgets: { budgets }), repository)
    }

    func testNoStreakWithoutBudgets() async {
        let (model, _) = makeModel(budgets: [:])
        await model.refresh()
        XCTAssertNil(model.streak)
    }

    func testNoStreakWithoutTransactions() {
        let (model, _) = makeModel(budgets: [.groceries: 100_000])
        model.reloadFromCache()
        XCTAssertNil(model.streak)
    }

    func testStreakCountsFinishedDaysWithinTheAllowance() throws {
        let (model, repository) = makeModel(budgets: [.groceries: 3_000_000])
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        // One small shop nine days ago and nothing since: nine finished days, whatever the month.
        let first = try XCTUnwrap(calendar.date(byAdding: .day, value: -9, to: today)).addingTimeInterval(12 * 3_600)
        try repository.apply([BankTransaction(id: "a:1", accountID: "a", merchant: "Shop", rawDescription: "SHOP", amountMinor: 100,
                                              direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: first,
                                              hasTime: true, isPending: false)],
                             refreshedAccountIDs: [])
        model.reloadFromCache()

        let streak = try XCTUnwrap(model.streak)
        XCTAssertEqual(streak.currentDays, 9)
        XCTAssertEqual(streak.bestDays, 9)
        XCTAssertTrue(streak.isTodaySafe)
        XCTAssertEqual(streak.badges.map(\.isEarned), [true, false, false])
        XCTAssertEqual(streak.daysToNextBadge, 21)
    }
}
