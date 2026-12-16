import Foundation
import XCTest
@testable import SharedModels

final class PinnedCategoriesTests: XCTestCase {
    func testUpToThreeInOrderWithoutRepeats() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PinnedCategoriesTests.\(UUID().uuidString)"))
        var pinned: [SpendCategory] = []
        XCTAssertTrue(PinnedCategories.toggle(.coffee, in: &pinned))
        XCTAssertTrue(PinnedCategories.toggle(.groceries, in: &pinned))
        XCTAssertTrue(PinnedCategories.toggle(.transport, in: &pinned))
        XCTAssertFalse(PinnedCategories.toggle(.travel, in: &pinned), "A fourth isn't pinned")
        XCTAssertTrue(PinnedCategories.toggle(.groceries, in: &pinned))
        XCTAssertEqual(pinned, [.coffee, .transport])
        PinnedCategories.save(pinned + [.coffee], to: defaults)
        XCTAssertEqual(PinnedCategories.load(from: defaults), [.coffee, .transport])
    }

    func testUnknownAndDeletedCategoriesAreDropped() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PinnedCategoriesTests.\(UUID().uuidString)"))
        defaults.set(["custom-gone", "nonsense", "health"], forKey: PinnedCategories.storageKey)
        XCTAssertEqual(PinnedCategories.load(from: defaults), [.health])
    }

    func testBudgetBarsAndLastMonthBars() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 33_000, rolledOverMinor: 5_000)]
        let bars = PinnedCategories.bars(
            pinned: [.groceries, .coffee, .travel],
            statuses: statuses,
            thisMonth: [CategorySpend(category: .groceries, amountMinor: 33_000), CategorySpend(category: .coffee, amountMinor: 1_500)],
            lastMonth: [CategorySpend(category: .coffee, amountMinor: 3_000)]
        )
        XCTAssertEqual(bars.map(\.category), [.groceries, .coffee, .travel])
        XCTAssertEqual(bars[0], .init(category: .groceries, spentMinor: 33_000, comparedMinor: 30_000, isBudget: true))
        XCTAssertTrue(bars[0].isOver)
        XCTAssertEqual(bars[0].fraction, 1)
        XCTAssertEqual(bars[1], .init(category: .coffee, spentMinor: 1_500, comparedMinor: 3_000, isBudget: false))
        XCTAssertEqual(bars[1].fraction, 0.5)
        XCTAssertEqual(bars[2].fraction, 0, "Nothing this month or last")
        XCTAssertFalse(bars[2].isOver)
    }
}
