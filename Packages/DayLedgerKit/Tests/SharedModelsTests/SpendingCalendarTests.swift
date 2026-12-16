@testable import SharedModels
import XCTest

final class SpendingCalendarTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2 // Monday, as in the UK
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2024) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func day(_ month: Int, _ day: Int, year: Int = 2024) -> Date {
        calendar.startOfDay(for: date(month, day, year: year))
    }

    private var counter = 0
    private func spend(_ pence: Int, on date: Date, merchant: String = "Tesco", refund: Bool = false,
                       excluded: Bool = false, transfer: Bool = false) -> BankTransaction {
        counter += 1
        return BankTransaction(id: "t\(counter)", accountID: "a", merchant: merchant, rawDescription: merchant,
                               amountMinor: pence, direction: refund ? .credit : .debit,
                               bankCategory: "PURCHASE", category: transfer ? .transfer : .groceries,
                               timestamp: date, hasTime: true, isPending: false, isExcludedFromSpending: excluded)
    }

    // MARK: Levels

    func testLevelsAreMeasuredAgainstTheTypicalDay() {
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 0, typicalDayMinor: 1_000), 0)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: -500, typicalDayMinor: 1_000), 0, "Refunds only")
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 500, typicalDayMinor: 1_000), 1)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 501, typicalDayMinor: 1_000), 2)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 1_000, typicalDayMinor: 1_000), 2)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 2_000, typicalDayMinor: 1_000), 3)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 2_001, typicalDayMinor: 1_000), 4)
        XCTAssertEqual(SpendingCalendar.level(amountMinor: 300, typicalDayMinor: nil), 2)
    }

    func testTypicalDayIsTheMedianOfSpendingDays() {
        XCTAssertNil(SpendingCalendar.typicalDayMinor([0, 0, -200]))
        XCTAssertEqual(SpendingCalendar.typicalDayMinor([0, 300, 100, 200]), 200, "Zeros don't drag it down")
        XCTAssertEqual(SpendingCalendar.typicalDayMinor([400, 100, 300, 200]), 200, "Lower middle of an even count")
        XCTAssertEqual(SpendingCalendar.typicalDayMinor([100, 100, 90_000]), 100, "One big shop doesn't move it")
    }

    // MARK: Months

    func testMonthsRunFromTheFirstPaymentToThisMonth() {
        XCTAssertEqual(SpendingCalendar.months(earliest: date(10, 20), now: date(12, 3), calendar: calendar),
                       [day(10, 1), day(11, 1), day(12, 1)])
        XCTAssertEqual(SpendingCalendar.months(earliest: nil, now: date(12, 3), calendar: calendar), [day(12, 1)])
    }

    func testMonthShadesDaysAndMarksNoSpendDays() throws {
        let transactions = [
            spend(1_000, on: date(4, 2)),
            spend(1_000, on: date(4, 3)),
            spend(500, on: date(4, 3, 18)), // Same day: 15.00
            spend(5_000, on: date(4, 4)),
            spend(300, on: date(4, 5)),
            spend(300, on: date(4, 6), refund: true), // Refund only: nothing spent
            spend(9_999, on: date(4, 7), excluded: true),
            spend(9_999, on: date(4, 8), transfer: true),
            spend(700, on: date(3, 31)), // Another month
        ]
        let month = try XCTUnwrap(SpendingCalendar.month(containing: date(4, 10), transactions: transactions,
                                                         earliest: date(3, 31), now: date(4, 10), calendar: calendar))
        XCTAssertEqual(month.month, day(4, 1))
        XCTAssertEqual(month.days.count, 30)
        XCTAssertEqual(month.leadingBlankDays, 0, "1 April 2024 was a Monday")
        XCTAssertEqual(month.typicalDayMinor, 1_000, "Median of 3.00, 10.00, 15.00 and 50.00")

        let amounts = month.days.prefix(10).map(\.amountMinor)
        XCTAssertEqual(amounts, [0, 1_000, 1_500, 5_000, 300, -300, 0, 0, 0, 0])
        XCTAssertEqual(month.days.prefix(6).map(\.level), [0, 2, 3, 4, 1, 0])
        XCTAssertEqual(month.days.filter(\.isNoSpend).map(\.day), [1, 6, 7, 8, 9],
                       "Today (the 10th) is still going, and later days haven't happened")
        XCTAssertEqual(month.noSpendCount, 5)
        XCTAssertEqual(month.spendingDayCount, 4)
        XCTAssertEqual(month.totalMinor, 7_500)
        XCTAssertEqual(month.biggestDay?.day, 4)
        XCTAssertTrue(month.days[9].isToday)
        XCTAssertTrue(month.days[10].isFuture)
        XCTAssertFalse(month.days[10].isNoSpend)
    }

    func testDaysBeforeTheFirstPaymentAreNotNoSpendDays() throws {
        let transactions = [spend(800, on: date(4, 15))]
        let month = try XCTUnwrap(SpendingCalendar.month(containing: date(4, 1), transactions: transactions,
                                                         earliest: date(4, 15), now: date(4, 20), calendar: calendar))
        XCTAssertTrue(month.days[0].isBeforeHistory)
        XCTAssertFalse(month.days[13].isNoSpend, "14 April is before anything DayLedger has")
        XCTAssertFalse(month.days[14].isBeforeHistory)
        XCTAssertEqual(month.days.filter(\.isNoSpend).map(\.day), [16, 17, 18, 19])
    }

    func testAPastMonthHasNoFutureDays() throws {
        let month = try XCTUnwrap(SpendingCalendar.month(containing: date(2, 10), transactions: [spend(100, on: date(2, 29))],
                                                         earliest: date(1, 1), now: date(4, 20), calendar: calendar))
        XCTAssertEqual(month.days.count, 29)
        XCTAssertFalse(month.days.contains(where: \.isFuture))
        XCTAssertEqual(month.noSpendCount, 28)
    }

    func testPaymentsOnADayAreItsSpendingAndRefundsLatestFirst() {
        let morning = spend(400, on: date(4, 3, 9), merchant: "Pret")
        let evening = spend(1_200, on: date(4, 3, 19), merchant: "Dishoom")
        let refund = spend(200, on: date(4, 3, 13), merchant: "Boots", refund: true)
        let transfer = spend(5_000, on: date(4, 3, 14), transfer: true)
        let otherDay = spend(900, on: date(4, 4, 9))
        let payments = SpendingCalendar.payments(on: day(4, 3), in: [morning, evening, refund, transfer, otherDay],
                                                 calendar: calendar)
        XCTAssertEqual(payments.map(\.merchant), ["Dishoom", "Boots", "Pret"])
    }

    func testMonthsReachBackToAMonthOpenedBeforeTheFirstPayment() {
        XCTAssertEqual(SpendingCalendar.months(earliest: date(11, 20), including: day(10, 1), now: date(12, 3),
                                               calendar: calendar),
                       [day(10, 1), day(11, 1), day(12, 1)])
    }

    func testDaysStayAtMidnightWhenAClockChangeSkipsIt() throws {
        // Havana's clocks went forward at midnight on 8 March 2026: that day starts at 01:00.
        var havana = Calendar(identifier: .gregorian)
        havana.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Havana"))
        let lunch = try XCTUnwrap(havana.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 13)))
        let month = try XCTUnwrap(SpendingCalendar.month(containing: lunch, transactions: [spend(1_250, on: lunch)],
                                                         earliest: lunch, now: lunch, calendar: havana))
        XCTAssertEqual(month.days.count, 31)
        XCTAssertEqual(month.days.map(\.day), Array(1...31))
        XCTAssertEqual(month.days[19].amountMinor, 1_250)
        XCTAssertEqual(month.totalMinor, 1_250)
        XCTAssertTrue(month.days.allSatisfy { $0.date == havana.startOfDay(for: $0.date) })
    }
}
