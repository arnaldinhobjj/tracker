@testable import SharedModels
import XCTest

final class SpendingInsightsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: direction,
                        bankCategory: bankCategory, category: category, timestamp: at, hasTime: true, isPending: false)
    }

    func testMonthsFollowTheCalendar() {
        let march = SpendingInsights.month(containing: date(3, 15), calendar: calendar)
        XCTAssertEqual(march.start, calendar.date(from: DateComponents(year: 2024, month: 3, day: 1)))
        XCTAssertEqual(march.end, calendar.date(from: DateComponents(year: 2024, month: 4, day: 1)))
        XCTAssertEqual(SpendingInsights.previousMonth(before: march, calendar: calendar).start,
                       calendar.date(from: DateComponents(year: 2024, month: 2, day: 1)))
        XCTAssertEqual(SpendingInsights.nextMonth(after: march, calendar: calendar).start,
                       calendar.date(from: DateComponents(year: 2024, month: 4, day: 1)))
    }

    func testByCategoryNetsRefundsAndIgnoresTransfersAndIncome() {
        let transactions = [
            tx("1", 1_000, date(3, 1), .groceries),
            tx("2", 500, date(3, 2), .groceries),
            tx("3", 2_000, date(3, 3), .shopping),
            tx("4", 2_000, date(3, 4), .shopping, direction: .credit),            // refund
            tx("5", 300, date(3, 5), .coffee),
            tx("6", 50_000, date(3, 6), .transfer),                              // transfer out
            tx("7", 200_000, date(3, 7), .income, direction: .credit, bankCategory: "CREDIT"), // salary
        ]
        let spending = SpendingInsights.byCategory(transactions)
        XCTAssertEqual(spending, [
            CategorySpend(category: .groceries, amountMinor: 1_500),
            CategorySpend(category: .coffee, amountMinor: 300),
        ], "Fully refunded shopping is left out")
        XCTAssertEqual(spending.reduce(0) { $0 + $1.amountMinor }, SpendingCalculator.netSpendMinor(transactions))
    }

    func testDailyHasEveryDayUpToTodayIncludingQuietOnes() {
        let march = SpendingInsights.month(containing: date(3, 15), calendar: calendar)
        let transactions = [
            tx("1", 400, date(3, 1, 8)), tx("2", 600, date(3, 1, 20)),
            tx("3", 250, date(3, 3)),
            tx("4", 100, date(3, 3), direction: .credit),       // refund
            tx("old", 9_999, date(2, 29)),                       // last month
        ]
        let days = SpendingInsights.daily(transactions, in: march, now: date(3, 4, 9), calendar: calendar)
        XCTAssertEqual(days.map(\.amountMinor), [1_000, 0, 150, 0])
        XCTAssertEqual(days.first?.day, calendar.startOfDay(for: date(3, 1)))

        // A past month: every day of it.
        let february = SpendingInsights.previousMonth(before: march, calendar: calendar)
        let wholeMonth = SpendingInsights.daily(transactions, in: february, now: date(3, 4), calendar: calendar)
        XCTAssertEqual(wholeMonth.count, 29)
        XCTAssertEqual(wholeMonth.last?.amountMinor, 9_999)
    }

    func testSameStretchOfLastMonth() {
        let february = SpendingInsights.month(containing: date(2, 10), calendar: calendar)
        let transactions = [tx("1", 100, date(2, 1)), tx("2", 200, date(2, 3, 23)), tx("3", 400, date(2, 4))]
        XCTAssertEqual(SpendingInsights.netSpendMinor(transactions, firstDays: 3, of: february, calendar: calendar), 300)
        XCTAssertEqual(SpendingInsights.netSpendMinor(transactions, firstDays: 40, of: february, calendar: calendar), 700,
                       "Never past the end of the month")
    }
}

