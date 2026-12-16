@testable import SharedModels
import XCTest

final class SpendingMapTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func visit(_ id: String, _ lat: Double, _ lon: Double, name: String? = nil, daysAgo: Double = 1) -> PlaceVisit {
        PlaceVisit(id: id, arrival: now.addingTimeInterval(-daysAgo * 86_400), departure: nil, latitude: lat, longitude: lon,
                   placeName: name, isNamedPlace: name != nil)
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory = .coffee,
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: category == .transfer ? "TRANSFER" : "PURCHASE", category: category,
                        timestamp: now, hasTime: true, isPending: false, isExcludedFromSpending: excluded)
    }

    func testPinsSumSpendingAtEachPlaceBiggestFirstAndScaleToTheLargest() {
        let visits = [visit("v1", 51.5074, -0.1278, name: "Costa Coffee"), visit("v2", 51.5075, -0.1279),
                      visit("v3", 51.6000, -0.2000, name: "Tesco")]
        let matches = ["v1": [tx("t1", "Costa", 300)], "v2": [tx("t2", "Costa", 500)],
                       "v3": [tx("t3", "Tesco", 4_000, .groceries)]]
        let pins = SpendingMap.pins(visits: visits, matches: matches, since: now.addingTimeInterval(-30 * 86_400))
        XCTAssertEqual(pins.map(\.name), ["Tesco", "Costa Coffee"])
        XCTAssertEqual(pins.map(\.totalMinor), [4_000, 800], "Two visits ~10 m apart are one place")
        XCTAssertEqual(pins.map(\.paymentCount), [1, 2])
        XCTAssertEqual(pins.map(\.scale), [1, 0.2])
        XCTAssertEqual(pins.last?.merchant, "Costa")
        XCTAssertEqual(pins.last?.latitude ?? 0, 51.50745, accuracy: 0.000001)
    }

    func testAPaymentMatchedToTwoVisitsCountsOnce() {
        let shared = tx("t1", "Pret", 650)
        let pins = SpendingMap.pins(visits: [visit("v1", 51.5, -0.1, name: "Pret"), visit("v2", 51.5, -0.1, name: "Pret")],
                                    matches: ["v1": [shared], "v2": [shared]], since: .distantPast)
        XCTAssertEqual(pins.first?.totalMinor, 650)
    }

    func testTransfersExcludedPaymentsAndFullyRefundedPlacesAreLeftOut() {
        let visits = [visit("v1", 51.5, -0.1, name: "Bank"), visit("v2", 51.6, -0.1, name: "Shop"), visit("v3", 51.7, -0.1, name: "Gym")]
        let matches = ["v1": [tx("t1", "Me", 10_000, .transfer)],
                       "v2": [tx("t2", "Shop", 2_000, .shopping), tx("t3", "Shop", 2_000, .shopping, direction: .credit)],
                       "v3": [tx("t4", "Gym", 3_000, .health, excluded: true)]]
        XCTAssertTrue(SpendingMap.pins(visits: visits, matches: matches, since: .distantPast).isEmpty)
    }

    func testOnlyVisitsSinceTheStartCount() {
        let pins = SpendingMap.pins(visits: [visit("old", 51.5, -0.1, name: "Old", daysAgo: 40), visit("new", 51.6, -0.1, name: "New")],
                                    matches: ["old": [tx("t1", "A", 100)], "new": [tx("t2", "B", 100)]],
                                    since: now.addingTimeInterval(-Double(SpendingMap.days) * 86_400))
        XCTAssertEqual(pins.map(\.name), ["New"])
    }

    func testAPlaceWithoutANameTakesItsTopMerchant() {
        let pins = SpendingMap.pins(visits: [visit("v1", 51.5, -0.1)],
                                    matches: ["v1": [tx("t1", "Greggs", 300), tx("t2", "Boots", 900, .health)]], since: .distantPast)
        XCTAssertEqual(pins.first?.name, "Boots")
        XCTAssertEqual(pins.first?.merchant, "Boots")
    }
}
