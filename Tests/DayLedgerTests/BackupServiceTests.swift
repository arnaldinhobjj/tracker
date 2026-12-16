import BankKit
import SecureStore
import SharedModels
import XCTest
@testable import DayLedger

/// Settings → Backup: a backup from one iPhone restores onto an empty one, and restoring it again
/// adds nothing twice.
@MainActor
final class BackupServiceTests: XCTestCase {
    private func makeEnvironment() -> AppEnvironment {
        AppEnvironment(
            configuration: AppConfiguration.fromBundle(),
            modelContainer: PersistenceController.makeContainer(appGroupID: "", inMemory: true),
            defaults: UserDefaults(suiteName: "backup.\(UUID().uuidString)")!,
            secureStore: InMemorySecureStore(),
            bankService: MockBankService(connected: true),
            isUITesting: true
        )
    }

    func testABackupRestoresOntoAnotherDeviceAndOnlyOnce() throws {
        let source = makeEnvironment()
        let transactions = MockBankService.sampleTransactions(for: Date())
        try source.transactionRepository.apply(transactions, refreshedAccountIDs: ["mock-current"])
        let first = try XCTUnwrap(transactions.first)
        try source.transactionRepository.setNote("Team lunch", excludedFromSpending: true, forTransactionID: first.id)
        try source.cloudSync.goals.save(SavingsGoal(id: "goal-1", name: "Holiday", targetMinor: 100_000))
        source.settings.categoryBudgets = [.groceries: 30_000]
        source.settings.merchantCategoryRules = [MerchantCategoryRule(merchant: "Pure Gym", category: .health)]

        let file = try BackupService(environment: source).makeBackup(now: Date()).encoded()
        let backup = try LocalBackup.decoded(from: file)

        let target = makeEnvironment()
        let report = try BackupService(environment: target).restore(backup)
        XCTAssertEqual(report.payments, transactions.count)
        XCTAssertEqual(report.goals, 1)
        XCTAssertEqual(report.budgets, 1)
        XCTAssertEqual(report.rules, 1)
        XCTAssertEqual(target.transactionRepository.allStored().count, transactions.count)
        let restored = try XCTUnwrap(target.transactionRepository.transaction(id: first.id))
        XCTAssertEqual(restored.note, "Team lunch")
        XCTAssertTrue(restored.isExcludedFromSpending)
        XCTAssertEqual(target.settings.categoryBudgets[.groceries], 30_000)
        XCTAssertEqual(target.cloudSync.goals.goals().map(\.name), ["Holiday"])

        let again = try BackupService(environment: target).restore(backup)
        XCTAssertEqual(again, BackupService.Report())
        XCTAssertEqual(target.transactionRepository.allStored().count, transactions.count)
        XCTAssertEqual(target.settings.merchantCategoryRules.count, 1)
    }
}