final class BudgetTests: XCTestCase {
    func testStatusesShowProgressMostUsedFirst() {
        let statuses = BudgetCalculator.statuses(
            budgets: [.groceries: 20_000, .eatingOut: 10_000, .coffee: 2_000, .health: 5_000, .transfer: 1_000],
            spending: [
                CategorySpend(category: .groceries, amountMinor: 8_000),
                CategorySpend(category: .eatingOut, amountMinor: 12_500),
                CategorySpend(category: .coffee, amountMinor: 1_700),
                CategorySpend(category: .shopping, amountMinor: 99_000),
            ])
        XCTAssertEqual(statuses.map(\.category), [.eatingOut, .coffee, .groceries, .health], "No budget for transfers")
        XCTAssertEqual(statuses.map(\.level), [.over, .nearLimit, .onTrack, .onTrack])
        XCTAssertEqual(statuses[0].remainingMinor, -2_500)
        XCTAssertEqual(statuses[2].fraction, 0.4, accuracy: 0.0001)
        XCTAssertEqual(statuses[3].spentMinor, 0)
    }

    func testExactlyOnBudgetIsNotOver() {
        let status = BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 1_000)
        XCTAssertEqual(status.level, .nearLimit)
        XCTAssertEqual(status.remainingMinor, 0)
    }

    func testStoredBudgetsIgnoreUnknownCategoriesAndNonPositiveAmounts() {
        let decoded = BudgetCalculator.decode(["groceries": 15_000, "pets": 3_000, "coffee": 0, "income": 100, "travel": -5])
        XCTAssertEqual(decoded, [.groceries: 15_000])
        XCTAssertEqual(BudgetCalculator.encode([.groceries: 15_000, .coffee: 0, .transfer: 10]), ["groceries": 15_000])
    }

    func testTypedAmounts() {
        XCTAssertEqual(BudgetCalculator.minorUnits(fromTyped: "150"), 15_000)
        XCTAssertEqual(BudgetCalculator.minorUnits(fromTyped: " £1,250.5 "), 125_050)
        XCTAssertEqual(BudgetCalculator.minorUnits(fromTyped: "12.99"), 1_299)
        XCTAssertEqual(BudgetCalculator.minorUnits(fromTyped: "12,5"), 1_250, "A decimal comma")
        XCTAssertEqual(BudgetCalculator.minorUnits(fromTyped: "1,250"), 125_000, "A thousands comma")
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: ""))
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: "0"))
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: "12abc"))
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: "1.2.3"))
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: "-5"))
        XCTAssertNil(BudgetCalculator.minorUnits(fromTyped: "1.999"))
    }
}

final class BankTransactionUserCategoryTests: XCTestCase {
    func testTheUsersChoiceIsTheCategoryAndOlderJSONStillDecodes() throws {
        let chosen = BankTransaction(id: "1", accountID: "a", merchant: "Amazon", rawDescription: "AMZN", amountMinor: 2_000,
                                     direction: .debit, bankCategory: "PURCHASE", category: .shopping, timestamp: Date(timeIntervalSince1970: 0),
                                     hasTime: true, isPending: false, userCategory: .groceries)
        XCTAssertEqual(chosen.category, .groceries)
        XCTAssertEqual(try JSONDecoder().decode(BankTransaction.self, from: JSONEncoder().encode(chosen)), chosen)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(chosen)) as? [String: Any])
        json["userCategory"] = nil
        json["category"] = "shopping"
        let older = try JSONDecoder().decode(BankTransaction.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.userCategory)
        XCTAssertEqual(older.category, .shopping)
    }
}

