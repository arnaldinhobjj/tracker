import AccountKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class HistoryAndCategoryTests: XCTestCase {
    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, daysAgo: Int = 0,
                    pending: Bool = false, account: String = "a") -> BankTransaction {
        BankTransaction(id: id, accountID: account, merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)), hasTime: true, isPending: pending)
    }

    func testTransactionsFromBeforeTheNewCategoriesAreSortedOnceAndSynced() throws {
        let repository = makeRepository()
        try repository.apply([
            tx("1", "Netflix", 1_099, .entertainment),
            tx("2", "Shell Kings Cross", 6_000, .transport),
            tx("3", "Spotify", 1_199, .entertainment),
            tx("4", "Dishoom", 4_500, .eatingOut),
        ], refreshedAccountIDs: [])
        try repository.setUserCategory(.entertainment, forTransactionIDs: ["3"])
        repository.markCloudSynced(ids: ["1", "2", "3", "4"], at: Date().addingTimeInterval(60))

        XCTAssertEqual(try repository.sortIntoNewerCategories(now: Date().addingTimeInterval(120)), 2)
        XCTAssertEqual(repository.transaction(id: "1")?.category, .subscriptions)
        XCTAssertNil(repository.transaction(id: "1")?.userCategory, "Still automatic")
        XCTAssertEqual(repository.transaction(id: "2")?.category, .car)
        XCTAssertEqual(repository.transaction(id: "3")?.category, .entertainment, "The user chose it")
        XCTAssertEqual(repository.transaction(id: "4")?.category, .eatingOut)
        XCTAssertEqual(Set(repository.cloudDirty().map(\.id)), ["1", "2"], "Synced so other devices agree")

        XCTAssertEqual(try repository.sortIntoNewerCategories(), 0, "Nothing left to move")
    }

    func testAChosenCategoryIsKeptWhenTheBankSendsTheTransactionAgain() throws {
        let repository = makeRepository()
        let original = tx("1", "Amazon", 2_000, .shopping)
        try repository.apply([original], refreshedAccountIDs: [])
        try repository.setUserCategory(.groceries, forTransactionIDs: ["1"])

        XCTAssertEqual(repository.transaction(id: "1")?.category, .groceries)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["1"], "The change is uploaded")

        // The bank refreshes it with its own category (and a corrected description).
        var refreshed = original
        refreshed.rawDescription = "AMAZON MARKETPLACE"
        try repository.apply([refreshed], refreshedAccountIDs: ["a"])
        let stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.category, .groceries)
        XCTAssertEqual(stored.userCategory, .groceries)
        XCTAssertEqual(stored.rawDescription, "AMAZON MARKETPLACE", "Everything else still updates")
    }

    func testGoingBackToTheAutomaticCategory() throws {
        let repository = makeRepository()
        try repository.apply([tx("1", "Nando's", 1_845, .eatingOut)], refreshedAccountIDs: [])
        try repository.setUserCategory(.coffee, forTransactionIDs: ["1"])
        try repository.setUserCategory(nil, forTransactionIDs: ["1"])

        let stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertNil(stored.userCategory)
        XCTAssertEqual(stored.category, .eatingOut, "Worked out again from the merchant")
    }

    func testThePendingPaymentsCategoryCarriesOverWhenItSettles() throws {
        let repository = makeRepository()
        try repository.apply([tx("a:pending:1", "Boots", 899, .shopping, pending: true)], refreshedAccountIDs: ["a"])
        try repository.setUserCategory(.health, forTransactionIDs: ["a:pending:1"])

        try repository.apply([tx("a:1", "Boots", 899, .shopping)], refreshedAccountIDs: ["a"])
        XCTAssertNil(repository.transaction(id: "a:pending:1"))
        XCTAssertEqual(repository.transaction(id: "a:1")?.category, .health)
    }

    func testChangingEveryTransactionFromAMerchant() throws {
        let repository = makeRepository()
        try repository.apply([tx("1", "Deliveroo", 1_500, .eatingOut), tx("2", "Deliveroo", 2_200, .eatingOut, daysAgo: 3),
                              tx("3", "Nando's", 1_800, .eatingOut)], refreshedAccountIDs: [])
        var changes = 0
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {
            changes += 1
        }
        XCTAssertEqual(model.sameMerchantCount, 1)

        model.setCategory(.groceries, includingSameMerchant: true)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(model.transaction.category, .groceries)
        XCTAssertTrue(model.isCategoryChosenByUser)
        XCTAssertEqual(model.sameMerchantCount, 1, "Still offered, to change them all again")
        XCTAssertEqual(repository.transaction(id: "2")?.category, .groceries)
        XCTAssertEqual(repository.transaction(id: "3")?.category, .eatingOut, "Other merchants are untouched")
    }

    func testHistorySearchAndCategoryFilter() throws {
        let repository = makeRepository()
        try repository.apply([
            tx("1", "Café Nero", 320, .coffee),
            tx("2", "Tesco", 1_250, .groceries, daysAgo: 1),
            tx("3", "Costa Coffee", 340, .coffee, daysAgo: 2),
            tx("4", "TfL Travel", 280, .transport, daysAgo: 2),
        ], refreshedAccountIDs: [])

        let model = HistoryViewModel(repository: repository)
        model.reload()
        XCTAssertEqual(model.days.count, 3, "Grouped by day")
        XCTAssertEqual(model.days.first?.transactions.map(\.id), ["1"], "Newest first")
        XCTAssertFalse(model.isFiltering)

        model.search = "cafe"
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["1"], "Accents and case don't matter")
        model.search = "coffee"
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["1", "3"], "Matches the category name too")
        model.search = ""
        model.category = .transport
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["4"])
        XCTAssertTrue(model.isFiltering)
        XCTAssertEqual(model.days.first?.spentMinor, 280)
    }

    func testTheChosenCategorySyncsEncryptedAndOlderRowsReadAsAutomatic() throws {
        let userID = UUID()
        var transaction = tx("1", "Amazon", 2_000, .shopping)
        transaction.userCategory = .groceries
        transaction.category = .groceries

        let row = TransactionSyncRow(stored: transaction, userID: userID)
        XCTAssertEqual(row.content?.userCategory, "groceries")
        XCTAssertEqual(row.bankTransaction?.userCategory, .groceries)
        XCTAssertEqual(row.bankTransaction?.category, .groceries)

        // A row from an earlier version has no userCategory.
        var older = TransactionSyncRow(stored: tx("2", "Amazon", 2_000, .shopping), userID: userID)
        older.content?.userCategory = nil
        XCTAssertNil(older.bankTransaction?.userCategory)
        XCTAssertEqual(older.bankTransaction?.category, .shopping)
    }
}

