import CalendarKit
import LocationKit
import SharedModels
import XCTest
@testable import DayLedger

/// The transaction page's visit lookup, and opening a transaction from the widget's links.
@MainActor
final class TransactionDetailTests: XCTestCase {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func payment(_ id: String, _ merchant: String, _ category: SpendCategory = .coffee, at time: Date? = nil,
                         hasTime: Bool = true) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: 450,
                        direction: .debit, bankCategory: "PURCHASE", category: category, timestamp: time ?? noon,
                        hasTime: hasTime, isPending: false)
    }

    private func visit(_ id: String, _ name: String?, minutesBefore: Double, minutesAfter: Double, named: Bool = true) -> PlaceVisit {
        PlaceVisit(id: id, arrival: noon.addingTimeInterval(-minutesBefore * 60), departure: noon.addingTimeInterval(minutesAfter * 60),
                   latitude: 51.5, longitude: -0.12, placeName: name, isNamedPlace: named)
    }

    private func widgetLink(_ id: String) throws -> URL {
        // Built the way the widget builds its row links (`WidgetLink.transaction(id:)`).
        var components = URLComponents()
        components.scheme = "dayledger"
        components.host = "today"
        components.queryItems = [URLQueryItem(name: "transaction", value: id)]
        return try XCTUnwrap(components.url)
    }

    // MARK: The visit a payment was made at

    func testAPaymentIsMatchedToTheVisitWithItsName() {
        let costa = visit("v1", "Costa Coffee", minutesBefore: 10, minutesAfter: 20)
        let other = visit("v2", "Waterstones", minutesBefore: 200, minutesAfter: -150)
        let found = TransactionVisitLookup.visit(for: payment("1", "Costa Coffee"), among: [other, costa], now: noon)
        XCTAssertEqual(found, TransactionVisit(visit: costa, confidence: .strong))
    }

    func testAnInPersonPaymentDuringTheOnlyVisitIsALikelyMatch() {
        let cafe = visit("v1", "The Corner Cafe", minutesBefore: 10, minutesAfter: 20)
        XCTAssertEqual(TransactionVisitLookup.visit(for: payment("1", "SumUp *Beans"), among: [cafe], now: noon),
                       TransactionVisit(visit: cafe, confidence: .likely))
        // A subscription isn't bought in person: being somewhere at the time means nothing.
        XCTAssertNil(TransactionVisitLookup.visit(for: payment("2", "Netflix", .subscriptions), among: [cafe], now: noon))
    }

    func testNoVisitMeansNoMatch() {
        XCTAssertNil(TransactionVisitLookup.visit(for: payment("1", "Costa Coffee"), among: [], now: noon))
        let earlier = visit("v1", "Costa Coffee", minutesBefore: 300, minutesAfter: -240)
        XCTAssertNil(TransactionVisitLookup.visit(for: payment("1", "Costa Coffee"), among: [earlier], now: noon))
    }

    func testTheLookupReadsVisitsAroundThePayment() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let visits = VisitRepository(container: container)
        let stored = try XCTUnwrap(visits.record(VisitEvent(arrival: noon.addingTimeInterval(-600), departure: noon.addingTimeInterval(1_200),
                                                            latitude: 51.5, longitude: -0.12, horizontalAccuracy: 20)))
        stored.placeName = "Costa Coffee"
        stored.isNamedPlace = true
        // Same café, a week earlier: outside the days looked at.
        let old = try XCTUnwrap(visits.record(VisitEvent(arrival: noon.addingTimeInterval(-7 * 86_400), departure: noon.addingTimeInterval(-7 * 86_400 + 900),
                                                         latitude: 51.5, longitude: -0.12, horizontalAccuracy: 20)))
        old.placeName = "Costa Coffee"
        old.isNamedPlace = true

        let lookup = TransactionVisitLookup()
        XCTAssertNil(lookup.visit(for: payment("1", "Costa Coffee"), now: noon), "No visits handed over yet")

        lookup.visits = visits
        let found = try XCTUnwrap(lookup.visit(for: payment("1", "Costa Coffee"), now: noon))
        XCTAssertEqual(found.visit.id, stored.id)
        XCTAssertEqual(found.confidence, .strong)
        XCTAssertEqual(found.visit.latitude, 51.5)
        XCTAssertNil(lookup.visit(for: payment("2", "Netflix", .subscriptions), now: noon))
    }

    // MARK: Links from the widget

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    func testAWidgetRowOpensThatTransaction() throws {
        let repository = makeRepository()
        let now = Date()
        try repository.apply([payment("coffee 1", "Costa Coffee", at: now.addingTimeInterval(-3_600)),
                              payment("lunch/2", "Pret", .eatingOut, at: now.addingTimeInterval(-600))], refreshedAccountIDs: [])

        let navigation = AppNavigation()
        let router = NotificationRouter(navigation: navigation)
        var shown: [String] = []
        router.presentTransaction = { shown.append($0.id) }
        router.attach(repository: repository) {}

        XCTAssertEqual(router.handle(url: try widgetLink("lunch/2")), .transaction(id: "lunch/2"))
        XCTAssertEqual(shown, ["lunch/2"])
        XCTAssertEqual(navigation.requestedTab, .today)

        XCTAssertEqual(router.handle(url: try widgetLink("coffee 1")), .transaction(id: "coffee 1"))
        XCTAssertEqual(shown, ["lunch/2", "coffee 1"])
    }

    func testTheWholeWidgetOpensTodayWithNothingOnTop() throws {
        let navigation = AppNavigation()
        let router = NotificationRouter(navigation: navigation)
        var shown: [String] = []
        router.presentTransaction = { shown.append($0.id) }
        router.attach(repository: makeRepository()) {}

        XCTAssertEqual(router.handle(url: try XCTUnwrap(URL(string: "dayledger://today"))), .today)
        XCTAssertEqual(navigation.requestedTab, .today)

        // A transaction DayLedger no longer has (a pending one that settled under a new id).
        navigation.requestedTab = nil
        XCTAssertEqual(router.handle(url: try widgetLink("gone")), .transaction(id: "gone"))
        XCTAssertEqual(navigation.requestedTab, .today)
        XCTAssertTrue(shown.isEmpty)
    }

    func testOtherLinksAreNotTheRoutersBusiness() throws {
        let navigation = AppNavigation()
        let router = NotificationRouter(navigation: navigation)
        XCTAssertNil(router.handle(url: try XCTUnwrap(URL(string: "dayledger://auth-callback?code=abc"))))
        XCTAssertNil(router.handle(url: try XCTUnwrap(URL(string: "dayledger://truelayer-callback?transaction=1"))))
        XCTAssertNil(navigation.requestedTab)
        XCTAssertNil(router.pendingTransactionID)
    }

    func testATransactionAskedForBeforeTheDataIsReadyOpensOnceItIs() throws {
        let repository = makeRepository()
        try repository.apply([payment("1", "Costa Coffee", at: Date().addingTimeInterval(-600))], refreshedAccountIDs: [])

        let router = NotificationRouter(navigation: AppNavigation())
        var shown: [String] = []
        router.presentTransaction = { shown.append($0.id) }

        router.handle(url: try widgetLink("1"))
        XCTAssertTrue(shown.isEmpty)
        XCTAssertEqual(router.pendingTransactionID, "1")

        router.attach(repository: repository) {}
        XCTAssertEqual(shown, ["1"])
        XCTAssertNil(router.pendingTransactionID)
    }

    func testTheLatestTapWinsWhileTheDataIsNotReady() throws {
        let repository = makeRepository()
        let large = BankTransaction(id: "big", accountID: "a", merchant: "Currys", rawDescription: "CURRYS", amountMinor: 60_000,
                                    direction: .debit, bankCategory: "PURCHASE", category: .shopping,
                                    timestamp: Date().addingTimeInterval(-3_600), hasTime: true, isPending: false)
        try repository.apply([large, payment("1", "Costa Coffee", at: Date().addingTimeInterval(-600))], refreshedAccountIDs: [])

        let router = NotificationRouter(navigation: AppNavigation())
        var shown: [String] = []
        router.presentTransaction = { shown.append($0.id) }

        // A large-payment alert, then a widget row: only the row's transaction opens.
        router.handle(notificationID: NotificationRoute.largePaymentPrefix + LargePaymentAlertService.key(large))
        router.handle(url: try widgetLink("1"))
        XCTAssertNil(router.pendingTransactionKey)
        router.attach(repository: repository) {}
        XCTAssertEqual(shown, ["1"])

        // And the other way round.
        let second = NotificationRouter(navigation: AppNavigation())
        shown = []
        second.presentTransaction = { shown.append($0.id) }
        second.handle(url: try widgetLink("1"))
        second.handle(notificationID: NotificationRoute.largePaymentPrefix + LargePaymentAlertService.key(large))
        XCTAssertNil(second.pendingTransactionID)
        second.attach(repository: repository) {}
        XCTAssertEqual(shown, ["big"])
    }
}