final class RecurringPaymentTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .entertainment,
                    pending: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(),
                        amountMinor: pence, direction: .debit, bankCategory: "DIRECT_DEBIT", category: category,
                        timestamp: at, hasTime: false, isPending: pending)
    }

    func testUpcomingThisWeek() {
        let transactions = [
            tx("Netflix", 1_099, date(2024, 1, 15)), tx("Netflix", 1_099, date(2024, 2, 15)), tx("Netflix", 1_199, date(2024, 3, 16)),
            tx("PureGym", 2_499, date(2024, 2, 1), .health), tx("PureGym", 2_499, date(2024, 3, 1), .health),
        ]
        let now = date(2024, 3, 28)
        let recurring = RecurringPaymentDetector.detect(in: transactions, now: now, calendar: calendar)
        XCTAssertEqual(RecurringPaymentDetector.upcoming(recurring, now: now, calendar: calendar).map(\.merchant), ["PureGym"],
                       "1 April is within the week; Netflix on the 16th isn't")

        let later = date(2024, 4, 2)
        let stillActive = RecurringPaymentDetector.detect(in: transactions, now: later, calendar: calendar)
        XCTAssertTrue(stillActive.contains { $0.merchant == "PureGym" })
        XCTAssertTrue(RecurringPaymentDetector.upcoming(stillActive, now: later, calendar: calendar).isEmpty,
                      "An overdue payment isn't listed as coming up")
    }

    func testMonthlySubscriptionsIncludingAPriceRise() throws {
        let transactions = [
            tx("Netflix", 1_099, date(2024, 1, 15)), tx("NETFLIX.COM", 1_099, date(2024, 2, 15)),
            tx("Netflix", 1_199, date(2024, 3, 16)),                                   // a day late, 9% dearer
            tx("PureGym", 2_499, date(2024, 2, 1), .health), tx("PureGym", 2_499, date(2024, 3, 1), .health),
            tx("Tesco", 4_500, date(2024, 2, 3), .groceries), tx("Tesco", 3_100, date(2024, 2, 10), .groceries),
        ]
        let found = RecurringPaymentDetector.detect(in: transactions, now: date(2024, 3, 20), calendar: calendar)
        XCTAssertEqual(found.map(\.merchant), ["PureGym", "Netflix"], "Soonest next payment first; Tesco isn't a schedule")
        let netflix = try XCTUnwrap(found.last)
        XCTAssertEqual(netflix.cadence, .monthly)
        XCTAssertEqual(netflix.amountMinor, 1_199, "The latest price")
        XCTAssertEqual(netflix.occurrences, 3)
        XCTAssertEqual(calendar.startOfDay(for: netflix.nextExpected), calendar.startOfDay(for: date(2024, 4, 16)))
        XCTAssertEqual(RecurringPaymentDetector.monthlyTotalMinor(found), 3_698)
        XCTAssertEqual(netflix.previousAmountMinor, 1_099)
        XCTAssertEqual(netflix.priceRiseMinor, 100, "Up £1.00")
        XCTAssertNil(found.first?.previousAmountMinor, "PureGym's price didn't change")
        XCTAssertNil(found.first?.priceRiseMinor)
    }

    func testYearlyCosts() {
        let day = date(2024, 1, 1)
        let netflix = RecurringPayment(merchant: "Netflix", category: .subscriptions, cadence: .monthly, amountMinor: 1_099,
                                       occurrences: 3, lastPaid: day, nextExpected: day)
        let cleaner = RecurringPayment(merchant: "Cleaner", category: .home, cadence: .weekly, amountMinor: 3_000,
                                       occurrences: 4, lastPaid: day, nextExpected: day)
        let prime = RecurringPayment(merchant: "Amazon Prime", category: .subscriptions, cadence: .yearly, amountMinor: 9_500,
                                     occurrences: 2, lastPaid: day, nextExpected: day)
        XCTAssertEqual([netflix, cleaner, prime].map(\.yearlyCostMinor), [13_188, 156_000, 9_500])
        XCTAssertEqual(RecurringPaymentDetector.yearlyTotalMinor([netflix, cleaner, prime]), 178_688)
        XCTAssertEqual(RecurringPaymentDetector.yearlyByCategory([netflix, cleaner, prime]),
                       [CategorySpend(category: .home, amountMinor: 156_000), CategorySpend(category: .subscriptions, amountMinor: 22_688)])
    }

    func testDailyAllowanceForTheRestOfTheMonth() {
        let april = SpendingInsights.month(containing: date(2024, 4, 10), calendar: calendar)
        // 21 April to 30 April: 10 days, today included.
        XCTAssertEqual(BudgetCalculator.dailyAllowanceMinor(remainingMinor: 10_000, month: april, now: date(2024, 4, 21), calendar: calendar), 1_000)
        XCTAssertEqual(BudgetCalculator.dailyAllowanceMinor(remainingMinor: 1_000, month: april, now: date(2024, 4, 30), calendar: calendar), 1_000, "Last day")
        XCTAssertNil(BudgetCalculator.dailyAllowanceMinor(remainingMinor: 0, month: april, now: date(2024, 4, 21), calendar: calendar))
        XCTAssertNil(BudgetCalculator.dailyAllowanceMinor(remainingMinor: -500, month: april, now: date(2024, 4, 21), calendar: calendar), "Over")
        XCTAssertNil(BudgetCalculator.dailyAllowanceMinor(remainingMinor: 1_000, month: april, now: date(2024, 5, 1), calendar: calendar))
    }

    func testMonthEndProjectionAfterTheFirstWeek() throws {
        let april = SpendingInsights.month(containing: date(2024, 4, 10), calendar: calendar)
        // Halfway through a 30-day month.
        let halfway = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 4, day: 16, hour: 0)))
        XCTAssertEqual(SpendingInsights.projectedMonthEndMinor(spentMinor: 50_000, month: april, now: halfway), 100_000)
        XCTAssertNil(SpendingInsights.projectedMonthEndMinor(spentMinor: 50_000, month: april, now: date(2024, 4, 5)), "First week")
        XCTAssertNil(SpendingInsights.projectedMonthEndMinor(spentMinor: 0, month: april, now: halfway))
        XCTAssertNil(SpendingInsights.projectedMonthEndMinor(spentMinor: 50_000, month: april, now: date(2024, 5, 2)), "Month over")
    }

    func testNoSpendDaysSkipUnknownDaysAndToday() {
        let days = (1...6).map { DailySpend(day: date(2024, 3, $0), amountMinor: [0, 500, 0, 0, -200, 0][$0 - 1]) }
        let summary = SpendingInsights.noSpendDays(days, since: date(2024, 3, 2), before: date(2024, 3, 6), calendar: calendar)
        XCTAssertEqual(summary, NoSpendDays(count: 3, streak: 3), "2–5 March; a refund-only day counts; the 6th is today")
        XCTAssertNil(SpendingInsights.noSpendDays(days, since: date(2024, 3, 6), before: date(2024, 3, 6), calendar: calendar))
    }

    func testAPriceCutIsNotARise() {
        let payments = [tx("Spotify", 1_199, date(2024, 1, 5)), tx("Spotify", 1_099, date(2024, 2, 5))]
        let found = RecurringPaymentDetector.detect(in: payments, now: date(2024, 2, 10), calendar: calendar)
        XCTAssertEqual(found.first?.previousAmountMinor, 1_199)
        XCTAssertNil(found.first?.priceRiseMinor)
    }

    func testWeeklyAndYearlyPayments() {
        let weekly = [tx("Milkman", 500, date(2024, 3, 1)), tx("Milkman", 500, date(2024, 3, 8)), tx("Milkman", 500, date(2024, 3, 15))]
        let yearly = [tx("Amazon Prime", 9_500, date(2023, 3, 10)), tx("Amazon Prime", 9_500, date(2024, 3, 10))]
        let found = RecurringPaymentDetector.detect(in: weekly + yearly, now: date(2024, 3, 18), calendar: calendar)
        XCTAssertEqual(Set(found.map(\.cadence)), [.weekly, .yearly])
        XCTAssertEqual(found.first { $0.cadence == .weekly }?.monthlyCostMinor, 2_167)
        XCTAssertEqual(found.first { $0.cadence == .yearly }?.monthlyCostMinor, 792)

        let twoWeeks = Array(weekly.prefix(2))
        XCTAssertTrue(RecurringPaymentDetector.detect(in: twoWeeks, now: date(2024, 3, 10), calendar: calendar).isEmpty,
                      "Two weekly payments aren't enough")
    }

    func testCancelledPendingAndRefundsAreLeftOut() {
        let cancelled = [tx("Disney+", 799, date(2023, 10, 5)), tx("Disney+", 799, date(2023, 11, 5))]
        let pending = [tx("Spotify", 1_199, date(2024, 2, 20)), tx("Spotify", 1_199, date(2024, 3, 20), pending: true)]
        let twoPlans = [tx("Apple", 299, date(2024, 1, 2)), tx("Apple", 299, date(2024, 2, 2)),
                        tx("Apple", 1_099, date(2024, 1, 20)), tx("Apple", 1_099, date(2024, 2, 20))]
        let found = RecurringPaymentDetector.detect(in: cancelled + pending + twoPlans, now: date(2024, 3, 1), calendar: calendar)
        XCTAssertEqual(found.map(\.amountMinor), [299, 1_099], "Two plans from one merchant; no Disney+ (stopped) or Spotify (one settled payment)")
    }
}

