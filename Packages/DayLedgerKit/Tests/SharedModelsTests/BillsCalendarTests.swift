@testable import SharedModels
import XCTest

final class BillsCalendarTests: XCTestCase {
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

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, next: Date,
                         pence: Int = 1_000) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: pence,
                         occurrences: 3, lastPaid: date(1, 1), nextExpected: next)
    }

    // MARK: Occurrences

    func testMonthlyPaymentOnThe31stFallsOnTheLastDayOfShorterMonths() {
        let rent = payment("Rent", .monthly, next: date(1, 31))
        let days = BillsCalendar.occurrences(of: rent, from: day(1, 1), to: day(5, 1), calendar: calendar)
        XCTAssertEqual(days, [day(1, 31), day(2, 29), day(3, 31), day(4, 30)],
                       "Counted from the first date each time, so March goes back to the 31st")
    }

    func testDetectedMonthlyPaymentKeepsTheDayItWasLastPaid() {
        // As the detector reports it: last paid 31 January, so next expected 29 February.
        let rent = RecurringPayment(merchant: "Rent", category: .bills, cadence: .monthly, amountMinor: 90_000,
                                    occurrences: 3, lastPaid: date(1, 31), nextExpected: day(2, 29))
        let days = BillsCalendar.occurrences(of: rent, from: day(1, 1), to: day(5, 1), calendar: calendar)
        XCTAssertEqual(days, [day(2, 29), day(3, 31), day(4, 30)], "Back to the 31st in March, never 31 January again")
    }

    func testPaymentsAddsExtraOnesOnlyOnce() {
        let netflix = payment("Netflix", .monthly, next: date(4, 20))
        let domain = payment("Namecheap", .yearly, next: date(4, 25))
        let merged = BillsCalendar.payments([netflix], adding: [domain, netflix, domain])
        XCTAssertEqual(merged.map(\.merchant), ["Netflix", "Namecheap"])
    }

    func testWeeklyPaymentRepeatsEverySevenDays() {
        let gym = payment("Gym", .weekly, next: date(4, 2))
        let days = BillsCalendar.occurrences(of: gym, from: day(4, 1), to: day(5, 1), calendar: calendar)
        XCTAssertEqual(days, [day(4, 2), day(4, 9), day(4, 16), day(4, 23), day(4, 30)])
    }

    func testYearlyPaymentOnlyInItsMonth() {
        let insurance = payment("Insurance", .yearly, next: date(5, 10))
        XCTAssertEqual(BillsCalendar.occurrences(of: insurance, from: day(4, 1), to: day(5, 1), calendar: calendar), [])
        XCTAssertEqual(BillsCalendar.occurrences(of: insurance, from: day(5, 1), to: day(6, 1), calendar: calendar),
                       [day(5, 10)])
    }

    func testOccurrencesBeforeTheStartAreLeftOut() {
        let gym = payment("Gym", .weekly, next: date(3, 5))
        let days = BillsCalendar.occurrences(of: gym, from: day(4, 1), to: day(4, 15), calendar: calendar)
        XCTAssertEqual(days, [day(4, 2), day(4, 9)], "Stepped forward from a March date into April")
    }

    // MARK: Month

    func testMonthLaysOutDaysTotalsAndPayday() throws {
        let payments = [payment("Netflix", .monthly, next: date(4, 20), pence: 1_099),
                        payment("Spotify", .monthly, next: date(4, 20), pence: 1_199),
                        payment("Gym", .weekly, next: date(4, 16), pence: 500)]
        let month = try XCTUnwrap(BillsCalendar.month(containing: date(4, 10), payments: payments,
                                                      nextPayday: date(4, 26), now: date(4, 15, 9), calendar: calendar))
        XCTAssertEqual(month.month, day(4, 1))
        XCTAssertEqual(month.days.count, 30)
        XCTAssertEqual(month.leadingBlankDays, 0, "1 April 2024 was a Monday")

        let twentieth = month.days[19]
        XCTAssertEqual(twentieth.day, 20)
        XCTAssertEqual(twentieth.entries.map(\.payment.merchant), ["Spotify", "Netflix"], "Largest first")
        XCTAssertEqual(twentieth.totalMinor, 2_298)

        XCTAssertTrue(month.days[14].isToday)
        XCTAssertTrue(month.days[13].isPast)
        XCTAssertEqual(month.days.filter { !$0.entries.isEmpty }.map(\.day), [16, 20, 23, 30])
        XCTAssertEqual(month.totalMinor, 2_298 + 3 * 500)
        XCTAssertEqual(month.paymentCount, 5)
        XCTAssertEqual(month.paydays, [day(4, 26)])
        XCTAssertEqual(month.firstDayWithPayments?.day, 16)
    }

    func testDaysAlreadyGoneShowNothing() throws {
        // Overdue: expected on the 3rd and not yet seen. It shows again only at its next turn.
        let late = payment("Council tax", .monthly, next: date(4, 3), pence: 15_000)
        let month = try XCTUnwrap(BillsCalendar.month(containing: date(4, 1), payments: [late], nextPayday: nil,
                                                      now: date(4, 15), calendar: calendar))
        XCTAssertEqual(month.paymentCount, 0)
        XCTAssertNil(month.firstDayWithPayments)

        let may = try XCTUnwrap(BillsCalendar.month(containing: date(5, 1), payments: [late], nextPayday: nil,
                                                    now: date(4, 15), calendar: calendar))
        XCTAssertEqual(may.days.filter { !$0.entries.isEmpty }.map(\.day), [3])
        XCTAssertEqual(may.leadingBlankDays, 2, "1 May 2024 was a Wednesday")
    }

    func testPaydayIsProjectedIntoLaterMonths() throws {
        let june = try XCTUnwrap(BillsCalendar.month(containing: date(6, 1), payments: [], nextPayday: date(4, 26),
                                                     now: date(4, 15), calendar: calendar))
        XCTAssertEqual(june.paydays, [day(6, 26)])

        let past = try XCTUnwrap(BillsCalendar.month(containing: date(3, 1), payments: [], nextPayday: date(4, 26),
                                                     now: date(4, 15), calendar: calendar))
        XCTAssertEqual(past.paydays, [], "A month already gone has nothing expected")
        XCTAssertTrue(past.days.allSatisfy(\.isPast))
    }

    func testLeadingBlanksFollowTheFirstWeekday() throws {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let month = try XCTUnwrap(BillsCalendar.month(containing: date(4, 1), payments: [], nextPayday: nil,
                                                      now: date(4, 1), calendar: sundayFirst))
        XCTAssertEqual(month.leadingBlankDays, 1, "Monday 1 April sits in the second column when weeks start on Sunday")
    }

    func testMonthsCoverThisMonthAndTheNextTwo() {
        XCTAssertEqual(BillsCalendar.months(now: date(12, 20), calendar: calendar),
                       [day(12, 1), day(1, 1, year: 2025), day(2, 1, year: 2025)])
    }

    func testWeekdaySymbolsStartOnTheFirstWeekday() {
        var english = calendar
        english.locale = Locale(identifier: "en_GB")
        XCTAssertEqual(BillsCalendar.weekdaySymbols(calendar: english), ["M", "T", "W", "T", "F", "S", "S"])
        english.firstWeekday = 1
        XCTAssertEqual(BillsCalendar.weekdaySymbols(calendar: english).first, "S")
    }

    // MARK: Totals

    func testMonthTotalDueCountsDaysAlreadyPaidAndStillToCome() {
        // Paid on the 5th, next due on the 5th of May.
        let phone = RecurringPayment(merchant: "EE", category: .bills, cadence: .monthly, amountMinor: 2_000,
                                     occurrences: 3, lastPaid: date(4, 5), nextExpected: date(5, 5))
        // Weekly: paid on the 2nd and 9th, next on the 16th.
        let gym = RecurringPayment(merchant: "Gym", category: .health, cadence: .weekly, amountMinor: 500,
                                   occurrences: 6, lastPaid: date(4, 9), nextExpected: date(4, 16))
        XCTAssertEqual(BillsCalendar.dueDates(of: phone, inMonthContaining: date(4, 20), calendar: calendar), [day(4, 5)])
        XCTAssertEqual(BillsCalendar.dueDates(of: gym, inMonthContaining: date(4, 20), calendar: calendar),
                       [day(4, 2), day(4, 9), day(4, 16), day(4, 23), day(4, 30)])
        XCTAssertEqual(BillsCalendar.monthTotalDueMinor([phone, gym], inMonthContaining: date(4, 20), calendar: calendar),
                       2_000 + 5 * 500)
        XCTAssertEqual(BillsCalendar.monthTotalDueMinor([phone], inMonthContaining: date(5, 1), calendar: calendar), 2_000,
                       "Next month: only the payment still expected")
    }

    func testDueThisWeekRunsFromTodayToTheEndOfTheWeek() {
        // Wednesday 10 April 2024; the week ends after Sunday the 14th.
        let rent = payment("Rent", .monthly, next: date(4, 12), pence: 90_000)
        let gym = payment("Gym", .weekly, next: date(4, 10), pence: 500)
        let later = payment("Netflix", .monthly, next: date(4, 15), pence: 1_099)
        let due = BillsCalendar.dueThisWeek([rent, gym, later], now: date(4, 10, 8), calendar: calendar)
        XCTAssertEqual(due.totalMinor, 90_500)
        XCTAssertEqual(due.count, 2)
    }

    func testMonthTotalDueIsSplitIntoBillsAndSubscriptions() {
        let rent = RecurringPayment(merchant: "Rent", category: .bills, cadence: .monthly, amountMinor: 90_000,
                                    occurrences: 3, lastPaid: date(3, 25), nextExpected: date(4, 25))
        let netflix = payment("Netflix", .monthly, next: date(4, 20), pence: 1_099)
        var kinds = RegularPaymentKinds()
        XCTAssertEqual(BillsCalendar.monthTotalDueMinor([rent, netflix], kinds: kinds, inMonthContaining: date(4, 1),
                                                        calendar: calendar),
                       [.bill: 90_000, .subscription: 1_099])
        kinds.set(.bill, for: netflix)
        XCTAssertEqual(BillsCalendar.monthTotalDueMinor([rent, netflix], kinds: kinds, inMonthContaining: date(4, 1),
                                                        calendar: calendar),
                       [.bill: 91_099, .subscription: 0])
    }

    func testLeadingBlankDaysForAMonthStart() {
        XCTAssertEqual(BillsCalendar.leadingBlankDays(monthStart: day(5, 1), calendar: calendar), 2)
        XCTAssertEqual(BillsCalendar.leadingBlankDays(monthStart: day(9, 1), calendar: calendar), 6, "1 September 2024 was a Sunday")
    }
}
