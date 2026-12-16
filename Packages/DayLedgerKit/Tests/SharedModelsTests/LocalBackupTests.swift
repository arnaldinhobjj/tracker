import Foundation
@testable import SharedModels
import XCTest

final class LocalBackupTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_797_336_000)

    private func payment(_ id: String, account: String = "acc", category: SpendCategory = .groceries,
                         userCategory: SpendCategory? = nil, note: String? = nil) -> BankTransaction {
        BankTransaction(id: "\(account):\(id)", accountID: account, merchant: "Tesco", rawDescription: "TESCO 1234",
                        amountMinor: 1_250, direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: date, hasTime: true, isPending: false, userCategory: userCategory, note: note)
    }

    private func sample() -> LocalBackup {
        let split = TransactionSplit(parts: [.init(amountMinor: 1_000, category: .groceries), .init(amountMinor: 250, category: .home)])
        return LocalBackup(
            createdAt: date,
            payments: [.init(payment("1", userCategory: .eatingOut, note: "lunch"), split: split),
                       .init(payment("2", account: "manual"))],
            budgets: ["groceries": 30_000],
            goals: [SavingsGoal(id: "g1", name: "Holiday", targetMinor: 100_000, savedMinor: 5_000)],
            rules: [.init(merchant: "Pure Gym", categoryRaw: "health")],
            categories: [CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)],
            merchantRenames: ["amzn mktp": "Amazon"])
    }

    func testRoundTrip() throws {
        let backup = sample()
        let read = try LocalBackup.decoded(from: backup.encoded())
        XCTAssertEqual(read, backup)
        XCTAssertEqual(read.payments[0].transaction.note, "lunch")
        XCTAssertEqual(read.payments[0].split?.parts.count, 2)
        XCTAssertEqual(read.contents.payments, 2)
        XCTAssertEqual(read.contents.manualPayments, 1)
        XCTAssertEqual(read.contents.goals, 1)
    }

    func testOtherFilesAndNewerVersionsAreRefused() throws {
        XCTAssertThrowsError(try LocalBackup.decoded(from: Data("{\"hello\": 1}".utf8))) {
            XCTAssertEqual($0 as? LocalBackup.ReadError, .notABackup)
        }
        var newer = sample()
        newer.version = LocalBackup.currentVersion + 1
        XCTAssertThrowsError(try LocalBackup.decoded(from: newer.encoded())) {
            XCTAssertEqual($0 as? LocalBackup.ReadError, .newerVersion)
        }
    }

    func testRestoringOntoAnEmptyDeviceAddsEverything() {
        let plan = sample().plan(against: .init())
        XCTAssertEqual(plan.newPayments.count, 2)
        XCTAssertTrue(plan.paymentsWithEdits.isEmpty)
        XCTAssertEqual(plan.budgets, ["groceries": 30_000])
        XCTAssertEqual(plan.goals.map(\.id), ["g1"])
        XCTAssertEqual(plan.rules.map(\.merchant), ["Pure Gym"])
        XCTAssertEqual(plan.categories.map(\.id), ["custom-pets"])
        XCTAssertTrue(plan.addsCategories)
        XCTAssertEqual(plan.merchantRenames, ["amzn mktp": "Amazon"])
    }

    func testRestoringTwiceAddsNothingNew() {
        let backup = sample()
        let existing = LocalBackup.Existing(
            paymentIDs: Set(backup.payments.map(\.id)), budgetCategories: ["groceries"], goalIDs: ["g1"],
            ruleKeys: ["pure gym"], categories: backup.categories, renameKeys: ["amzn mktp"])
        let plan = backup.plan(against: existing)
        XCTAssertTrue(plan.newPayments.isEmpty)
        // Only the payment the user edited is offered back, for edits the device's copy lacks.
        XCTAssertEqual(plan.paymentsWithEdits.map(\.id), ["acc:1"])
        XCTAssertTrue(plan.budgets.isEmpty)
        XCTAssertTrue(plan.goals.isEmpty)
        XCTAssertTrue(plan.rules.isEmpty)
        XCTAssertFalse(plan.addsCategories)
        XCTAssertTrue(plan.merchantRenames.isEmpty)
    }

    func testTheDevicesOwnBudgetsAndRulesWin() {
        let existing = LocalBackup.Existing(budgetCategories: ["groceries"], ruleKeys: ["pure gym"])
        let plan = sample().plan(against: existing)
        XCTAssertTrue(plan.budgets.isEmpty)
        XCTAssertTrue(plan.rules.isEmpty)
    }

    func testFileNameHasTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        XCTAssertEqual(LocalBackup.fileName(at: date, calendar: calendar), "DayLedger backup 2026-12-15.json")
    }
}