final class CSVExportTests: XCTestCase {
    private let london = TimeZone(identifier: "Europe/London")!

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        return calendar.date(from: DateComponents(year: 2024, month: 7, day: day, hour: hour, minute: minute))!
    }

    func testTransactionsOldestFirstWithSignedAmountsAndEscaping() {
        var renamedTesco = MerchantRenames()
        renamedTesco.rename("Tesco", to: "Big Tesco")
        let csv = CSVExport.transactions([
            BankTransaction(id: "2", accountID: "acc", merchant: "Joe's \"Best\" Café, Soho", rawDescription: "=HYPERLINK(\"x\")",
                            amountMinor: 1_250, direction: .credit, bankCategory: "PURCHASE", category: .eatingOut,
                            timestamp: date(2, 9, 5), hasTime: false, isPending: true, userCategory: .coffee,
                            note: "-paid back, by Sam", isExcludedFromSpending: true),
            BankTransaction(id: "1", accountID: "acc", merchant: "Tesco", rawDescription: "TESCO 1234", amountMinor: 340,
                            direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: date(1, 18, 30),
                            hasTime: true, isPending: false),
        ], timeZone: london, renames: renamedTesco)
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Date,Time,Merchant,Statement description,Amount,Currency,Direction,Category,Category chosen by you,Bank category,Pending,Account,Counted in spending,Note,Your name for the merchant")
        XCTAssertEqual(lines[1], "2024-07-01,18:30,Tesco,TESCO 1234,-3.40,GBP,out,Groceries,no,PURCHASE,no,acc,yes,,Big Tesco", "The bank's name, then the user's")
        XCTAssertEqual(lines[2], #"2024-07-02,,"Joe's ""Best"" Café, Soho","'=HYPERLINK(""x"")",12.50,GBP,in,Coffee,yes,PURCHASE,yes,acc,no,"'-paid back, by Sam","#)
        XCTAssertEqual(lines.last, "", "Ends with a line break")
    }

    func testVisits() {
        let csv = CSVExport.visits([
            PlaceVisit(id: "v", arrival: date(3, 9, 10), departure: date(3, 9, 45), latitude: 51.507351, longitude: -0.127758,
                       placeName: "Costa Coffee", placeCategory: "MKPOICategoryCafe", isNamedPlace: true),
            PlaceVisit(id: "now", arrival: date(3, 12, 0), departure: nil, latitude: 51.5, longitude: -0.1),
        ], timeZone: london)
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "Arrival,Departure,Minutes,Place,Place type,Latitude,Longitude")
        XCTAssertEqual(lines[1], "2024-07-03 09:10,2024-07-03 09:45,35,Costa Coffee,Cafe,51.50735,-0.12776")
        XCTAssertEqual(lines[2], "2024-07-03 12:00,,,,,51.50000,-0.10000")
    }

    func testAmounts() {
        XCTAssertEqual(CSVExport.decimal(0), "0.00")
        XCTAssertEqual(CSVExport.decimal(-5), "-0.05")
        XCTAssertEqual(CSVExport.decimal(123_456), "1234.56")
    }
}

