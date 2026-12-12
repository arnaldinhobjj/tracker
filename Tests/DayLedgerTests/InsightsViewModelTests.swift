import BankKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class InsightsViewModelTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true, isPending: false)
    }

    private func makeModel(now: Date) throws -> (InsightsViewModel, AppSettings) {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        try repository.apply([
            tx("feb1", 3_000, date(2, 2), .groceries),
            tx("feb2", 5_000, date(2, 20), .shopping),
            tx("mar1", 1_000, date(3, 1), .groceries),
            tx("mar2", 2_500, date(3, 3), .eatingOut),
            tx("mar3", 400, date(3, 4, 8), .coffee),
        ], refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { now },
                                      computesOffMain: false)
        model.reload()
        return (model, settings)
    }

    func testThisMonthSoFarComparedWithTheSameDaysLastMonth() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertTrue(model.isCurrentMonth)
        XCTAssertFalse(model.canGoForward)
        XCTAssertEqual(model.totalMinor, 3_900)
        XCTAssertEqual(model.previousTotalMinor, 3_000, "1–4 February only, not the shopping on the 20th")
        XCTAssertEqual(model.changeFromPrevious ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertEqual(model.byCategory.map(\.category), [.eatingOut, .groceries, .coffee])
        XCTAssertEqual(model.daily.count, 4)
    }

    func testNoSpendDaysCountFinishedDaysSinceTheFirstTransaction() throws {
        let (model, _) = try makeModel(now: date(3, 8, 18))
        XCTAssertEqual(model.noSpendDays, NoSpendDays(count: 4, streak: 3), "2, 5, 6 and 7 March; today isn't over")

        model.showPreviousMonth()
        XCTAssertEqual(model.noSpendDays, NoSpendDays(count: 26, streak: 9),
                       "From 2 February (the first transaction): 28 days, spending on two")
    }

    func testProjectionOnlyForTheCurrentMonthAfterTheFirstWeek() throws {
        let (early, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertNil(early.projectedTotalMinor, "First week of March")

        let (model, _) = try makeModel(now: date(3, 8, 18))
        let projected = try XCTUnwrap(model.projectedTotalMinor)
        XCTAssertGreaterThan(projected, model.totalMinor, "More of March to come")
        model.showPreviousMonth()
        XCTAssertNil(model.projectedTotalMinor, "February is over")
    }

    func testEachCategoryComparedWithTheSameDaysLastMonth() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        let groceries = try XCTUnwrap(model.byCategory.first { $0.category == .groceries })
        XCTAssertEqual(model.changeMinor(for: groceries), -2_000, "£10 in March so far, £30 by 4 February")
        let eatingOut = try XCTUnwrap(model.byCategory.first { $0.category == .eatingOut })
        XCTAssertNil(model.changeMinor(for: eatingOut), "Nothing to compare with")

        model.showPreviousMonth()
        XCTAssertTrue(model.byCategory.allSatisfy { model.changeMinor(for: $0) == nil }, "Nothing in January")
    }

    func testDailyAllowanceOnlyForThisMonthsBudgetsWithMoneyLeft() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        model.setBudgets([.eatingOut: 2_000, .groceries: 10_000])
        let byCategory = Dictionary(uniqueKeysWithValues: model.budgets.map { ($0.category, $0) })
        XCTAssertNil(model.dailyAllowanceMinor(for: try XCTUnwrap(byCategory[.eatingOut])), "Over")
        XCTAssertEqual(model.dailyAllowanceMinor(for: try XCTUnwrap(byCategory[.groceries])), 9_000 / 28, "4 to 31 March")
        model.showPreviousMonth()
        XCTAssertTrue(model.budgets.allSatisfy { model.dailyAllowanceMinor(for: $0) == nil })
    }

    func testBudgetsFromAverageSpendingLeaveOutThisMonth() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        // December to February, of which only February has transactions; March is still going.
        XCTAssertEqual(model.averageBudgets(), [.groceries: 3_000, .shopping: 5_000])
    }

    func testTodayShowsThisMonthsBudgetsTogether() throws {
        let (_, settings) = try makeModel(now: date(3, 4, 18))
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("mar1", 1_000, date(3, 1), .groceries), tx("mar2", 2_500, date(3, 3), .eatingOut),
                              tx("feb", 9_000, date(2, 3), .groceries)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   budgets: { settings.categoryBudgets }, calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertNil(today.budgetSummary, "No budgets yet")

        settings.categoryBudgets = [.groceries: 10_000, .eatingOut: 2_000]
        today.reloadFromCache()
        let summary = try XCTUnwrap(today.budgetSummary)
        XCTAssertEqual(summary.limitMinor, 12_000)
        XCTAssertEqual(summary.spentMinor, 3_500, "March only")
        XCTAssertEqual(summary.overCount, 1)
        XCTAssertEqual(today.budgetPerDayMinor, 303, "£85 left over the 28 days from 4 March")

        settings.categoryBudgets = [.groceries: 1_000, .eatingOut: 2_000]
        today.reloadFromCache()
        XCTAssertNil(today.budgetPerDayMinor, "Nothing left")
    }

    func testTheMonthsMerchantsPurchasesAndBudgetPace() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.topMerchants.map(\.merchant), ["Mmar2", "Mmar1", "Mmar3"])
        XCTAssertEqual(model.biggestPurchases.first?.id, "mar2")
        XCTAssertEqual(model.moneyInAndOut.inMinor, 0)
        XCTAssertEqual(model.moneyInAndOut.outMinor, 3_900)

        model.setBudgets([.eatingOut: 10_000])
        let pace = try XCTUnwrap(model.paceDifferenceMinor(for: try XCTUnwrap(model.budgets.first)))
        XCTAssertTrue((1_200...1_300).contains(pace), "£25 spent against about £12 of the month gone: \(pace)")

        model.showPreviousMonth()
        XCTAssertEqual(model.topMerchants.map(\.merchant), ["Mfeb2", "Mfeb1"])
        XCTAssertTrue(model.budgets.allSatisfy { model.paceDifferenceMinor(for: $0) == nil }, "Past months have no pace")
    }

    func testWeekdaysAndTheYearSoFar() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.weekdayAverages.count, 7, "Every day of the week from 2 February on")
        let friday = try XCTUnwrap(model.weekdayAverages.first { $0.weekday == 6 })
        XCTAssertGreaterThan(friday.averageMinor, 0, "Groceries on Friday 2 February")

        let year = model.yearSoFar()
        XCTAssertEqual(year.year, 2024)
        XCTAssertEqual(year.totalMinor, 11_900)
        XCTAssertEqual(year.byCategory.first?.category, .shopping)
        XCTAssertNil(year.lastYearSameStretchMinor, "Nothing from 2023")
    }

    func testPossibleDuplicateOnTheTransactionPage() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let first = tx("dup1", 2_999, date(3, 1, 10), .shopping)
        var second = tx("dup2", 2_999, date(3, 1, 20), .shopping)
        second.merchant = first.merchant
        try repository.apply([first, second, tx("other", 2_999, date(3, 1, 11), .shopping)], refreshedAccountIDs: [])
        let model = TransactionDetailModel(transaction: first, repository: repository, onChange: {})
        XCTAssertEqual(model.possibleDuplicates.map(\.id), ["dup2"], "Same merchant and amount only")
    }

    func testTodayShowsWhatsStillPending() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var pending = tx("p", 650, date(3, 4, 9), .coffee)
        pending.isPending = true
        try repository.apply([pending, tx("s", 1_200, date(3, 4, 8), .groceries)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.totalSpentMinor, 1_850)
        XCTAssertEqual(today.pendingSpentMinor, 650)
    }

    func testAveragePerDayAndUnbudgetedSpending() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.averagePerDayMinor, 975, "£39 over 1 to 4 March")
        XCTAssertEqual(model.unbudgetedMinor, 3_900, "No budgets yet")
        model.setBudgets([.eatingOut: 10_000])
        XCTAssertEqual(model.unbudgetedMinor, 1_400, "Groceries and coffee")
        model.showPreviousMonth()
        XCTAssertEqual(model.averagePerDayMinor, 276, "£80 over all 29 days of February 2024")
    }

    func testAMerchantsAverageAndLargestPaymentAndACategorysShare() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var second = tx("t2", 3_000, date(3, 2), .groceries)
        second.merchant = "Mt1"
        try repository.apply([tx("t1", 1_000, date(3, 1), .groceries), second, tx("c", 4_000, date(3, 3), .coffee)],
                             refreshedAccountIDs: [])
        let merchant = SpendingHistoryModel(scope: .merchant("Mt1"), repository: repository, calendar: calendar, now: { self.date(3, 4) })
        XCTAssertEqual(merchant.paymentStats, PaymentStats(averageMinor: 2_000, largestMinor: 3_000))
        XCTAssertNil(merchant.shareOfAllSpending)
        XCTAssertEqual(merchant.firstPayment, date(3, 1))

        let groceries = SpendingHistoryModel(scope: .category(.groceries), repository: repository, calendar: calendar,
                                             now: { self.date(3, 4) })
        XCTAssertEqual(groceries.shareOfAllSpending ?? 0, 0.5, accuracy: 0.0001)
    }

    func testTodayAgainstATypicalDayAndLastWeek() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([
            tx("older", 1_300, date(2, 20, 9), .groceries),
            tx("first", 3_000, date(2, 26, 9), .groceries),     // Monday last week, before 18:00.
            tx("late", 9_000, date(2, 26, 21), .eatingOut),     // Monday last week, after 18:00.
            tx("today", 500, date(3, 4, 9), .coffee),
        ], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.sameTimeLastWeekMinor, 3_000, "Up to 18:00 last Monday")
        XCTAssertEqual(today.typicalDayMinor, 1_023, "£133 over 20 February to 3 March: 13 known days")
    }

    func testNewMerchantsSmallPurchasesAndTheMostExpensiveDay() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.newMerchants.map(\.merchant), ["Mmar2", "Mmar1", "Mmar3"], "None was paid in February")
        XCTAssertEqual(model.smallPurchases, SmallPurchases(count: 1, totalMinor: 400))
        XCTAssertEqual(model.mostExpensiveDay?.day, date(3, 3, 0))
        XCTAssertEqual(model.mostExpensiveDay?.amountMinor, 2_500)
        XCTAssertTrue(model.merchantRises.isEmpty)
        XCTAssertNil(model.sincePayday)

        model.showPreviousMonth()
        XCTAssertTrue(model.newMerchants.isEmpty, "DayLedger has nothing from before February")
    }

    func testSpentSincePaydayAndMerchantsUpOnLastMonth() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var salary = tx("salary", 200_000, date(3, 1, 9), .income)
        salary.direction = .credit
        salary.bankCategory = "CREDIT"
        var febTakeaway = tx("febTakeaway", 2_000, date(2, 2), .eatingOut)
        febTakeaway.merchant = "Deliveroo"
        var marTakeaway = tx("marTakeaway", 5_000, date(3, 2), .eatingOut)
        marTakeaway.merchant = "Deliveroo"
        try repository.apply([salary, febTakeaway, marTakeaway, tx("lunch", 700, date(3, 4, 13), .eatingOut)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 4, 18) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.sincePayday?.spentMinor, 5_700)
        XCTAssertEqual(model.sincePayday?.days, 4)
        XCTAssertEqual(model.merchantRises.map(\.merchant), ["Deliveroo"])
        XCTAssertEqual(model.merchantRises.first?.changeMinor, 3_000, "Against 1 to 4 February")
    }

    func testYesterdayOnTodayAndAMerchantsHistoryOnATransaction() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var earlier = tx("earlier", 450, date(3, 1, 8), .coffee)
        var yesterday = tx("yesterday", 450, date(3, 3, 8), .coffee)
        let today = tx("today", 450, date(3, 4, 8), .coffee)
        earlier.merchant = today.merchant
        yesterday.merchant = today.merchant
        try repository.apply([earlier, yesterday, today, tx("lunch", 900, date(3, 3, 13), .eatingOut)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        model.reloadFromCache()
        XCTAssertEqual(model.yesterdayMinor, 1_350)

        let detail = TransactionDetailModel(transaction: today, repository: repository, onChange: {})
        XCTAssertEqual(detail.merchantHistory, MerchantHistory(paymentCount: 3, previousPayment: date(3, 3, 8), previousAmountMinor: 450))

        let fresh = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try fresh.apply([today], refreshedAccountIDs: [])
        let firstDay = TodayViewModel(repository: fresh, bank: MockBankService(connected: false), sync: sync,
                                      calendar: calendar, now: { self.date(3, 4, 18) })
        firstDay.reloadFromCache()
        XCTAssertNil(firstDay.yesterdayMinor, "DayLedger knows nothing about yesterday")
    }

    func testWeekendsRefundsAndTheAveragePayment() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        // Friday 1 March (weekday), Saturday and Sunday; today isn't finished.
        XCTAssertEqual(model.weekendSplit, WeekendSplit(weekendMinor: 2_500, weekendDays: 2, weekdayMinor: 1_000, weekdayDays: 1))
        XCTAssertEqual(model.refunds, Refunds(count: 0, totalMinor: 0))
        XCTAssertEqual(model.paymentStats, PaymentStats(averageMinor: 1_300, largestMinor: 2_500))
        XCTAssertEqual(model.previousPaymentStats?.averageMinor, 3_000, "1 to 4 February")
    }

    func testAMerchantAgainstItsAverageAndHowOftenItsPaid() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var gym = [tx("g1", 3_000, date(1, 5), .health), tx("g2", 3_000, date(2, 5), .health), tx("g3", 4_500, date(3, 3), .health)]
        for index in gym.indices { gym[index].merchant = "Gym" }
        try repository.apply(gym, refreshedAccountIDs: [])
        let page = SpendingHistoryModel(scope: .merchant("Gym"), repository: repository, calendar: calendar, now: { self.date(3, 4) })
        XCTAssertEqual(page.monthlyAverageMinor, 3_000)
        XCTAssertEqual(page.thisMonthAgainstAverageMinor, 1_500)
        XCTAssertEqual(page.daysBetweenPayments, 29)

        let category = SpendingHistoryModel(scope: .category(.health), repository: repository, calendar: calendar, now: { self.date(3, 4) })
        XCTAssertNil(category.daysBetweenPayments, "Only for a merchant")
    }

    func testTrendRangeAndBudgetsTotal() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertNil(model.trendRange, "Only February has finished with spending")
        XCTAssertNil(model.recurringShareOfSpending, "No regular payments")
        XCTAssertEqual(BudgetEditorView.totalMinor([.groceries: "150", .coffee: "12.50", .eatingOut: "", .shopping: "abc"]), 16_250)
    }

    func testThisMonthAgainstTheSameDaysLastYearAndWhatsPending() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        func lastYear(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2023, month: month, day: day, hour: 12))! }
        var pending = tx("mar2", 2_000, date(3, 3), .shopping)
        pending.isPending = true
        try repository.apply([tx("feb23", 1_000, lastYear(2, 20), .groceries), tx("mar23a", 2_000, lastYear(3, 2), .groceries),
                              tx("mar23b", 9_000, lastYear(3, 20), .groceries), tx("mar1", 1_000, date(3, 1), .groceries), pending],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 4, 18) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.sameMonthLastYearMinor, 2_000, "1 to 4 March 2023 only")
        XCTAssertEqual(model.changeFromLastYear ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(model.pendingMinor, 2_000)

        model.showPreviousMonth()
        XCTAssertNil(model.sameMonthLastYearMinor, "DayLedger's history starts partway through February 2023")
        XCTAssertNil(model.changeFromLastYear)
        XCTAssertEqual(model.pendingMinor, 0)
    }

    func testBudgetsProjectionOnlyForThisMonth() throws {
        let (model, settings) = try makeModel(now: date(3, 10, 18))
        XCTAssertNil(model.projectedAgainstBudgetsMinor, "No budgets")
        settings.categoryBudgets = [.groceries: 2_000, .eatingOut: 3_000]
        model.reload()
        let projected = try XCTUnwrap(model.projectedAgainstBudgetsMinor)
        XCTAssertGreaterThan(projected, 0, "3,500 in ten days heads well past 5,000")
        model.showPreviousMonth()
        XCTAssertNil(model.projectedAgainstBudgetsMinor)
    }

    func testRegularPaymentsThatMayHaveStoppedAndAPagesHighestMonth() throws {
        let repository = try gymHistory()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let onTime = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        onTime.reload()
        XCTAssertTrue(onTime.recurringMayHaveStopped.isEmpty)
        let late = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(4, 8) },
                                      computesOffMain: false)
        late.reload()
        XCTAssertEqual(late.recurringMayHaveStopped.map(\.merchant), ["PureGym"], "38 days since the last monthly payment")

        var extra = tx("g4", 5_000, date(2, 10), .health)
        extra.merchant = "Spin Studio"
        try repository.apply([extra], refreshedAccountIDs: [])
        let gym = SpendingHistoryModel(scope: .merchant("PureGym"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertNil(gym.highestMonth, "Every month is the same")
        XCTAssertNil(gym.merchantCount, "Only for a category")
        let health = SpendingHistoryModel(scope: .category(.health), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(health.highestMonth?.start, date(2, 1, 0))
        XCTAssertEqual(health.highestMonth?.amountMinor, 7_499)
        XCTAssertEqual(health.merchantCount, 2)
    }

    func testTodaysBiggestPurchase() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("coffee", 450, date(3, 4, 8), .coffee)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        model.reloadFromCache()
        XCTAssertNil(model.biggestPurchaseToday, "One purchase is its own biggest")
        try repository.apply([tx("lunch", 1_200, date(3, 4, 13), .eatingOut)], refreshedAccountIDs: [])
        model.reloadFromCache()
        XCTAssertEqual(model.biggestPurchaseToday?.id, "lunch")
    }

    func testCashLongestNoSpendRunLargestUnbudgetedAndNextPayday() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var salaries = [tx("pay1", 200_000, date(1, 31, 9), .income), tx("pay2", 200_000, date(2, 29, 9), .income)]
        for index in salaries.indices {
            salaries[index].direction = .credit
            salaries[index].bankCategory = "CREDIT"
        }
        // Spending on 1 and 5 March only: 6 to 9 March is the longest run before today (the 10th).
        try repository.apply(salaries + [tx("shop", 3_000, date(3, 1), .groceries), tx("meal", 1_000, date(3, 1), .eatingOut),
                                         tx("atm", 2_000, date(3, 5), .cash)], refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 10_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10, 18) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.cash, CashWithdrawals(count: 1, totalMinor: 2_000))
        XCTAssertEqual(model.longestNoSpendRun, 4)
        XCTAssertEqual(model.largestUnbudgeted, CategorySpend(category: .cash, amountMinor: 2_000))
        XCTAssertEqual(model.nextPayday, calendar.startOfDay(for: date(3, 29)), "29 days after 29 February")
    }

    func testYearlyRenewalsLookBackTwoYears() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        // Paid on 20 March 2022 and 2023: due again on 20 March 2024, ten days after "now".
        let years = [2022, 2023].map { year in
            var payment = tx("domain\(year)", 1_500, calendar.date(from: DateComponents(year: year, month: 3, day: 20, hour: 12))!, .bills)
            payment.merchant = "Namecheap"
            return payment
        }
        try repository.apply(years, refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertTrue(model.recurring.isEmpty, "The usual 400 days only see one payment")
        XCTAssertEqual(model.yearlyRenewalsSoon.map(\.merchant), ["Namecheap"])
        model.hide(model.yearlyRenewalsSoon[0])
        XCTAssertTrue(model.yearlyRenewalsSoon.isEmpty, "Hidden payments aren't listed")
    }

    func testMerchantShareOfItsCategory() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var pret = [tx("p1", 1_000, date(2, 2), .coffee), tx("p2", 2_000, date(3, 2), .coffee)]
        for index in pret.indices { pret[index].merchant = "Pret" }
        try repository.apply(pret + [tx("other", 7_000, date(3, 3), .coffee), tx("shop", 9_000, date(3, 3), .shopping)],
                             refreshedAccountIDs: [])
        let model = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(model.categoryShare, SpendingHistoryModel.CategoryShare(category: .coffee, percent: 30))
        let only = SpendingHistoryModel(scope: .merchant("Mshop"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertNil(only.categoryShare, "The only merchant in its category")
        let category = SpendingHistoryModel(scope: .category(.coffee), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertNil(category.categoryShare)
    }

    func testIncomePurchasesBudgetsUnderAndMostExpensiveRegularPayment() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var pay = [tx("febPay", 150_000, date(2, 2, 9), .income), tx("marPay", 200_000, date(3, 2, 9), .income)]
        for index in pay.indices {
            pay[index].direction = .credit
            pay[index].bankCategory = "CREDIT"
        }
        var gym = [tx("g1", 3_000, date(1, 5), .health), tx("g2", 3_000, date(2, 5), .health), tx("g3", 3_000, date(3, 5), .health)]
        for index in gym.indices { gym[index].merchant = "PureGym" }
        var phone = [tx("p1", 1_000, date(1, 6), .bills), tx("p2", 1_000, date(2, 6), .bills), tx("p3", 1_000, date(3, 6), .bills)]
        for index in phone.indices { phone[index].merchant = "Phone" }
        try repository.apply(pay + gym + phone + [tx("meal", 9_000, date(3, 3), .eatingOut)], refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.eatingOut: 5_000, .health: 5_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.incomeChangeMinor, 50_000, "Against 1–10 February")
        XCTAssertEqual(model.purchaseCount, 3)
        XCTAssertEqual(model.purchaseCountChange, 1)
        XCTAssertEqual(model.budgetsUnder, 1, "Eating out is over")
        XCTAssertEqual(model.mostExpensiveRecurring?.merchant, "PureGym")
    }

    func testFirstPurchaseMonthsWithSpendingAndLongestGap() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var pret = [tx("p1", 400, date(1, 10), .coffee), tx("p2", 400, date(1, 30), .coffee), tx("p3", 400, date(3, 4, 8), .coffee)]
        for index in pret.indices { pret[index].merchant = "Pret" }
        try repository.apply(pret + [tx("lunch", 900, date(3, 4, 13), .eatingOut)], refreshedAccountIDs: [])
        let pretPage = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(pretPage.longestGapDays, 34, "30 January to 4 March")
        XCTAssertNil(pretPage.monthsWithSpending)
        let coffee = SpendingHistoryModel(scope: .category(.coffee), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(coffee.monthsWithSpending, MonthsWithSpending(count: 2, of: 3), "January to March; February had none")
        XCTAssertNil(coffee.longestGapDays)

        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.firstPurchaseToday?.id, "p3")
    }

    func testBiggestRefundSevenDaysClosestBudgetAndNextWeeksPayments() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var refunds = [tx("r1", 2_000, date(3, 2), .shopping), tx("r2", 500, date(3, 3), .shopping)]
        for index in refunds.indices { refunds[index].direction = .credit }
        var gym = [tx("g1", 3_000, date(1, 18), .health), tx("g2", 3_000, date(2, 18), .health)]
        for index in gym.indices { gym[index].merchant = "PureGym" }
        // 3–9 March is the week before 10–16 March ("now" is the 16th).
        try repository.apply(refunds + gym + [tx("early", 1_000, date(2, 20), .groceries), tx("before", 4_000, date(3, 5), .groceries),
                                              tx("lately", 9_000, date(3, 12), .groceries)], refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 15_000, .coffee: 1_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 16) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.biggestRefund?.id, "r1")
        XCTAssertEqual(model.sevenDays, SevenDays(thisMinor: 9_000, previousMinor: 3_500), "£40 less the £5 refund on the 3rd")
        XCTAssertEqual(model.closestToLimit?.category, .groceries)
        XCTAssertEqual(model.recurringNextSevenDays.map(\.merchant), ["PureGym"], "Due on the 18th")
    }

    func testMerchantFirstAndLatestAndCategoryPurchases() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var netflix = [tx("n1", 899, date(1, 1), .subscriptions), tx("n2", 1_099, date(3, 1), .subscriptions)]
        for index in netflix.indices { netflix[index].merchant = "Netflix" }
        try repository.apply(netflix + [tx("feb", 500, date(2, 1), .subscriptions)], refreshedAccountIDs: [])
        let page = SpendingHistoryModel(scope: .merchant("Netflix"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(page.firstAndLatest?.firstMinor, 899)
        XCTAssertEqual(page.firstAndLatest?.latestMinor, 1_099)
        XCTAssertEqual(page.purchasesThisMonth, 1, "A merchant's page counts this month's purchases too")
        let category = SpendingHistoryModel(scope: .category(.subscriptions), repository: repository, calendar: calendar,
                                            now: { self.date(3, 10) })
        XCTAssertEqual(category.purchasesThisMonth, 1)
        XCTAssertNil(category.firstAndLatest)
    }

    func testTopMerchantShareQuietCategoriesRisingMonthsAndTotalOver() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let december = calendar.date(from: DateComponents(year: 2023, month: 12, day: 5, hour: 12))!
        try repository.apply([tx("dec", 500, december, .groceries), tx("jan", 1_000, date(1, 5), .groceries),
                              tx("feb", 2_000, date(2, 5), .groceries), tx("trip", 5_000, date(2, 3), .travel),
                              tx("shop", 3_000, date(3, 2), .groceries), tx("meal", 1_000, date(3, 3), .eatingOut)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.eatingOut: 500]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.topMerchantSharePercent, 75)
        XCTAssertEqual(model.quietCategories, [.travel], "Travel on 1–10 February, nothing this month")
        XCTAssertEqual(model.risingMonths, 2, "December to January to February; March is still going")
        XCTAssertEqual(model.totalOverMinor, 500)
    }

    func testCategoryUsualWeekdayAndMerchantLastPaid() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        // Mondays 19 and 26 February and 4 March 2024.
        var pret = [tx("p1", 400, date(2, 19), .coffee), tx("p2", 400, date(2, 26), .coffee), tx("p3", 400, date(3, 4), .coffee)]
        for index in pret.indices { pret[index].merchant = "Pret" }
        try repository.apply(pret, refreshedAccountIDs: [])
        let coffee = SpendingHistoryModel(scope: .category(.coffee), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(coffee.usualWeekday, 2)
        XCTAssertEqual(coffee.daysSinceLastPayment, 6, "A category's latest purchase too")
        let page = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(page.daysSinceLastPayment, 6)
    }

    func testCategoryAverageAndTopMerchantShareAndMerchantTimeOfDay() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var pret = [tx("p1", 400, date(3, 1, 8), .coffee), tx("p2", 400, date(3, 4, 9), .coffee), tx("p3", 400, date(2, 6, 10), .coffee)]
        for index in pret.indices { pret[index].merchant = "Pret" }
        try repository.apply(pret + [tx("costa", 400, date(3, 2, 15), .coffee)], refreshedAccountIDs: [])
        let coffee = SpendingHistoryModel(scope: .category(.coffee), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(coffee.averagePurchaseThisMonthMinor, 400)
        XCTAssertEqual(coffee.topMerchantSharePercent, 75, "£12 of £16 at Pret")
        XCTAssertNil(coffee.usualTimeOfDay)
        let page = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(page.usualTimeOfDay, .morning)
        XCTAssertEqual(page.purchasesThisMonth, 2)
        XCTAssertNil(page.topMerchantSharePercent)
    }

    func testRefundsTodayAndBudgetedShare() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var refund = tx("back", 700, date(3, 4, 10), .shopping)
        refund.direction = .credit
        try repository.apply([refund, tx("shop", 3_000, date(3, 4, 9), .shopping), tx("food", 1_000, date(3, 2), .groceries)],
                             refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.refundsToday, Refunds(count: 1, totalMinor: 700))

        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 5_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.budgetedSharePercent, 30, "£10 of £33 (shopping is £23 after the refund)")
    }

    func testMerchantCountsAndMostLeft() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("a", 1_000, date(3, 2), .groceries), tx("b", 500, date(3, 3), .eatingOut), tx("c", 300, date(3, 4), .shopping),
                              tx("d", 800, date(2, 2), .groceries), tx("e", 900, date(2, 20), .groceries)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 5_000, .eatingOut: 2_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.merchantCount, 3)
        XCTAssertEqual(model.previousMerchantCount, 1, "1–10 February only")
        XCTAssertEqual(model.merchantCountChange, 2)
        XCTAssertEqual(model.mostLeft?.category, .groceries)
        XCTAssertEqual(model.mostLeft?.remainingMinor, 4_000)
    }

    func testMerchantRefundsMonthShareAndMerchantsToday() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var refund = tx("p3", 200, date(3, 5), .coffee)
        refund.direction = .credit
        var pret = [tx("p1", 400, date(3, 1), .coffee), tx("p2", 400, date(3, 4, 9), .coffee), refund, tx("p4", 300, date(3, 4, 11), .coffee)]
        for index in pret.indices { pret[index].merchant = "Pret" }
        try repository.apply(pret + [tx("costa", 1_100, date(3, 4, 15), .coffee)], refreshedAccountIDs: [])
        let page = SpendingHistoryModel(scope: .merchant("Pret"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(page.refunds, Refunds(count: 1, totalMinor: 200))
        XCTAssertEqual(page.shareOfThisMonthPercent, 45, "£9 of £20")
        XCTAssertEqual(page.averagePurchaseThisMonthMinor, 300, "£9 over three purchases")
        let coffee = SpendingHistoryModel(scope: .category(.coffee), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(coffee.refunds, Refunds(count: 1, totalMinor: 200), "A category's refunds too")
        XCTAssertNil(coffee.shareOfThisMonthPercent)

        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.purchaseCountToday, 3)
        XCTAssertEqual(today.merchantCountToday, 2)
        XCTAssertEqual(today.averagePurchaseToday, 600)
        XCTAssertEqual(today.lastPurchaseToday?.id, "costa", "15:00, after Pret at 09:00 and 11:00")
        XCTAssertEqual(today.smallestPurchaseToday?.id, "p4")
        XCTAssertEqual(page.smallestPayment?.id, "p4", "£3 against £4; the refund isn't a payment")
        XCTAssertEqual(coffee.mostFrequentMerchant?.merchant, "Pret")
        XCTAssertNil(page.mostFrequentMerchant, "Only for a category")
    }

    func testAveragePerSpendingDayBusiestDayAndAPagesLowestMonth() throws {
        let repository = try gymHistory()
        try repository.apply([tx("a", 1_000, date(3, 2, 9), .groceries), tx("b", 500, date(3, 2, 12), .coffee),
                              tx("c", 300, date(3, 2, 17), .coffee), tx("d", 2_000, date(3, 5), .shopping)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.largePaymentThresholdMinor = 1_000
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.largePurchases, LargePurchases(count: 3, totalMinor: 5_499), "£10 or more: PureGym, a and d")
        XCTAssertEqual(model.averagePerSpendingDayMinor, 2_100, "£62.99 over 1, 2 and 5 March")
        XCTAssertEqual(model.busiestDay, DayPurchases(day: calendar.startOfDay(for: date(3, 2)), count: 3))

        var extra = tx("g4", 5_000, date(2, 10), .health)
        extra.merchant = "Spin Studio"
        try repository.apply([extra], refreshedAccountIDs: [])
        let health = SpendingHistoryModel(scope: .category(.health), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertEqual(health.lowestMonth?.start, date(1, 1, 0), "March is still under way")
        XCTAssertEqual(health.lowestMonth?.amountMinor, 2_499)
        let gym = SpendingHistoryModel(scope: .merchant("PureGym"), repository: repository, calendar: calendar, now: { self.date(3, 10) })
        XCTAssertNil(gym.lowestMonth, "Every month is the same")
    }

    func testSpendingDaysOutsideRegularAndMostOver() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let starts = [calendar.date(from: DateComponents(year: 2023, month: 12, day: 1, hour: 12))!, date(1, 1), date(2, 1), date(3, 1)]
        var netflix = starts.enumerated().map { tx("n\($0.offset)", 1_099, $0.element, .subscriptions) }
        for index in netflix.indices { netflix[index].merchant = "Netflix" }
        try repository.apply(netflix + [tx("a", 1_000, date(3, 2), .groceries), tx("b", 500, date(3, 3), .eatingOut),
                                        tx("c", 3_000, date(3, 5), .shopping)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 500, .eatingOut: 100]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.spendingDays?.days, 4)
        XCTAssertEqual(model.spendingDays?.of, 10, "1–10 March")
        XCTAssertEqual(model.recurring.map(\.merchant), ["Netflix"])
        XCTAssertEqual(model.outsideRegularMinor, 4_500)
        XCTAssertEqual(model.mostOver?.category, .groceries, "£5 over beats £4")
        XCTAssertEqual(model.topCategoryShare, TopCategoryShare(category: .shopping, percent: 54), "£30 of £55.99")
    }

    func testTodaysTopCategory() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("coffee", 450, date(3, 4, 8), .coffee)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 4, 18) })
        model.reloadFromCache()
        XCTAssertNil(model.topCategoryToday, "Not with one purchase")
        try repository.apply([tx("coffee2", 350, date(3, 4, 10), .coffee), tx("lunch", 600, date(3, 4, 13), .eatingOut)],
                             refreshedAccountIDs: [])
        model.reloadFromCache()
        XCTAssertEqual(model.topCategoryToday, CategorySpend(category: .coffee, amountMinor: 800))
    }

    func testMostFrequentMerchantBiggestCategoryRiseAndUnusedBudgets() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        var coffees = [tx("c1", 400, date(3, 1, 8), .coffee), tx("c2", 400, date(3, 2, 8), .coffee), tx("c3", 400, date(3, 3, 8), .coffee)]
        for index in coffees.indices { coffees[index].merchant = "Pret" }
        try repository.apply(coffees + [tx("feb", 1_000, date(2, 2), .groceries), tx("mar", 3_000, date(3, 2), .groceries)],
                             refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.groceries: 10_000, .travel: 5_000]
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 4, 18) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.mostFrequentMerchant?.merchant, "Pret")
        XCTAssertEqual(model.mostFrequentMerchant?.paymentCount, 3)
        XCTAssertEqual(model.biggestCategoryRise, CategoryChange(category: .groceries, currentMinor: 3_000, previousMinor: 1_000))
        XCTAssertEqual(model.unusedBudgets.map(\.category), [.travel])

        model.showPreviousMonth()
        XCTAssertNil(model.mostFrequentMerchant)
        XCTAssertTrue(model.unusedBudgets.isEmpty, "Only for this month")
    }

    func testWhatPaymentsThatMayHaveStoppedCostAYear() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let late = InsightsViewModel(repository: try gymHistory(), settings: settings, calendar: calendar, now: { self.date(4, 8) },
                                      computesOffMain: false)
        late.reload()
        XCTAssertEqual(late.mayHaveStoppedYearlyMinor, 29_988, "Twelve payments of £24.99")
    }

    func testThisWeekOnToday() throws {
        var sundayFirst = calendar
        sundayFirst.firstWeekday = 1
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        // Sunday 3 March 2024 starts the week.
        try repository.apply([tx("sat", 9_000, date(3, 2), .shopping), tx("sun", 500, date(3, 3), .coffee),
                              tx("tue", 1_000, date(3, 5), .groceries), tx("wed", 200, date(3, 6, 9), .coffee)], refreshedAccountIDs: [])
        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let wednesday = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                       calendar: sundayFirst, now: { self.date(3, 6, 18) })
        wednesday.reloadFromCache()
        XCTAssertEqual(wednesday.weekSoFarMinor, 1_700)
        let sunday = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                    calendar: sundayFirst, now: { self.date(3, 3, 18) })
        sunday.reloadFromCache()
        XCTAssertNil(sunday.weekSoFarMinor, "On the week's first day it's just today")
    }

    func testAMerchantsYearAndACategorysSameMonthLastYear() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        func lastYear(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2023, month: month, day: day, hour: 12))! }
        var gym = [tx("a", 3_000, lastYear(2, 10), .health), tx("b", 700, lastYear(3, 2), .health), tx("c", 3_000, lastYear(6, 1), .health),
                   tx("d", 3_000, date(2, 10), .health), tx("e", 3_000, date(3, 1), .health)]
        for index in gym.indices { gym[index].merchant = "Gym" }
        try repository.apply(gym, refreshedAccountIDs: [])

        let page = SpendingHistoryModel(scope: .merchant("Gym"), repository: repository, calendar: calendar, now: { self.date(3, 4) })
        XCTAssertEqual(page.yearSoFar?.totalMinor, 6_000)
        XCTAssertEqual(page.yearSoFar?.lastYearSameStretchMinor, 3_700, "1 January to 4 March 2023")
        XCTAssertNil(page.sameMonthLastYearMinor, "Only for a category")

        let health = SpendingHistoryModel(scope: .category(.health), repository: repository, calendar: calendar, now: { self.date(3, 4) })
        XCTAssertEqual(health.sameMonthLastYearMinor, 700, "1 to 4 March 2023")
        XCTAssertNil(health.yearSoFar, "Only for a merchant")
    }

    func testTimeOfDayOverBudgetAgainAndAUsualMonth() throws {
        let (model, settings) = try makeModel(now: date(3, 10, 18))
        XCTAssertEqual(model.timeOfDay.map(\.amountMinor), [400, 3_500, 0, 0], "Coffee at 8am; the rest at noon")
        XCTAssertGreaterThan(try XCTUnwrap(model.projectedAgainstAverageMinor), 0, "Heading past February's £80")

        settings.categoryBudgets = [.groceries: 500, .eatingOut: 1_000]
        model.reload()
        XCTAssertEqual(model.overAgain, [.groceries], "Eating out is over now but wasn't in February")
    }

    func testPurchasesTodayAndAMerchantsUsualDay() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        // Saturdays 2, 9 and 16 March 2024 and Tuesday the 5th.
        var market = [tx("s1", 2_000, date(3, 2), .groceries), tx("s2", 2_000, date(3, 9), .groceries),
                      tx("s3", 2_000, date(3, 16), .groceries), tx("t1", 2_000, date(3, 5), .groceries)]
        for index in market.indices { market[index].merchant = "Market" }
        var tesco = tx("big", 5_000, date(3, 10), .groceries)
        tesco.merchant = "Tesco"
        try repository.apply(market + [tesco, tx("today1", 300, date(3, 20, 8), .coffee), tx("today2", 900, date(3, 20, 13), .eatingOut)],
                             refreshedAccountIDs: [])

        let page = SpendingHistoryModel(scope: .merchant("Market"), repository: repository, calendar: calendar, now: { self.date(3, 20) })
        XCTAssertEqual(page.usualWeekday, 7)
        XCTAssertEqual(page.weekdayName(7), calendar.standaloneWeekdaySymbols[6])
        XCTAssertNil(page.biggestPurchase, "Only for a category")
        let groceries = SpendingHistoryModel(scope: .category(.groceries), repository: repository, calendar: calendar,
                                             now: { self.date(3, 20) })
        XCTAssertEqual(groceries.biggestPurchase?.merchant, "Tesco")
        XCTAssertEqual(groceries.usualWeekday, 7, "Categories have one too: three of the five payments were on Saturdays")

        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   calendar: calendar, now: { self.date(3, 20, 18) })
        today.reloadFromCache()
        XCTAssertEqual(today.purchaseCountToday, 2)
    }

    func testRegularPaymentsStillToComeThisMonth() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertTrue(model.recurringStillToCome.allSatisfy { $0.nextExpected < date(4, 1, 0) })
    }

    func testPastMonthsCompareWholeMonths() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        model.showPreviousMonth()
        XCTAssertFalse(model.isCurrentMonth)
        XCTAssertTrue(model.canGoForward)
        XCTAssertEqual(model.totalMinor, 8_000)
        XCTAssertEqual(model.previousTotalMinor, 0)
        XCTAssertNil(model.changeFromPrevious, "Nothing in January to compare with")
        XCTAssertEqual(model.daily.count, 29)

        model.showNextMonth()
        XCTAssertTrue(model.isCurrentMonth)
        model.showNextMonth()
        XCTAssertTrue(model.isCurrentMonth, "Never past this month")
    }

    func testSixMonthTrendAveragesFinishedMonths() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.trend.count, 6)
        XCTAssertEqual(model.trend.first?.month, calendar.date(from: DateComponents(year: 2023, month: 10, day: 1)),
                       "October to March")
        XCTAssertEqual(model.trend.suffix(2).map(\.amountMinor), [8_000, 3_900])
        XCTAssertEqual(model.trendAverageMinor, 8_000, "March is still going, so only February counts")

        model.showPreviousMonth()
        XCTAssertEqual(model.trend.last?.amountMinor, 8_000, "Ends with the month shown")
        XCTAssertEqual(model.trendAverageMinor, 8_000)
    }

    func testBudgetsAreSavedOnThisDeviceAndTracked() throws {
        let (model, settings) = try makeModel(now: date(3, 4, 18))
        model.setBudgets([.eatingOut: 2_000, .groceries: 10_000, .coffee: 0])
        XCTAssertEqual(settings.categoryBudgets, [.eatingOut: 2_000, .groceries: 10_000])
        XCTAssertEqual(model.budgets.map(\.category), [.eatingOut, .groceries])
        XCTAssertEqual(model.budgets.first?.level, .over)
        XCTAssertEqual(model.budgets.first?.remainingMinor, -500)

        // Kept across launches, and not part of the synced (unencrypted) account settings.
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        let first = AppSettings(defaults: defaults)
        let changedAt = first.changedAt
        first.categoryBudgets = [.travel: 50_000]
        XCTAssertEqual(AppSettings(defaults: defaults).categoryBudgets, [.travel: 50_000])
        XCTAssertEqual(first.changedAt, changedAt, "Budgets don't count as a synced settings change")

        first.resetToDefaults()
        XCTAssertTrue(AppSettings(defaults: defaults).categoryBudgets.isEmpty, "Deleting all data removes budgets")
    }

    func testRegularPaymentsAreFoundInHistory() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        try repository.apply([
            tx("g1", 2_499, date(1, 1), .health), tx("g2", 2_499, date(2, 1), .health), tx("g3", 2_499, date(3, 1), .health),
        ].map { var gym = $0; gym.merchant = "PureGym"; return gym }, refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) },
                                      computesOffMain: false)
        model.reload()
        XCTAssertEqual(model.recurring.map(\.merchant), ["PureGym"])
        XCTAssertEqual(model.recurringMonthlyTotalMinor, 2_499)
    }

    private func gymHistory() throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([
            tx("g1", 2_499, date(1, 1), .health), tx("g2", 2_499, date(2, 1), .health), tx("g3", 2_499, date(3, 1), .health),
        ].map { var gym = $0; gym.merchant = "PureGym"; return gym }, refreshedAccountIDs: [])
        return repository
    }

    func testAHiddenRegularPaymentLeavesTheListsUntilShownAgain() throws {
        let repository = try gymHistory()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 28) },
                                      computesOffMain: false)
        model.reload()
        let gym = try XCTUnwrap(model.recurring.first)
        XCTAssertEqual(model.recurringYearlyTotalMinor, 2_499 * 12)
        settings.renewalReminders = [gym.id]

        model.hide(gym)
        XCTAssertTrue(model.recurring.isEmpty)
        XCTAssertEqual(model.hiddenRecurring.map(\.merchant), ["PureGym"])
        XCTAssertEqual(model.recurringYearlyTotalMinor, 0)
        XCTAssertTrue(settings.renewalReminders.isEmpty, "No reminder for a hidden payment")

        let sync = TransactionSyncService(bank: MockBankService(connected: false), repository: repository,
                                          defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let today = TodayViewModel(repository: repository, bank: MockBankService(connected: false), sync: sync,
                                   hiddenRegularPayments: { settings.hiddenRegularPayments }, calendar: calendar,
                                   now: { self.date(3, 28) })
        today.reloadFromCache()
        XCTAssertTrue(today.upcoming.isEmpty, "Not shown as coming up on Today either")

        model.show(gym)
        XCTAssertEqual(model.recurring.map(\.merchant), ["PureGym"])
        today.reloadFromCache()
        XCTAssertEqual(today.upcoming.map(\.merchant), ["PureGym"], "Due 1 April")

        settings.resetToDefaults()
        XCTAssertTrue(settings.hiddenRegularPayments.isEmpty)
    }

    private final class FakeScheduler: NotificationScheduling {
        var allowed = true
        var scheduled: [(id: String, body: String, date: Date)] = []
        var cancelled: [String] = []

        func requestAuthorization() async -> Bool { allowed }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled.append((id, body, date)) }
        func deliver(id: String, title: String, body: String) async {}
        func cancel(id: String) { cancelled.append(id) }
    }

    func testARenewalReminderTheEveningBefore() async throws {
        let repository = try gymHistory()
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let scheduler = FakeScheduler()
        let service = RenewalReminderService(settings: settings, repository: repository, scheduler: scheduler, calendar: calendar)
        let now = date(3, 10)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { now },
                                      computesOffMain: false)
        model.reload()
        let gym = try XCTUnwrap(model.recurring.first)

        scheduler.allowed = false
        let refused = await service.setReminder(true, for: gym, now: now)
        XCTAssertFalse(refused)
        XCTAssertFalse(service.isOn(for: gym))

        scheduler.allowed = true
        let on = await service.setReminder(true, for: gym, now: now)
        XCTAssertTrue(on)
        XCTAssertEqual(scheduler.scheduled.map(\.id), [RenewalReminderService.notificationID(gym)])
        XCTAssertEqual(scheduler.scheduled.first?.date, calendar.date(from: DateComponents(year: 2024, month: 3, day: 31, hour: 18)),
                       "18:00 the day before 1 April")
        XCTAssertTrue(scheduler.scheduled.first?.body.contains("£24.99") == true)

        await service.update(now: now)
        XCTAssertEqual(scheduler.scheduled.count, 1, "Nothing changed: not rescheduled")

        await service.setReminder(false, for: gym, now: now)
        XCTAssertTrue(scheduler.cancelled.contains(RenewalReminderService.notificationID(gym)))
        XCTAssertFalse(service.isOn(for: gym))

        XCTAssertNil(RenewalReminderPlan.make(for: gym, now: date(3, 31, 19), calendar: calendar), "Too late")
    }


    func testBudgetAmountsShowAsTyped() {
        XCTAssertEqual(BudgetEditorView.text(for: 15_000), "150")
        XCTAssertEqual(BudgetEditorView.text(for: 1_250), "12.50")
        XCTAssertEqual(BudgetEditorView.text(for: 5), "0.05")
    }
}
