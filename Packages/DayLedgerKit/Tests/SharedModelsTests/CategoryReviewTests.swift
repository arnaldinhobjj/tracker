@testable import SharedModels
import XCTest

final class CategoryReviewTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Wednesday 15 March 2023, mid-afternoon.
    private var now: Date { date(2023, 3, 15, hour: 15) }

    private func tx(_ id: String, _ category: SpendCategory = .shopping, on day: Date? = nil, merchant: String? = nil,
                    direction: TransactionDirection = .debit, userCategory: SpendCategory? = nil) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant ?? "Shop \(id)", rawDescription: "SHOP", amountMinor: 500,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: day ?? now, hasTime: true, isPending: false, userCategory: userCategory)
    }

    private func reason(_ transaction: BankTransaction, skipped: Set<String> = []) -> CategoryReviewQueue.Reason? {
        CategoryReviewQueue.reason(for: transaction, skippedIDs: skipped, now: now, calendar: calendar)
    }

    // MARK: What needs a look

    func testRecentPaymentsAreNewForTwoWeeks() {
        XCTAssertEqual(reason(tx("today")), .new)
        // 14 days, today included: 2 March is the first of them.
        XCTAssertEqual(reason(tx("edge", on: date(2023, 3, 2, hour: 0))), .new)
        XCTAssertNil(reason(tx("old", on: date(2023, 3, 1, hour: 23))))
    }

    func testUnsortedPaymentsAreOfferedForNinetyDays() {
        XCTAssertEqual(reason(tx("recent", .other)), .unsorted)
        // 90 days, today included: 16 December is the first of them.
        XCTAssertEqual(reason(tx("edge", .other, on: date(2022, 12, 16, hour: 0))), .unsorted)
        XCTAssertNil(reason(tx("old", .other, on: date(2022, 12, 15, hour: 23))))
        XCTAssertNil(reason(tx("sorted", .groceries, on: date(2023, 1, 10))), "A sorted payment is only new for two weeks")
    }

    func testOnlyUnreviewedPaymentsAreOffered() {
        XCTAssertNil(reason(tx("in", direction: .credit)), "Money in isn't a payment")
        XCTAssertNil(reason(tx("transfer", .transfer)))
        XCTAssertNil(reason(tx("chosen", .groceries, userCategory: .groceries)), "Confirmed or changed already")
        XCTAssertNil(reason(tx("chosenOther", .other, userCategory: .other)), "Other, but the user said so")
        XCTAssertNil(reason(tx("skipped"), skipped: ["skipped"]))
        XCTAssertNil(reason(tx("future", on: date(2023, 3, 16, hour: 0))), "Tomorrow's date isn't here yet")
        XCTAssertEqual(reason(tx("cash", .cash)), .new)
    }

    func testTheQueueIsNewestFirstAndCapped() {
        let transactions = [
            tx("a", on: date(2023, 3, 10)),
            tx("b", .other, on: date(2023, 2, 1)),
            tx("c", on: date(2023, 3, 14)),
            tx("d", on: date(2023, 1, 1)),
            tx("e", direction: .credit),
            tx("f", on: date(2023, 3, 14)),
        ]
        let queue = CategoryReviewQueue.queue(from: transactions, now: now, calendar: calendar)
        XCTAssertEqual(queue.map(\.id), ["f", "c", "a", "b"])
        XCTAssertEqual(CategoryReviewQueue.queue(from: transactions, skippedIDs: ["c"], now: now, calendar: calendar).map(\.id),
                       ["f", "a", "b"])
        XCTAssertEqual(CategoryReviewQueue.queue(from: transactions, now: now, calendar: calendar, limit: 2).map(\.id), ["f", "c"])
        XCTAssertEqual(CategoryReviewQueue.queue(from: transactions, now: now, calendar: calendar, limit: 0), [])
    }

    func testFetchingFromTheEarliestDateCoversTheWholeQueue() {
        let earliest = CategoryReviewQueue.earliestDate(now: now, calendar: calendar)
        XCTAssertEqual(earliest, date(2022, 12, 16, hour: 0))
        XCTAssertNil(reason(tx("before", .other, on: earliest.addingTimeInterval(-1))))
        XCTAssertNotNil(reason(tx("at", .other, on: earliest)))
    }

    // MARK: The stack

    func testTheDeckCountsWhatIsDone() {
        var deck = CategoryReviewDeck([tx("1"), tx("2"), tx("3")])
        XCTAssertEqual(deck.current?.id, "1")
        XCTAssertEqual(deck.next?.id, "2")
        XCTAssertEqual(deck.position, 1)
        XCTAssertEqual(deck.total, 3)
        XCTAssertEqual(deck.progress, 0)

        deck.remove(ids: ["1"])
        XCTAssertEqual(deck.current?.id, "2")
        XCTAssertEqual(deck.doneCount, 1)
        XCTAssertEqual(deck.position, 2)

        deck.remove(ids: ["2", "3"])
        XCTAssertTrue(deck.isFinished)
        XCTAssertNil(deck.current)
        XCTAssertNil(deck.next)
        XCTAssertNil(deck.position)
        XCTAssertEqual(deck.progress, 1)
    }

    func testAnEmptyDeckIsFinished() {
        let deck = CategoryReviewDeck()
        XCTAssertTrue(deck.isFinished)
        XCTAssertEqual(deck.progress, 1)
        XCTAssertEqual(deck.othersFromCurrentMerchant, [])
    }

    func testOthersFromTheSameMerchantIgnoreCaseAndSpacing() {
        let deck = CategoryReviewDeck([
            tx("1", merchant: "Pure Gym"), tx("2", merchant: "Tesco"), tx("3", merchant: " pure  gym"), tx("4", merchant: "PURE GYM"),
        ])
        XCTAssertEqual(deck.othersFromCurrentMerchant.map(\.id), ["3", "4"])
    }

    func testPuttingBackUndoesTheLastStep() {
        let all = [tx("1"), tx("2"), tx("3")]
        var deck = CategoryReviewDeck(all)
        deck.remove(ids: ["1", "3"])
        XCTAssertEqual(deck.doneCount, 2)

        deck.putBack([all[0], all[2]])
        XCTAssertEqual(deck.remaining.map(\.id), ["1", "3", "2"])
        XCTAssertEqual(deck.doneCount, 0)
        XCTAssertEqual(deck.total, 3)

        deck.putBack([all[0]])
        XCTAssertEqual(deck.remaining.count, 3, "Nothing is in the stack twice")
    }

    // MARK: Skipped payments

    func testSkipsKeepTheNewestAndDropRepeats() {
        var skips = ReviewSkips(["a", "b", "a", ""])
        XCTAssertEqual(skips.ids, ["a", "b"])
        skips.add("c")
        skips.add("b")
        XCTAssertEqual(skips.ids, ["b", "c", "a"])
        XCTAssertTrue(skips.contains("a"))
        skips.remove("a")
        XCTAssertEqual(skips.idSet, ["b", "c"])

        var many = ReviewSkips()
        for index in 0..<(ReviewSkips.limit + 10) { many.add("id\(index)") }
        XCTAssertEqual(many.ids.count, ReviewSkips.limit)
        XCTAssertEqual(many.ids.first, "id\(ReviewSkips.limit + 9)")
        XCTAssertFalse(many.contains("id0"))
    }
}