final class ExcludedFromSpendingTests: XCTestCase {
    private func tx(_ pence: Int, _ direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "M", rawDescription: "M", amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: .eatingOut, timestamp: Date(),
                        hasTime: true, isPending: false, isExcludedFromSpending: excluded)
    }

    func testALeftOutTransactionDoesntCountAsSpendingOrARefund() {
        let transactions = [tx(5_000), tx(6_000, excluded: true), tx(1_000, .credit), tx(2_000, .credit, excluded: true)]
        XCTAssertEqual(SpendingCalculator.netSpendMinor(transactions), 4_000)
        XCTAssertEqual(SpendingInsights.byCategory(transactions).first?.amountMinor, 4_000)
    }

    func testJSONFromEarlierVersionsStillDecodes() throws {
        let older = #"{"id":"1","accountID":"a","merchant":"M","rawDescription":"M","amountMinor":100,"currency":"GBP","direction":"debit","bankCategory":"PURCHASE","category":"coffee","timestamp":0,"hasTime":true,"isPending":false}"#
        let decoded = try JSONDecoder().decode(BankTransaction.self, from: Data(older.utf8))
        XCTAssertNil(decoded.note)
        XCTAssertFalse(decoded.isExcludedFromSpending)
        XCTAssertFalse(decoded.hasUserEdits)

        var edited = decoded
        edited.note = "Team lunch"
        edited.isExcludedFromSpending = true
        let roundTripped = try JSONDecoder().decode(BankTransaction.self, from: JSONEncoder().encode(edited))
        XCTAssertEqual(roundTripped, edited)
        XCTAssertTrue(roundTripped.hasUserEdits)
    }
}

