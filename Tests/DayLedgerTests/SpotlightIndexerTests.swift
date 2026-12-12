import BankKit
import SharedModels
import UserNotifications
import XCTest
@testable import DayLedger

/// iPhone search: what is indexed, when, and where a tapped result or alert leads.
@MainActor
final class SpotlightIndexerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func tx(_ id: String, _ merchant: String, _ pence: Int, daysAgo: Double, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category,
                        timestamp: now.addingTimeInterval(-daysAgo * 86_400), hasTime: false, isPending: false)
    }

    /// Netflix every month (a regular payment), two shops, a transfer and pay coming in.
    private func history() -> [BankTransaction] {
        [
            tx("n1", "Netflix", 1_099, daysAgo: 72, .entertainment, bankCategory: "DIRECT_DEBIT"),
            tx("n2", "Netflix", 1_099, daysAgo: 41, .entertainment, bankCategory: "DIRECT_DEBIT"),
            tx("n3", "Netflix", 1_099, daysAgo: 11, .entertainment, bankCategory: "DIRECT_DEBIT"),
            tx("t1", "Tesco", 4_000, daysAgo: 3, .groceries),
            tx("t2", "Tesco", 2_500, daysAgo: 9, .groceries),
            tx("c1", "Currys", 60_000, daysAgo: 5),
            tx("s1", "Savings pot", 10_000, daysAgo: 4, .transfer, bankCategory: "TRANSFER"),
            tx("p1", "Employer Ltd", 200_000, daysAgo: 6, .other, direction: .credit, bankCategory: "CREDIT"),
        ]
    }

    private func makeRepository(_ transactions: [BankTransaction]) throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply(transactions, refreshedAccountIDs: [], now: now)
        return repository
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.spotlight.\(UUID().uuidString)")!
    }

    // MARK: Links

    func testALinkSurvivesBeingWrittenAsAnIdentifier() {
        let links: [ItemLink] = [.merchant("Tesco"), .merchant("Marks: Spencer"), .category(.eatingOut), .budget(.groceries),
                                 .regularPayment(id: "netflix|monthly")]
        for link in links {
            XCTAssertEqual(ItemLink(identifier: link.identifier), link)
        }
        XCTAssertEqual(Set(links.map(\.identifier)).count, links.count)
        XCTAssertNotEqual(ItemLink.category(.groceries).identifier, ItemLink.budget(.groceries).identifier)
    }

    func testIdentifiersThatAreNotDayLedgersLeadNowhere() {
        for identifier in ["", "merchant:", "payment:", "category:notACategory", "budget:", "transaction:1", "Tesco"] {
            XCTAssertNil(ItemLink(identifier: identifier), identifier)
        }
    }

    func testOnlyBudgetsAndRegularPaymentsAreRowsAndMerchantsKeepTheTab() {
        XCTAssertTrue(ItemLink.budget(.coffee).isRowInAList)
        XCTAssertTrue(ItemLink.regularPayment(id: "p").isRowInAList)
        XCTAssertFalse(ItemLink.merchant("Tesco").isRowInAList)
        XCTAssertFalse(ItemLink.category(.coffee).isRowInAList)
        XCTAssertNil(ItemLink.merchant("Tesco").tab)
        XCTAssertEqual(ItemLink.category(.coffee).tab, .insights)
        XCTAssertEqual(ItemLink.budget(.coffee).tab, .insights)
        XCTAssertEqual(ItemLink.regularPayment(id: "p").tab, .insights)
    }

    // MARK: What is indexed

    func testMerchantsCategoriesAndRegularPaymentsAreListedOnceEach() {
        let netflix = RecurringPayment(merchant: "Netflix", category: .entertainment, cadence: .monthly, amountMinor: 1_099,
                                       occurrences: 3, lastPaid: now, nextExpected: now)
        let entries = SpotlightCatalog.entries(transactions: history(), recurring: [netflix, netflix])

        XCTAssertEqual(Set(entries.map(\.identifier)), [
            "merchant:Currys", "merchant:Netflix", "merchant:Tesco",
            "category:groceries", "category:shopping", "category:entertainment",
            "payment:netflix|monthly",
        ], "Money in and transfers aren't spending")
        XCTAssertEqual(entries.map(\.identifier).prefix(3), ["merchant:Currys", "merchant:Netflix", "merchant:Tesco"],
                       "Merchants first, by name")
        XCTAssertEqual(Set(entries.map(\.identifier)).count, entries.count)

        let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.identifier, $0) })
        XCTAssertEqual(byID["merchant:Tesco"]?.title, "Tesco")
        XCTAssertEqual(byID["merchant:Tesco"]?.detail, "Merchant · Groceries")
        XCTAssertEqual(byID["category:groceries"]?.title, "Groceries")
        XCTAssertEqual(byID["payment:netflix|monthly"]?.title, "Netflix")
        XCTAssertEqual(byID["payment:netflix|monthly"]?.detail,
                       "Regular payment · \(MoneyFormatting.string(minorUnits: 1_099)) monthly")
        for entry in entries {
            XCTAssertNotNil(ItemLink(identifier: entry.identifier), "\(entry.identifier) opens a page")
        }
    }

    func testOnlyTheMostPaidMerchantsAreKept() {
        var transactions = (0..<(SpotlightCatalog.maxMerchants + 5)).map { tx("m\($0)", "Shop \($0)", 100, daysAgo: 2) }
        transactions.append(tx("extra", "Shop \(SpotlightCatalog.maxMerchants + 4)", 100, daysAgo: 1))
        let merchants = SpotlightCatalog.entries(transactions: transactions, recurring: []).filter { $0.identifier.hasPrefix("merchant:") }
        XCTAssertEqual(merchants.count, SpotlightCatalog.maxMerchants)
        XCTAssertTrue(merchants.contains { $0.title == "Shop \(SpotlightCatalog.maxMerchants + 4)" }, "Paid twice, so kept")
    }

    func testNothingToIndexWithoutSpending() {
        XCTAssertTrue(SpotlightCatalog.entries(transactions: [], recurring: []).isEmpty)
    }

    // MARK: The indexer

    func testASyncIndexesTheUsersDataAndOnlySendsChanges() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let repository = try makeRepository(history())
        let defaults = makeDefaults()

        await indexer.update(repository: repository, defaults: defaults, now: now)
        var calls = await index.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.domain, SpotlightCatalog.domain)
        let identifiers = Set(calls.first?.entries.map(\.identifier) ?? [])
        XCTAssertTrue(identifiers.isSuperset(of: ["merchant:Tesco", "merchant:Currys", "merchant:Netflix", "category:groceries",
                                                  "payment:netflix|monthly"]), "\(identifiers)")
        XCTAssertFalse(identifiers.contains("merchant:Savings pot"))
        XCTAssertFalse(identifiers.contains("merchant:Employer Ltd"))

        await indexer.update(repository: repository, defaults: defaults, now: now)
        calls = await index.calls
        XCTAssertEqual(calls.count, 1, "Nothing changed, so nothing is sent again")

        try repository.apply(history() + [tx("g1", "Greggs", 350, daysAgo: 1, .eatingOut)], refreshedAccountIDs: [], now: now)
        await indexer.update(repository: repository, defaults: defaults, now: now)
        calls = await index.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertTrue(calls.last?.entries.contains { $0.identifier == "merchant:Greggs" } == true)
    }

    func testAHiddenRegularPaymentIsNotIndexed() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.hiddenRegularPayments = ["netflix|monthly"]

        await indexer.update(repository: try makeRepository(history()), defaults: defaults, now: now)
        let identifiers = await index.calls.last?.entries.map(\.identifier) ?? []
        XCTAssertFalse(identifiers.contains("payment:netflix|monthly"), "Read from where AppSettings keeps it")
        XCTAssertTrue(identifiers.contains("merchant:Netflix"))
    }

    func testNothingIsIndexedWhileTheAppIsLocked() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let repository = try makeRepository(history())
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults)

        await indexer.update(repository: repository, defaults: defaults, now: now)
        settings.appLockEnabled = true
        await indexer.update(repository: repository, defaults: defaults, now: now)

        let calls = await index.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.last?.entries, [], "Turning on Require Face ID takes DayLedger out of search")
    }

    func testSampleDataIsNeverIndexed() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { true })
        await indexer.update(repository: try makeRepository(history()), defaults: makeDefaults(), now: now)
        let calls = await index.calls
        XCTAssertTrue(calls.allSatisfy(\.entries.isEmpty), "At most, what was there before is removed")
    }

    func testAMadeUpBanksSyncLeavesSearchAlone() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let repository = try makeRepository(history())
        XCTAssertFalse(SpotlightIndexer.isIndexed(MockBankService(connected: true)))
        XCTAssertFalse(SpotlightIndexer.isIndexed(MockBankService.sampleData()))

        indexer.transactionsDidSync(in: repository, bank: MockBankService(connected: true), defaults: makeDefaults(), now: now)
        indexer.transactionsWereReset(bank: MockBankService(connected: true))
        await indexer.waitUntilIdle()
        let calls = await index.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testTheSyncHookIndexesARealBanksDataAndAResetRemovesIt() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let repository = try makeRepository(history())
        let bank = RealBankStandIn()
        XCTAssertTrue(SpotlightIndexer.isIndexed(bank))

        indexer.transactionsDidSync(in: repository, bank: bank, defaults: makeDefaults(), now: now)
        await indexer.waitUntilIdle()
        var calls = await index.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertFalse(calls.last?.entries.isEmpty ?? true)

        indexer.transactionsWereReset(bank: bank)
        await indexer.waitUntilIdle()
        calls = await index.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.last?.entries, [], "Delete all my data empties search too")
    }

    func testAFailedUpdateIsTriedAgain() async throws {
        let index = RecordingIndex()
        let indexer = SpotlightIndexer(index: index, isSampleData: { false })
        let repository = try makeRepository(history())
        let defaults = makeDefaults()

        await index.setFailing(true)
        await indexer.update(repository: repository, defaults: defaults, now: now)
        XCTAssertNil(indexer.indexed)
        await index.setFailing(false)
        await indexer.update(repository: repository, defaults: defaults, now: now)
        XCTAssertEqual(indexer.indexed?.isEmpty, false)
    }

    // MARK: Where a tap leads

    func testASearchResultOpensItsPage() {
        let navigation = AppNavigation()
        let items = ItemLinkCenter()
        let router = NotificationRouter(navigation: navigation, items: items)

        XCTAssertEqual(router.handle(searchItemIdentifier: "merchant:Tesco"), .merchant("Tesco"))
        XCTAssertEqual(items.presented, .merchant("Tesco"))
        XCTAssertNil(items.focus, "A merchant's page has no row to scroll to")
        XCTAssertNil(navigation.requestedTab, "It opens over whichever tab is showing")

        XCTAssertEqual(router.handle(searchItemIdentifier: "payment:netflix|monthly"), .regularPayment(id: "netflix|monthly"))
        XCTAssertEqual(items.presented, .regularPayment(id: "netflix|monthly"))
        XCTAssertEqual(items.focus, .regularPayment(id: "netflix|monthly"))
        XCTAssertEqual(navigation.requestedTab, .insights)

        XCTAssertEqual(router.handle(searchItemIdentifier: "category:coffee"), .category(.coffee))
        XCTAssertEqual(items.presented, .category(.coffee))
        XCTAssertNil(items.focus)

        XCTAssertNil(router.handle(searchItemIdentifier: "com.example.other"))
        XCTAssertEqual(items.presented, .category(.coffee), "Not DayLedger's: nothing changes")
    }

    func testABudgetAlertAndARenewalReminderLeadToTheExactRow() {
        let navigation = AppNavigation()
        let items = ItemLinkCenter()
        let router = NotificationRouter(navigation: navigation, items: items)

        router.handle(notificationID: NotificationRoute.budgetPrefix + "2026-12|coffee|over")
        XCTAssertEqual(items.presented, .budget(.coffee))
        XCTAssertEqual(items.focus, .budget(.coffee))
        XCTAssertEqual(navigation.requestedTab, .insights)

        router.handle(notificationID: RenewalReminderService.notificationID(id: "netflix|monthly"),
                      actionIdentifier: NotificationRoute.viewRegularPaymentsAction)
        XCTAssertEqual(items.presented, .regularPayment(id: "netflix|monthly"))
        XCTAssertEqual(items.focus, .regularPayment(id: "netflix|monthly"))

        // An alert whose budget can't be read still opens Insights, with no page on top.
        router.handle(notificationID: NotificationRoute.budgetPrefix + "unreadable")
        XCTAssertNil(items.presented)
        XCTAssertNil(items.focus)
        XCTAssertEqual(navigation.requestedTab, .insights)
    }

    func testAnotherDestinationClosesThePageALinkOpened() throws {
        let navigation = AppNavigation()
        let items = ItemLinkCenter()
        let router = NotificationRouter(navigation: navigation, items: items)

        router.handle(searchItemIdentifier: "budget:coffee")
        router.handle(notificationID: DailySummaryService.notificationID)
        XCTAssertNil(items.presented)
        XCTAssertNil(items.focus)
        XCTAssertEqual(navigation.requestedTab, .today)

        router.handle(searchItemIdentifier: "merchant:Tesco")
        router.handle(url: try XCTUnwrap(URL(string: "dayledger://today")))
        XCTAssertNil(items.presented)

        router.handle(searchItemIdentifier: "merchant:Tesco")
        router.handle(notificationID: DailySummaryService.notificationID, actionIdentifier: UNNotificationDismissActionIdentifier)
        XCTAssertEqual(items.presented, .merchant("Tesco"), "A dismissed notification changes nothing")
    }

    func testOtherDataDropsWhatWasAskedFor() {
        let items = ItemLinkCenter()
        items.open(.budget(.coffee))
        items.reset()
        XCTAssertNil(items.presented)
        XCTAssertNil(items.focus)
        XCTAssertNil(items.insights)
    }
}

/// Stands in for the iPhone's search index.
private actor RecordingIndex: SearchIndexing {
    struct Call: Sendable {
        var domain: String
        var entries: [SpotlightEntry]
    }

    private(set) var calls: [Call] = []
    private var isFailing = false

    func setFailing(_ failing: Bool) {
        isFailing = failing
    }

    func replace(domain: String, with entries: [SpotlightEntry]) async throws {
        if isFailing { throw CocoaError(.fileWriteUnknown) }
        calls.append(Call(domain: domain, entries: entries))
    }
}

/// Any bank that isn't the made-up one: its data is the user's own.
private final class RealBankStandIn: BankService, @unchecked Sendable {
    var isConfigured: Bool { true }
    func connections() -> [BankConnection] { [BankConnection(id: "c", providerName: "Bank", connectedAt: Date())] }
    func makeAuthorizationRequest() throws -> BankAuthorizationRequest { throw BankError.notConfigured }
    func completeAuthorization(callbackURL: URL, request: BankAuthorizationRequest) async throws -> BankConnection { throw BankError.notConfigured }
    func fetchTransactions(since: Date, until: Date) async -> BankFetchResult { BankFetchResult() }
    func disconnect(connectionID: String) async {}
    func disconnectAll() async {}
}
