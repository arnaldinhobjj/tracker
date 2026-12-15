@testable import DayLedger
import SharedModels
import XCTest

/// "Add a payment" from Siri and Shortcuts, and the Control Centre's "Add payment" control.
@MainActor
final class AddPaymentIntentTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_765_000_000)

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private final class Counter { var count = 0 }

    private func makeService(repository: TransactionRepository, connected: Bool = true,
                             changes: Counter = Counter()) -> ManualPaymentIntents {
        ManualPaymentIntents(repository: repository, hasBankConnection: { connected }, onChange: { changes.count += 1 })
    }

    // MARK: Siri and Shortcuts

    func testAPaymentIsSavedLikeOneAddedOnToday() throws {
        let repository = makeRepository()
        let changes = Counter()
        let outcome = makeService(repository: repository, changes: changes)
            .add(amount: 4.5, merchant: "  Market stall ", category: .groceries, now: day, newID: { "manual:1" })

        let saved = try XCTUnwrap(repository.transaction(id: "manual:1"))
        XCTAssertEqual(outcome, .added(saved))
        XCTAssertTrue(saved.isManual)
        XCTAssertEqual(saved.amountMinor, 450)
        XCTAssertEqual(saved.merchant, "Market stall")
        XCTAssertEqual(saved.userCategory, .groceries)
        XCTAssertEqual(saved.timestamp, day)
        XCTAssertEqual(repository.transactions(on: day).map(\.id), ["manual:1"])
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["manual:1"], "Synced like any payment")
        XCTAssertEqual(changes.count, 1, "Screens, widget and cloud are told once")
        XCTAssertEqual(outcome.text, "Added £4.50 at Market stall to \(SpendCategory.groceries.displayName).")
    }

    func testWithoutACategoryItIsOther() throws {
        let repository = makeRepository()
        _ = makeService(repository: repository).add(amount: 3, merchant: "Bus", category: nil, now: day, newID: { "manual:1" })
        XCTAssertEqual(repository.transaction(id: "manual:1")?.category, .other)
    }

    func testIncomeAndTransferAreNotPaymentCategories() throws {
        let repository = makeRepository()
        _ = makeService(repository: repository).add(amount: 3, merchant: "Bus", category: .income, now: day, newID: { "manual:1" })
        XCTAssertEqual(repository.transaction(id: "manual:1")?.category, .other)
    }

    func testPenceAreRoundedNotTruncated() throws {
        let repository = makeRepository()
        _ = makeService(repository: repository).add(amount: 3.4, merchant: "Bus", category: nil, now: day, newID: { "manual:1" })
        XCTAssertEqual(repository.transaction(id: "manual:1")?.amountMinor, 340)
    }

    func testBadAmountsAndMissingMerchantsAreRefused() {
        let repository = makeRepository()
        let changes = Counter()
        let service = makeService(repository: repository, changes: changes)
        XCTAssertEqual(service.add(amount: 0, merchant: "Bus", category: nil, now: day), .invalidAmount)
        XCTAssertEqual(service.add(amount: -2, merchant: "Bus", category: nil, now: day), .invalidAmount)
        XCTAssertEqual(service.add(amount: .nan, merchant: "Bus", category: nil, now: day), .invalidAmount)
        XCTAssertEqual(service.add(amount: 2_000_000_000, merchant: "Bus", category: nil, now: day), .invalidAmount)
        XCTAssertEqual(service.add(amount: 2, merchant: "   ", category: nil, now: day), .noMerchant)
        XCTAssertTrue(repository.transactions(on: day).isEmpty)
        XCTAssertEqual(changes.count, 0)
    }

    func testWithoutABankNothingIsSaved() {
        let repository = makeRepository()
        let outcome = makeService(repository: repository, connected: false).add(amount: 2, merchant: "Bus", category: nil, now: day)
        XCTAssertEqual(outcome, .noBank)
        XCTAssertTrue(repository.transactions(on: day).isEmpty)
    }

    // MARK: The Control Centre control

    func testTheControlsIntentOpensTheAppAndStaysOutOfShortcuts() {
        XCTAssertTrue(OpenAddPaymentIntent.openAppWhenRun)
        XCTAssertFalse(OpenAddPaymentIntent.isDiscoverable)
    }

    func testTheControlAsksForTheAddPaymentSheetOverToday() {
        let previous = ManualPaymentIntents.current
        defer { ManualPaymentIntents.current = previous }
        ManualPaymentIntents.current = makeService(repository: makeRepository())
        let center = QuickActionCenter()
        let navigation = AppNavigation()
        let items = ItemLinkCenter()
        items.open(.merchant("PureGym"))

        AddPaymentRoute.open(center: center)
        XCTAssertEqual(center.pendingSheet, .addPayment)
        XCTAssertNil(center.presented, "Nothing is shown before the app is ready")

        // No payment page open from a widget or notification: the form shows straight away.
        center.showPending(navigation: navigation, items: items, router: NotificationRouter())
        XCTAssertNil(center.pendingSheet)
        XCTAssertEqual(center.presented, .addPayment)
        XCTAssertEqual(navigation.requestedTab, .today)
        XCTAssertNil(items.presented, "An earlier page would cover the form")
    }

    func testWithoutABankTheControlJustOpensToday() {
        let previous = ManualPaymentIntents.current
        defer {
            ManualPaymentIntents.current = previous
            AppNavigation.shared.requestedTab = nil
        }
        ManualPaymentIntents.current = makeService(repository: makeRepository(), connected: false)
        let center = QuickActionCenter()
        AppNavigation.shared.requestedTab = .settings

        AddPaymentRoute.open(center: center)
        XCTAssertNil(center.pendingSheet)
        XCTAssertEqual(AppNavigation.shared.requestedTab, .today)
    }

    func testOtherDataDropsAWaitingSheet() {
        let center = QuickActionCenter()
        center.request(sheet: .addPayment)
        center.reset()
        XCTAssertNil(center.pendingSheet)
    }
}