final class BudgetAlertPlannerTests: XCTestCase {
    private func status(_ category: SpendCategory, spent: Int, limit: Int = 10_000) -> BudgetStatus {
        BudgetStatus(category: category, limitMinor: limit, spentMinor: spent)
    }

    func testEachLevelAlertsOncePerMonth() {
        let month = "2024-07"
        var sent = Set<String>()

        var due = BudgetAlertPlanner.due(statuses: [status(.eatingOut, spent: 8_500), status(.groceries, spent: 2_000)],
                                         alreadySent: sent, month: month)
        XCTAssertEqual(due.map(\.status.category), [.eatingOut])
        XCTAssertEqual(due.first?.level, .nearLimit)
        sent.formUnion(due.map { BudgetAlertPlanner.key($0.status.category, $0.level, month: month) })

        due = BudgetAlertPlanner.due(statuses: [status(.eatingOut, spent: 9_000)], alreadySent: sent, month: month)
        XCTAssertTrue(due.isEmpty, "Already told about 80%")

        due = BudgetAlertPlanner.due(statuses: [status(.eatingOut, spent: 10_001)], alreadySent: sent, month: month)
        XCTAssertEqual(due.first?.level, .over)
        sent.formUnion(due.map { BudgetAlertPlanner.key($0.status.category, $0.level, month: month) })

        due = BudgetAlertPlanner.due(statuses: [status(.eatingOut, spent: 9_500)], alreadySent: sent, month: month)
        XCTAssertTrue(due.isEmpty, "A refund bringing it back under doesn't alert again")

        due = BudgetAlertPlanner.due(statuses: [status(.eatingOut, spent: 8_500)], alreadySent: sent, month: "2024-08")
        XCTAssertEqual(due.first?.level, .nearLimit, "A new month starts afresh")
    }

    func testGoingStraightOverOnlySendsOverAlert() {
        let due = BudgetAlertPlanner.due(statuses: [status(.travel, spent: 50_000)], alreadySent: [], month: "2024-07")
        XCTAssertEqual(due.map(\.level), [.over])
    }

    func testMonthKey() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let date = calendar.date(from: DateComponents(year: 2024, month: 3, day: 31, hour: 23, minute: 30))!
        XCTAssertEqual(BudgetAlertPlanner.monthKey(for: date, calendar: calendar), "2024-03")
    }
}

final class MonthlyTrendTests: XCTestCase {
    func testMonthlyTotalsAndAverage() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))! }
        func tx(_ pence: Int, _ at: Date, excluded: Bool = false) -> BankTransaction {
            BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "M", rawDescription: "M", amountMinor: pence,
                            direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: at, hasTime: true,
                            isPending: false, isExcludedFromSpending: excluded)
        }
        let transactions = [tx(10_000, day(1, 31)), tx(30_000, day(3, 1)), tx(99_999, day(3, 2), excluded: true), tx(5_000, day(4, 10))]
        let april = SpendingInsights.month(containing: day(4, 15), calendar: calendar)

        let months = SpendingInsights.monthly(transactions, count: 4, endingWith: april, calendar: calendar)
        XCTAssertEqual(months.map(\.amountMinor), [10_000, 0, 30_000, 5_000])
        XCTAssertEqual(months.first?.month, calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)))

        XCTAssertEqual(SpendingInsights.averageMinor(months, excluding: april.start), 20_000, "Empty and current months left out")
        XCTAssertEqual(SpendingInsights.averageMinor(months), 15_000)
        XCTAssertNil(SpendingInsights.averageMinor([]))
    }
}

