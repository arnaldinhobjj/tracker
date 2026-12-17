import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class HistoryFiltersTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "history-filters-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, daysAgo: Int = 0) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)), hasTime: true, isPending: false)
    }

    private func makeModel() throws -> HistoryViewModel {
        let repository = makeRepository()
        try repository.apply([
            tx("1", "Café Nero", 320, .coffee),
            tx("2", "Tesco", 6_250, .groceries, daysAgo: 1),
            tx("3", "Costa Coffee", 1_340, .coffee, daysAgo: 2),
            tx("4", "IKEA", 24_900, .home, daysAgo: 40),
            tx("5", "Tesco", 850, .groceries, daysAgo: 400),
        ], refreshedAccountIDs: [])
        let model = HistoryViewModel(repository: repository, recentStore: RecentSearchStore(defaults: defaults))
        model.reload()
        return model
    }

    private func ids(_ model: HistoryViewModel) -> [String] {
        model.days.flatMap(\.transactions).map(\.id)
    }

    func testAmountAndDateChipsNarrowTheList() throws {
        let model = try makeModel()
        // Unfiltered, the list starts with its first page (the last 3 months); filters search everything.
        XCTAssertEqual(ids(model), ["1", "2", "3", "4"])
        XCTAssertFalse(model.isFiltering)

        model.amountRange = .under10
        XCTAssertEqual(ids(model), ["1", "5"])
        XCTAssertTrue(model.isFiltering)

        model.dateRange = .last7Days
        XCTAssertEqual(ids(model), ["1"], "Both chips must pass")

        model.amountRange = nil
        XCTAssertEqual(ids(model), ["1", "2", "3"])

        model.dateRange = .last90Days
        model.amountRange = .over100
        XCTAssertEqual(ids(model), ["4"])
    }

    func testChipsCombineWithTheCategoryAndTheSearch() throws {
        let model = try makeModel()
        model.category = .coffee
        model.amountRange = .from10To50
        XCTAssertEqual(ids(model), ["3"])
        XCTAssertEqual(model.filter.activeCount, 2)

        model.category = nil
        model.amountRange = nil
        model.search = "tesco"
        XCTAssertEqual(ids(model), ["2", "5"])
        model.dateRange = .last7Days
        XCTAssertEqual(ids(model), ["2"], "The search and the chip both apply")
    }

    func testClearingTheChipsKeepsTheSearch() throws {
        let model = try makeModel()
        model.search = "tesco"
        model.category = .groceries
        model.amountRange = .from50To100
        model.dateRange = .last7Days
        XCTAssertEqual(ids(model), ["2"])

        model.clearFilters()
        XCTAssertFalse(model.filter.isActive)
        XCTAssertEqual(model.search, "tesco")
        XCTAssertEqual(ids(model), ["2", "5"])
        XCTAssertTrue(model.isFiltering, "Still searching")
    }

    func testSearchesAreRememberedNewestFirstAndSurviveANewScreen() throws {
        let model = try makeModel()
        XCTAssertEqual(model.recentSearches, [])

        model.search = "tesco"
        model.rememberSearch()
        model.search = "  Coffee "
        model.rememberSearch()
        model.search = "TESCO"
        model.rememberSearch()
        model.search = ""
        model.rememberSearch()
        XCTAssertEqual(model.recentSearches, ["TESCO", "Coffee"], "Repeats move up; blank searches aren't kept")

        let reopened = HistoryViewModel(repository: makeRepository(), recentStore: RecentSearchStore(defaults: defaults))
        XCTAssertEqual(reopened.recentSearches, ["TESCO", "Coffee"])
        XCTAssertEqual(defaults.stringArray(forKey: RecentSearchStore.key), ["TESCO", "Coffee"])
    }

    func testClearingRecentSearchesRemovesThemFromTheDevice() throws {
        let model = try makeModel()
        model.search = "tesco"
        model.rememberSearch()
        model.clearRecentSearches()
        XCTAssertEqual(model.recentSearches, [])
        XCTAssertNil(defaults.object(forKey: RecentSearchStore.key))
    }
}