@MainActor
final class NotesAndExclusionTests: XCTestCase {
    private func tx(_ id: String, _ merchant: String, _ pence: Int, pending: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: .eatingOut, timestamp: Date(), hasTime: true,
                        isPending: pending)
    }

    func testANoteAndExclusionAreSavedKeptOnRefreshAndUploaded() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let dinner = tx("1", "Dishoom", 8_400)
        try repository.apply([dinner, tx("2", "Pret", 600)], refreshedAccountIDs: [])
        repository.markCloudSynced(ids: ["1", "2"], at: Date())

        try repository.setNote("  Team dinner, claimed back  ", excludedFromSpending: true, forTransactionID: "1")
        var stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.note, "Team dinner, claimed back", "Trimmed")
        XCTAssertTrue(stored.isExcludedFromSpending)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["1"])
        XCTAssertEqual(SpendingCalculator.netSpendMinor(repository.transactions(on: Date())), 600, "Left out of today's total")

        try repository.apply([dinner], refreshedAccountIDs: ["a"])
        stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.note, "Team dinner, claimed back", "The bank doesn't know about notes")
        XCTAssertTrue(stored.isExcludedFromSpending)

        try repository.setNote("   ", excludedFromSpending: false, forTransactionID: "1")
        stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertNil(stored.note, "A blank note is removed")
        XCTAssertFalse(stored.isExcludedFromSpending)
        XCTAssertTrue(TransactionRepository.matches(stored, "dishoom"))
    }

    func testThePendingPaymentsNoteCarriesOverWhenItSettles() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("a:pending:1", "Uber", 1_450, pending: true)], refreshedAccountIDs: ["a"])
        try repository.setNote("Work trip", excludedFromSpending: true, forTransactionID: "a:pending:1")
        try repository.apply([tx("a:1", "Uber", 1_450)], refreshedAccountIDs: ["a"])
        let settled = try XCTUnwrap(repository.transaction(id: "a:1"))
        XCTAssertEqual(settled.note, "Work trip")
        XCTAssertTrue(settled.isExcludedFromSpending)
    }

    func testSearchFindsNotes() throws {
        var transaction = tx("1", "Amazon", 2_000)
        transaction.note = "Birthday present for Mum"
        XCTAssertTrue(TransactionRepository.matches(transaction, "birthday"))
    }

    func testSearchByAmount() {
        let amazon = tx("1", "Amazon", 2_000)
        XCTAssertTrue(TransactionRepository.matches(amazon, "20"))
        XCTAssertTrue(TransactionRepository.matches(amazon, "£20.00"))
        XCTAssertTrue(TransactionRepository.matches(amazon, ">10"))
        XCTAssertFalse(TransactionRepository.matches(amazon, ">50"))
        let shop = tx("2", "Shop 24", 500)
        XCTAssertTrue(TransactionRepository.matches(shop, "24"), "A number can still be part of the name")
        XCTAssertFalse(TransactionRepository.matches(shop, ">24"), "A comparison is only ever an amount")
    }

    func testTheDetailScreenSavesOnlyRealChanges() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("1", "Dishoom", 8_400)], refreshedAccountIDs: [])
        var changes = 0
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {
            changes += 1
        }
        model.saveNote("")
        XCTAssertEqual(changes, 0, "Leaving an empty note empty isn't a change")
        model.saveNote("Anniversary")
        model.setCountsAsSpending(false)
        XCTAssertEqual(changes, 2)
        XCTAssertFalse(model.countsAsSpending)
        XCTAssertEqual(model.transaction.note, "Anniversary")
    }

    func testNotesAndExclusionSyncEncryptedAndOlderRowsReadAsNone() throws {
        var transaction = tx("1", "Dishoom", 8_400)
        transaction.note = "Team dinner"
        transaction.isExcludedFromSpending = true
        let row = TransactionSyncRow(stored: transaction, userID: UUID())
        XCTAssertEqual(row.content?.note, "Team dinner")
        XCTAssertEqual(row.content?.excludedFromSpending, true)
        XCTAssertEqual(row.bankTransaction, transaction)

        var older = TransactionSyncRow(stored: tx("2", "Pret", 600), userID: UUID())
        XCTAssertNil(older.content?.excludedFromSpending, "Not written when false, so the payload is unchanged")
        older.content?.note = nil
        XCTAssertEqual(older.bankTransaction?.isExcludedFromSpending, false)
    }
}