final class AmountQueryTests: XCTestCase {
    func testAmountsAndComparisons() {
        XCTAssertEqual(AmountQuery("12.99"), AmountQuery(comparison: .equal, amountMinor: 1_299))
        XCTAssertEqual(AmountQuery("£12.99"), AmountQuery(comparison: .equal, amountMinor: 1_299))
        XCTAssertEqual(AmountQuery("12"), AmountQuery(comparison: .equal, amountMinor: 1_200))
        XCTAssertEqual(AmountQuery(">50"), AmountQuery(comparison: .greater, amountMinor: 5_000))
        XCTAssertEqual(AmountQuery(">= £1,000"), AmountQuery(comparison: .greaterOrEqual, amountMinor: 100_000))
        XCTAssertEqual(AmountQuery("< 5"), AmountQuery(comparison: .less, amountMinor: 500))
        XCTAssertEqual(AmountQuery("<=9.5"), AmountQuery(comparison: .lessOrEqual, amountMinor: 950))
        for text in ["Tesco", "", ">", "12.999", "1.2.3", "£", "-5", "12 pounds"] {
            XCTAssertNil(AmountQuery(text), text)
        }
    }

    func testMatching() {
        let tx = BankTransaction(id: "1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 1_299,
                                 direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: Date(),
                                 hasTime: true, isPending: false)
        XCTAssertTrue(AmountQuery("12.99")!.matches(tx))
        XCTAssertFalse(AmountQuery("13")!.matches(tx))
        XCTAssertTrue(AmountQuery(">10")!.matches(tx))
        XCTAssertFalse(AmountQuery(">12.99")!.matches(tx))
        XCTAssertTrue(AmountQuery(">=12.99")!.matches(tx))
        XCTAssertTrue(AmountQuery("<20")!.matches(tx))
    }
}

final class BudgetSummaryTests: XCTestCase {
    func testAllBudgetsTogether() throws {
        XCTAssertNil(BudgetSummary([]))
        let summary = try XCTUnwrap(BudgetSummary([
            BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 10_000),
            BudgetStatus(category: .eatingOut, limitMinor: 10_000, spentMinor: 9_000),
            BudgetStatus(category: .coffee, limitMinor: 2_000, spentMinor: 2_500),
            BudgetStatus(category: .shopping, limitMinor: 5_000, spentMinor: -1_000),
        ]))
        XCTAssertEqual(summary.limitMinor, 47_000)
        XCTAssertEqual(summary.spentMinor, 21_500, "Shopping's refund doesn't count against the others")
        XCTAssertEqual(summary.remainingMinor, 25_500)
        XCTAssertEqual(summary.nearLimitCount, 1)
        XCTAssertEqual(summary.overCount, 1)
    }
}

final class AverageBudgetTests: XCTestCase {
    func testBudgetsFromTheLastThreeFullMonths() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))! }
        func tx(_ pence: Int, _ at: Date, _ category: SpendCategory, direction: TransactionDirection = .debit,
                bankCategory: String = "PURCHASE") -> BankTransaction {
            BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "M", rawDescription: "M", amountMinor: pence,
                            direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                            isPending: false)
        }
        let transactions = [
            tx(99_000, day(1, 20), .groceries),          // Too long ago: only Feb-Apr count.
            tx(20_000, day(2, 10), .groceries),
            tx(25_000, day(3, 10), .groceries),
            tx(30_100, day(4, 10), .groceries),
            tx(1_000, day(4, 12), .groceries, direction: .credit),  // A refund (a credit on a purchase).
            tx(3_000, day(3, 5), .coffee),               // Only in one month, still averaged over three.
            tx(500_000, day(4, 1), .income, direction: .credit, bankCategory: "CREDIT"),
            tx(50_000, day(4, 2), .transfer, bankCategory: "TRANSFER"),
            tx(77_700, day(5, 2), .groceries),           // This month: still going.
        ]
        let may = SpendingInsights.month(containing: day(5, 15), calendar: calendar)

        let budgets = BudgetCalculator.averageBudgets(from: transactions, before: may, calendar: calendar)
        // (200 + 250 + 291) / 3 = 247 -> 250; coffee 30 / 3 = 10.
        XCTAssertEqual(budgets, [.groceries: 25_000, .coffee: 1_000])

        // Only one month of history: averaged over that month, rounded up to £5.
        let june = SpendingInsights.month(containing: day(6, 15), calendar: calendar)
        XCTAssertEqual(BudgetCalculator.averageBudgets(from: [tx(12_345, day(5, 3), .shopping)], before: june, calendar: calendar),
                       [.shopping: 12_500])
        XCTAssertEqual(BudgetCalculator.averageBudgets(from: [], before: june, calendar: calendar), [:])
    }
}
