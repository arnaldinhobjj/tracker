@testable import SharedModels
import XCTest

final class PaydayForecastTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func day(_ month: Int, _ day: Int) -> Date { calendar.startOfDay(for: date(month, day)) }

    private func spend(_ merchant: String, _ pence: Int, _ at: Date, currency: String = "GBP",
                       category: SpendCategory = .groceries, direction: TransactionDirection = .debit,
                       bankCategory: String = "PURCHASE", pending: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        currency: currency, direction: direction, bankCategory: bankCategory, category: category,
                        timestamp: at, hasTime: true, isPending: pending)
    }

    private func balances(_ totalMinor: Int, currency: String = "GBP", available: Int? = nil) -> BalancesSummary {
        let account = AccountBalance(accountID: "a", connectionID: "c", name: "Current account", providerName: "Bank",
                                     kind: .account, currency: currency, currentMinor: totalMinor, availableMinor: available,
                                     updatedAt: date(6, 30, 9))
        return BalancesSummary(balances: [account], totalMinor: totalMinor, currency: currency, otherCurrencyCount: 0,
                               trend: [], changeMinor: nil, updatedAt: account.updatedAt)
    }

    /// £10 of groceries every day from `from` up to (not including) `to`.
    private func everyDay(from: Date, to: Date, pence: Int = 1_000) -> [BankTransaction] {
        var result: [BankTransaction] = []
        var current = from
        while current < to {
            result.append(spend("Tesco", pence, calendar.date(byAdding: .hour, value: 12, to: current)!))
            current = calendar.date(byAdding: .day, value: 1, to: current)!
        }
        return result
    }

    private let now = Calendar(identifier: .gregorian).date(from: DateComponents(
        timeZone: TimeZone(identifier: "Europe/London"), year: 2026, month: 7, day: 1, hour: 10))!

    // MARK: When it's shown

    func testNoForecastWithoutBalancesPaydayOrHistory() {
        let history = everyDay(from: day(4, 1), to: day(7, 1))
        XCTAssertNil(PaydayForecast.make(balances: .empty, payments: [], nextPayday: day(7, 25), transactions: history,
                                         firstDay: day(4, 1), now: now, calendar: calendar), "No balances")
        XCTAssertNil(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: nil, transactions: history,
                                         firstDay: day(4, 1), now: now, calendar: calendar), "No payday")
        XCTAssertNil(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 1), transactions: history,
                                         firstDay: day(4, 1), now: now, calendar: calendar), "Payday is today")
        XCTAssertNil(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 25), transactions: history,
                                         firstDay: day(6, 20), now: now, calendar: calendar), "Under three weeks of history")
        XCTAssertNil(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 25), transactions: history,
                                         firstDay: nil, now: now, calendar: calendar), "No history at all")
    }

    // MARK: The figures

    func testSteadySpendingGivesANarrowRange() throws {
        let history = everyDay(from: day(4, 1), to: day(7, 1))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.days, 10, "1 July up to 10 July")
        XCTAssertEqual(forecast.historyDays, 90)
        XCTAssertEqual(forecast.spendLikelyMinor, 10_000)
        XCTAssertEqual(forecast.spendLowMinor, 10_000)
        XCTAssertEqual(forecast.spendHighMinor, 10_000)
        XCTAssertEqual(forecast.basis, .stretches(count: 81))
        XCTAssertEqual(forecast.likelyMinor, 90_000)
        XCTAssertEqual(forecast.outlook, .comfortable)
    }

    func testRegularPaymentsDueBeforePaydayAreTakenOffOnceAndNotCountedAsEverydaySpending() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        // Netflix, paid on the 5th each month: in the history, and due again on 5 July.
        history += [day(4, 5), day(5, 5), day(6, 5)].map { spend("Netflix", 1_099, calendar.date(byAdding: .hour, value: 6, to: $0)!) }
        let netflix = RecurringPayment(merchant: "Netflix", category: .subscriptions, cadence: .monthly, amountMinor: 1_099,
                                       occurrences: 3, lastPaid: date(6, 5), nextExpected: day(7, 5))
        // The gym on the 20th, after payday: not counted.
        let gym = RecurringPayment(merchant: "PureGym", category: .health, cadence: .monthly, amountMinor: 2_499,
                                   occurrences: 3, lastPaid: date(6, 20), nextExpected: day(7, 20))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [netflix, gym], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.map(\.merchant), ["Netflix"])
        XCTAssertEqual(forecast.payments.first?.date, day(7, 5))
        XCTAssertEqual(forecast.paymentsMinor, 1_099)
        XCTAssertEqual(forecast.spendLikelyMinor, 10_000, "Netflix in the history isn't everyday spending")
        XCTAssertEqual(forecast.likelyMinor, 100_000 - 1_099 - 10_000)
    }

    func testAWeeklyPaymentIsTakenOffEachTimeItIsDue() throws {
        let history = everyDay(from: day(4, 1), to: day(7, 1))
        let cleaner = RecurringPayment(merchant: "Cleaner", category: .bills, cadence: .weekly, amountMinor: 3_000,
                                       occurrences: 8, lastPaid: date(6, 26), nextExpected: day(7, 3))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [cleaner], nextPayday: day(7, 25),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.map(\.date), [day(7, 3), day(7, 10), day(7, 17), day(7, 24)])
        XCTAssertEqual(forecast.paymentsMinor, 12_000)
    }

    func testARegularPaymentInAnotherCurrencyIsNotTakenOff() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history += [day(4, 5), day(5, 5), day(6, 5)].map { spend("Canal+", 1_499, calendar.date(byAdding: .hour, value: 6, to: $0)!, currency: "EUR") }
        let canal = RecurringPayment(merchant: "Canal+", category: .subscriptions, cadence: .monthly, amountMinor: 1_499,
                                     occurrences: 3, lastPaid: date(6, 5), nextExpected: day(7, 5))
        // A yearly payment with nothing in the last 90 days is kept: nothing says it's another currency.
        let domain = RecurringPayment(merchant: "Namecheap", category: .bills, cadence: .yearly, amountMinor: 1_200,
                                      occurrences: 2, lastPaid: date(7, 8), nextExpected: day(7, 8))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [canal, domain], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.map(\.merchant), ["Namecheap"])
    }

    func testUnevenSpendingWidensTheRangeAroundTheMiddleStretch() throws {
        // £10 a day, plus a £200 shop every other Saturday.
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        var saturday = day(4, 4)
        while saturday < day(7, 1) {
            history.append(spend("IKEA", 20_000, calendar.date(byAdding: .hour, value: 14, to: saturday)!))
            saturday = calendar.date(byAdding: .day, value: 14, to: saturday)!
        }
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 8),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.days, 7)
        XCTAssertEqual(forecast.spendLowMinor, 7_000, "A week without the big shop")
        XCTAssertEqual(forecast.spendHighMinor, 27_000, "A week with it")
        XCTAssertLessThan(forecast.lowMinor, forecast.likelyMinor + 1)
        XCTAssertLessThan(forecast.likelyMinor, forecast.highMinor + 1)
        XCTAssertEqual(forecast.highMinor, 100_000 - 7_000)
        XCTAssertEqual(forecast.lowMinor, 100_000 - 27_000)
    }

    func testRefundsIncomeTransfersAndOtherCurrenciesAreLeftOutOfEverydaySpending() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history.append(spend("Northwind Salary", 250_000, date(6, 25), category: .income, direction: .credit, bankCategory: "CREDIT"))
        history.append(spend("To savings", 50_000, date(6, 26), category: .transfer))
        history.append(spend("Hotel Paris", 40_000, date(6, 10), currency: "EUR"))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.spendHighMinor, 10_000)
    }

    func testTodaysSpendingIsLeftOutOfTheHistoryBecauseTheBalanceAlreadyHasIt() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history.append(spend("Big shop", 90_000, date(7, 1, 9)))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.spendHighMinor, 10_000)
    }

    func testShortHistoryUsesTheAverageDay() throws {
        // 30 days of history and a payday 25 days away: only 6 stretches, so the average day is used.
        let history = everyDay(from: day(6, 1), to: day(7, 1))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(30_000), payments: [], nextPayday: day(7, 26),
                                                         transactions: history, firstDay: day(6, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.basis, .dailyAverage)
        XCTAssertEqual(forecast.historyDays, 30)
        XCTAssertEqual(forecast.spendLikelyMinor, 25_000)
        XCTAssertEqual(forecast.spendLowMinor, 25_000, "Every day was the same")
        XCTAssertEqual(forecast.outlook, .comfortable)
    }

    func testOutlook() {
        func forecast(start: Int, low: Int, likely: Int, high: Int) -> PaydayForecast {
            PaydayForecast(payday: day(7, 25), days: 24, currency: "GBP", startMinor: start, balancesUpdatedAt: nil, payments: [],
                           spendLowMinor: low, spendLikelyMinor: likely, spendHighMinor: high, historyDays: 90, basis: .dailyAverage)
        }
        XCTAssertEqual(forecast(start: 50_000, low: 20_000, likely: 30_000, high: 40_000).outlook, .comfortable)
        XCTAssertEqual(forecast(start: 35_000, low: 20_000, likely: 30_000, high: 40_000).outlook, .tight)
        XCTAssertEqual(forecast(start: 25_000, low: 20_000, likely: 30_000, high: 40_000).outlook, .short)
    }

    // MARK: Counted once

    private var netflix: RecurringPayment {
        RecurringPayment(merchant: "Netflix", category: .subscriptions, cadence: .monthly, amountMinor: 1_099,
                         occurrences: 3, lastPaid: date(6, 3), nextExpected: day(7, 3))
    }

    func testARegularPaymentAlreadyPendingIsNotExpectedAgain() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        // Due on the 3rd, but already pending from this morning.
        history.append(spend("Netflix", 1_099, date(7, 1, 7), category: .subscriptions, pending: true))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [netflix], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertTrue(forecast.payments.isEmpty)
    }

    func testAnEarlierPaymentFromTheSameMerchantDoesNotCountAsThisOne() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history.append(spend("Netflix", 1_099, date(6, 3, 7), category: .subscriptions))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [netflix], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.map(\.date), [day(7, 3)])
    }

    func testPendingPaymentsAreTakenOffOnlyWhenTheBalanceLeavesThemOut() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history.append(spend("Argos", 5_000, date(6, 30, 18), category: .shopping, pending: true))
        func forecast(current: Int, available: Int?) throws -> PaydayForecast {
            try XCTUnwrap(PaydayForecast.make(balances: balances(current, available: available), payments: [], nextPayday: day(7, 11),
                                              transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        }
        XCTAssertEqual(try forecast(current: 100_000, available: 95_000).pendingNotInBalanceMinor, 5_000,
                       "Available is lower by the pending £50: current leaves it out")
        XCTAssertEqual(try forecast(current: 95_000, available: 95_000).pendingNotInBalanceMinor, 0, "Already in the balance")
        XCTAssertEqual(try forecast(current: 100_000, available: 150_000).pendingNotInBalanceMinor, 0,
                       "Available includes an overdraft: nothing says the payment is left out")
        XCTAssertEqual(try forecast(current: 100_000, available: nil).pendingNotInBalanceMinor, 0)
        let left = try forecast(current: 100_000, available: 95_000)
        XCTAssertEqual(left.likelyMinor, 100_000 - 5_000 - 10_000)
    }

    func testSpendingAlreadyMadeTodayComesOffTheSpendingStillToCome() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        history.append(spend("Pret", 600, date(7, 1, 9)))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.spentTodayMinor, 600)
        XCTAssertEqual(forecast.spendLikelyMinor, 10_000, "The usual figure stays as it was")
        XCTAssertEqual(forecast.toSpendLikelyMinor, 9_400)
        XCTAssertEqual(forecast.likelyMinor, 100_000 - 9_400)
    }

    func testOnePendingChargeCountsForOnlyOnePlanAtTheSameMerchant() throws {
        let history = everyDay(from: day(4, 1), to: day(7, 1))
            + [spend("Apple", 299, date(7, 1, 7), category: .subscriptions, pending: true)]
        // Two plans at Apple, both due on the 3rd: the pending £2.99 is the iCloud one.
        let icloud = RecurringPayment(merchant: "Apple", category: .subscriptions, cadence: .monthly, amountMinor: 299,
                                      occurrences: 3, lastPaid: date(6, 3), nextExpected: day(7, 3))
        let music = RecurringPayment(merchant: "Apple", category: .subscriptions, cadence: .monthly, amountMinor: 1_099,
                                     occurrences: 3, lastPaid: date(6, 3), nextExpected: day(7, 3))
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [icloud, music], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.map(\.amountMinor), [1_099])
    }

    func testOnePendingChargeCountsForOnlyOneOfTwoStreams() throws {
        let history = everyDay(from: day(4, 1), to: day(7, 1))
            + [spend("Netflix", 1_099, date(7, 1, 7), category: .subscriptions, pending: true)]
        // The same plan found twice (say once as monthly from a longer history): one charge, one occurrence.
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [netflix, netflix], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payments.count, 1)
    }

    // MARK: Income

    func testIncomeInAnotherCurrencyIsNotAdded() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        for month in 4...6 {
            history.append(spend("Payroll DE", 8_000, date(month, 5, 6), currency: "EUR", category: .income,
                                 direction: .credit, bankCategory: "CREDIT"))
        }
        XCTAssertTrue(PaydayForecast.regularIncome(history, currency: "GBP", now: now, calendar: calendar).isEmpty)
        let euro = try XCTUnwrap(PaydayForecast.regularIncome(history, now: now, calendar: calendar).first)
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], income: [euro], nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertTrue(forecast.income.isEmpty, "A stream only seen in euros isn't added to a sterling balance")
    }

    func testRegularIncomeBeforePaydayIsAddedButThePayItselfIsNot() throws {
        var history = everyDay(from: day(4, 1), to: day(7, 1))
        for month in 4...6 {
            history.append(spend("Northwind Salary", 250_000, date(month, 25, 6), category: .income, direction: .credit, bankCategory: "CREDIT"))
        }
        // Child benefit every week on a Monday.
        var monday = day(4, 6)
        while monday < day(7, 1) {
            history.append(spend("HMRC Child Benefit", 2_660, calendar.date(byAdding: .hour, value: 6, to: monday)!,
                                 category: .income, direction: .credit, bankCategory: "CREDIT"))
            monday = calendar.date(byAdding: .day, value: 7, to: monday)!
        }
        let income = PaydayForecast.regularIncome(history, now: now, calendar: calendar)
        XCTAssertEqual(income.map(\.merchant), ["HMRC Child Benefit"])

        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), payments: [], income: income, nextPayday: day(7, 11),
                                                         transactions: history, firstDay: day(4, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.income.map(\.date), [day(7, 6)])
        XCTAssertEqual(forecast.incomeMinor, 2_660)
        XCTAssertEqual(forecast.likelyMinor, 100_000 + 2_660 - 10_000)
    }

    func testFromHistoryFindsThePaydayPaymentsAndIncome() throws {
        var history = everyDay(from: day(1, 1), to: day(7, 1))
        for month in 1...6 {
            history.append(spend("Northwind Salary", 250_000, date(month, 25, 6), category: .income, direction: .credit, bankCategory: "CREDIT"))
            history.append(spend("Netflix", 1_099, date(month, 3, 6), category: .subscriptions, bankCategory: "DIRECT_DEBIT"))
            history.append(spend("Side gig", 8_000, date(month, 15, 9), category: .income, direction: .credit, bankCategory: "CREDIT"))
        }
        let forecast = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), history: history, hiddenPaymentIDs: [],
                                                         firstDay: day(1, 1), now: now, calendar: calendar))
        XCTAssertEqual(forecast.payday, day(7, 26), "25 June plus the usual 31 days")
        XCTAssertEqual(forecast.payments.map(\.merchant), ["Netflix"])
        XCTAssertEqual(forecast.income.map(\.merchant), ["Side gig"])
        XCTAssertEqual(forecast.income.map(\.date), [day(7, 15)])

        let hidden = try XCTUnwrap(PaydayForecast.make(balances: balances(100_000), history: history, hiddenPaymentIDs: ["netflix|monthly"],
                                                       firstDay: day(1, 1), now: now, calendar: calendar))
        XCTAssertTrue(hidden.payments.isEmpty)
    }

    func testPercentile() {
        XCTAssertEqual(PaydayForecast.percentile([], 0.5), 0)
        XCTAssertEqual(PaydayForecast.percentile([7], 0.2), 7)
        XCTAssertEqual(PaydayForecast.percentile([0, 10, 20, 30, 40], 0.5), 20)
        XCTAssertEqual(PaydayForecast.percentile([0, 10, 20, 30, 40], 0.2), 8)
        XCTAssertEqual(PaydayForecast.percentile([0, 10, 20, 30, 40], 0.8), 32)
    }
}