final class ExportTests: XCTestCase {
    func testExportPeriods() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }
        let now = calendar.date(from: DateComponents(year: 2024, month: 3, day: 6, hour: 12))!

        let thisMonth = try XCTUnwrap(ExportPeriod.thisMonth.interval(now: now, calendar: calendar))
        XCTAssertEqual(thisMonth.start, day(2024, 3, 1))
        let lastMonth = try XCTUnwrap(ExportPeriod.lastMonth.interval(now: now, calendar: calendar))
        XCTAssertEqual([lastMonth.start, lastMonth.end], [day(2024, 2, 1), day(2024, 3, 1)])
        let year = try XCTUnwrap(ExportPeriod.last12Months.interval(now: now, calendar: calendar))
        XCTAssertEqual([year.start, year.end], [day(2023, 4, 1), day(2024, 4, 1)])
        XCTAssertNil(ExportPeriod.everything.interval(now: now, calendar: calendar))

        XCTAssertTrue(ExportPeriod.includes(day(2024, 2, 1), in: lastMonth))
        XCTAssertFalse(ExportPeriod.includes(day(2024, 3, 1), in: lastMonth), "Midnight on the 1st is the next month")
        XCTAssertTrue(ExportPeriod.includes(day(1999, 1, 1), in: nil))
    }

    func testTheExportedFileIsUTF8WithAByteOrderMarkAndADatedName() {
        let document = CSVDocument(text: "Merchant\r\nCafé\r\n")
        XCTAssertEqual(Array(document.data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: document.data.dropFirst(3), encoding: .utf8), "Merchant\r\nCafé\r\n")
        XCTAssertTrue(CSVDocument.filename("visits", on: Date(timeIntervalSince1970: 1_720_000_000)).hasPrefix("DayLedger visits 2024-07-0"))
    }
}

/// "Always put this merchant in this category".
@MainActor
final class MerchantCategoryRuleTests: XCTestCase {
    private func makeSettings() -> (AppSettings, UserDefaults) {
        let defaults = UserDefaults(suiteName: "rules.\(UUID().uuidString)")!
        return (AppSettings(defaults: defaults), defaults)
    }

    private func tx(_ id: String, _ merchant: String, _ category: SpendCategory = .other,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: 2_000,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: Date(), hasTime: true,
                        isPending: false)
    }

    func testChangingAllOfAMerchantsTransactionsAppliesToNewOnes() throws {
        let (settings, _) = makeSettings()
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.rules = MerchantCategoryRules(settings: settings)
        try repository.apply([tx("1", "PURE GYM"), tx("2", "Tesco", .groceries)], refreshedAccountIDs: [])

        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {}
        model.setCategory(.health, includingSameMerchant: true)
        XCTAssertEqual(repository.rules?.all, [MerchantCategoryRule(merchant: "PURE GYM", category: .health)],
                       "A rule even with no other transactions yet")

        try repository.apply([tx("3", "Pure  Gym"), tx("4", "PURE GYM", direction: .credit), tx("5", "PURE GYM", .transfer)],
                             refreshedAccountIDs: [])
        XCTAssertEqual(repository.transaction(id: "3")?.userCategory, .health, "Same merchant, any case or spacing")
        XCTAssertEqual(repository.transaction(id: "3")?.category, .health)
        XCTAssertNil(repository.transaction(id: "4")?.userCategory, "Money coming in keeps its category")
        XCTAssertEqual(repository.transaction(id: "5")?.category, .transfer, "Transfers too")

        // Just this one: no rule change.
        let tesco = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "2")), repository: repository) {}
        tesco.setCategory(.shopping, includingSameMerchant: false)
        XCTAssertEqual(repository.rules?.all.count, 1)

        // Back to automatic for all of them removes the rule.
        model.setCategory(nil, includingSameMerchant: true)
        XCTAssertEqual(repository.rules?.all, [])
        try repository.apply([tx("6", "PURE GYM")], refreshedAccountIDs: [])
        XCTAssertNil(repository.transaction(id: "6")?.userCategory)
    }

    func testABankRefreshKeepsWhatTheUserChoseOverARule() throws {
        let (settings, _) = makeSettings()
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.rules = MerchantCategoryRules(settings: settings)
        try repository.apply([tx("1", "Amazon")], refreshedAccountIDs: [])
        try repository.setUserCategory(.groceries, forTransactionIDs: ["1"])
        repository.rules?.set(.shopping, for: "Amazon")

        try repository.apply([tx("1", "Amazon")], refreshedAccountIDs: [])

        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .groceries, "Rules only apply to new transactions")
    }

    func testRulesAreKeptOnTheIPhoneAndCleared() {
        let (settings, defaults) = makeSettings()
        MerchantCategoryRules(settings: settings).set(.coffee, for: " Costa ")
        let reopened = AppSettings(defaults: defaults)
        XCTAssertEqual(reopened.merchantCategoryRules, [MerchantCategoryRule(merchant: "Costa", category: .coffee)])
        XCTAssertEqual(MerchantCategoryRules(settings: reopened).category(for: "COSTA"), .coffee)

        let rules = MerchantCategoryRules(settings: reopened)
        rules.set(.eatingOut, for: "costa")
        XCTAssertEqual(rules.all.map(\.category), [.eatingOut], "One rule per merchant")

        reopened.resetToDefaults()
        XCTAssertTrue(reopened.merchantCategoryRules.isEmpty)
    }
}

@MainActor
final class SpendingHistoryModelTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ date: Date, direction: TransactionDirection = .debit,
                    bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: .coffee, timestamp: date, hasTime: true,
                        isPending: false)
    }

    func testTotalsForOneMerchantOverTheLastTwelveMonths() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([
            tx("old", "Pret", 9_999, date(2023, 3, 31)),           // Before the 12 months
            tx("1", "Pret", 400, date(2024, 1, 10)),
            tx("2", "Pret", 600, date(2024, 1, 20)),
            tx("3", "Pret", 500, date(2024, 2, 5)),
            tx("refund", "Pret", 100, date(2024, 2, 6), direction: .credit),
            tx("shared", "Pret", 2_000, date(2024, 2, 7)),
            tx("4", "Pret", 350, date(2024, 3, 2)),
            tx("5", "Costa", 300, date(2024, 3, 3)),
        ], refreshedAccountIDs: [])
        try repository.setNote("Work lunch", excludedFromSpending: true, forTransactionID: "shared")

        let model = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(2024, 3, 6) })

        XCTAssertEqual(model.months.count, 12)
        XCTAssertEqual(model.months.first?.start, calendar.date(from: DateComponents(year: 2023, month: 4, day: 1)))
        XCTAssertEqual(model.thisMonthMinor, 350)
        XCTAssertEqual(model.last12MonthsMinor, 1_000 + 400 + 350, "Refunds take off, 'not counted' and other merchants don't count")
        XCTAssertEqual(model.monthlyAverageMinor, (1_000 + 400) / 2, "Finished months since the first payment")
        XCTAssertEqual(model.paymentCount, 4)
        XCTAssertEqual(model.recent.map(\.id), ["4", "shared", "refund", "3", "2", "1"], "Newest first")
    }

    func testACategoryAcrossMerchantsWithItsTopMerchants() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var tesco = tx("g1", "Tesco", 4_000, date(2024, 2, 10))
        tesco.category = .groceries
        var aldi = tx("g2", "Aldi", 2_500, date(2024, 3, 1))
        aldi.category = .groceries
        var tesco2 = tx("g3", "Tesco", 1_000, date(2024, 3, 4))
        tesco2.category = .groceries
        // The first transaction DayLedger has: January is known, with no groceries.
        try repository.apply([tx("c1", "Pret", 300, date(2024, 1, 5)), tesco, aldi, tesco2], refreshedAccountIDs: [])

        let model = SpendingHistoryModel(scope: .category(.groceries), repository: repository, calendar: calendar,
                                         now: { self.date(2024, 3, 6) })
        XCTAssertEqual(model.title, SpendCategory.groceries.displayName)
        XCTAssertEqual(model.thisMonthMinor, 3_500)
        XCTAssertEqual(model.last12MonthsMinor, 7_500)
        XCTAssertEqual(model.monthlyAverageMinor, 4_000 / 2, "January (nothing on groceries) and February")
        XCTAssertEqual(model.topMerchants, [.init(merchant: "Tesco", amountMinor: 5_000), .init(merchant: "Aldi", amountMinor: 2_500)])
        XCTAssertEqual(model.recent.map(\.id), ["g3", "g2", "g1"])
        XCTAssertTrue(SpendingHistoryModel(scope: .merchant("Tesco"), repository: repository, calendar: calendar,
                                           now: { self.date(2024, 3, 6) }).topMerchants.isEmpty, "Only for a category")
    }

    func testARefundInALaterMonthTakesOffTheTotals() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([
            tx("1", "Argos", 10_000, date(2024, 1, 10)),
            tx("refund", "Argos", 10_000, date(2024, 2, 3), direction: .credit),
        ], refreshedAccountIDs: [])
        let model = SpendingHistoryModel(scope: .merchant("Argos"), repository: repository, calendar: calendar, now: { self.date(2024, 3, 6) })
        XCTAssertEqual(model.last12MonthsMinor, 0)
        XCTAssertEqual(model.monthlyAverageMinor, 0)
        XCTAssertEqual(model.months.map(\.amountMinor).filter { $0 != 0 }, [10_000], "The chart shows January's purchase, no negative bar")
    }

    func testNoAverageUntilAMonthHasFinished() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("1", "Pret", 400, date(2024, 3, 2))], refreshedAccountIDs: [])
        let model = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(2024, 3, 6) })
        XCTAssertNil(model.monthlyAverageMinor)
        XCTAssertEqual(model.thisMonthMinor, 400)
        XCTAssertTrue(SpendingHistoryModel(scope: .merchant("Nobody"), repository: repository, calendar: calendar,
                                    now: { self.date(2024, 3, 6) }).recent.isEmpty)
    }
}
