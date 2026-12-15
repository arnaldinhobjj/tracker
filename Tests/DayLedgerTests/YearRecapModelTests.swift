import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class YearRecapModelTests: XCTestCase {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    /// A model over 120 days of sample transactions up to `now` (or over an empty store).
    private func makeModel(now: Date, defaults: UserDefaults, source: YearRecapModel.Source = .repository,
                           filled: Bool = true) throws -> YearRecapModel {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        if filled {
            try repository.apply(SampleData.transactions(asOf: now, calendar: calendar), refreshedAccountIDs: [])
        }
        let model = YearRecapModel(repository: repository, budgets: { SampleData.budgets }, defaults: defaults,
                                   source: source, now: { now }, calendar: calendar)
        model.reload()
        return model
    }

    func testOfferedFromMidDecemberToMidJanuaryOnly() throws {
        let december = try makeModel(now: date(2024, 12, 20), defaults: makeDefaults())
        XCTAssertEqual(december.recap?.year, 2024)
        XCTAssertEqual(december.recap?.isWholeYear, false)
        XCTAssertTrue(december.showsBanner)

        let january = try makeModel(now: date(2025, 1, 10), defaults: makeDefaults())
        XCTAssertEqual(january.recap?.year, 2024, "January looks back at the year just ended")
        XCTAssertEqual(january.recap?.isWholeYear, true)
        XCTAssertTrue(january.showsBanner)

        for outside in [date(2024, 12, 14), date(2025, 1, 16), date(2024, 8, 1)] {
            let model = try makeModel(now: outside, defaults: makeDefaults())
            XCTAssertNil(model.recap)
            XCTAssertFalse(model.showsBanner)
        }
    }

    func testOpeningFromTheBannerPutsItAwayForTheRestOfTheWindow() throws {
        let defaults = makeDefaults()
        let model = try makeModel(now: date(2024, 12, 20), defaults: defaults)
        model.open(fromBanner: true)
        XCTAssertTrue(model.isShowingStory)
        XCTAssertFalse(model.showsBanner)
        XCTAssertEqual(defaults.string(forKey: YearRecapModel.dismissedKey), "2024")
        XCTAssertNotNil(model.recap, "Still reachable from Insights")

        XCTAssertFalse(try makeModel(now: date(2025, 1, 5), defaults: defaults).showsBanner, "Same year in January")
        XCTAssertTrue(try makeModel(now: date(2025, 12, 16), defaults: defaults).showsBanner, "Next year's story")
    }

    func testNothingWithoutEnoughHistory() throws {
        let empty = try makeModel(now: date(2024, 12, 20), defaults: makeDefaults(), filled: false)
        XCTAssertNil(empty.recap)
        XCTAssertFalse(empty.showsBanner)
        empty.open(fromBanner: true)
        XCTAssertFalse(empty.isShowingStory)
    }

    func testUITestsSeeNoYearStoryUnlessTheyAskForIt() throws {
        XCTAssertEqual(YearRecapModel.Source.from(arguments: ["app"]), .repository)
        XCTAssertEqual(YearRecapModel.Source.from(arguments: ["app", "-UITestMockData"]), .off)
        XCTAssertEqual(YearRecapModel.Source.from(arguments: ["app", "-UITestMockData", "-UITestRecap"]), .off,
                       "The monthly recap's tests keep their banner")
        XCTAssertEqual(YearRecapModel.Source.from(arguments: ["app", "-UITestMockData", "-UITestYearRecap"]), .sample)
        XCTAssertEqual(YearRecapModel.Source.from(arguments: ["app", "-sampleData.active", "YES"]), .off,
                       "Sample-data UI tests keep their screens")

        let off = try makeModel(now: date(2024, 12, 20), defaults: makeDefaults(), source: .off)
        XCTAssertNil(off.recap)

        // Sample source: last year's story from sample data, with the banner on any date.
        let sample = try makeModel(now: date(2024, 7, 20), defaults: makeDefaults(), source: .sample, filled: false)
        XCTAssertEqual(sample.recap?.year, 2023)
        XCTAssertEqual(sample.recap?.isWholeYear, true)
        XCTAssertNotNil(sample.recap?.previousTotalMinor, "Two years of sample data cover the comparison")
        XCTAssertTrue(sample.showsBanner)
        XCTAssertTrue(sample.usesSampleData)
        XCTAssertFalse(try makeModel(now: date(2024, 12, 20), defaults: makeDefaults()).usesSampleData)
        sample.dismissBanner()
        sample.reload()
        XCTAssertFalse(sample.showsBanner)
    }

    // MARK: Wording

    func testSlidesAndWording() {
        let year = calendar.dateInterval(of: .year, for: date(2024, 6, 1))!
        let recap = YearRecap(
            year: 2024, period: year, isWholeYear: true, totalMinor: 1_200_000, previousTotalMinor: 1_300_000,
            topCategories: [CategorySpend(category: .groceries, amountMinor: 300_000),
                            CategorySpend(category: .eatingOut, amountMinor: 120_000)],
            topMerchants: [MerchantSpend(merchant: "Tesco", amountMinor: 210_000, paymentCount: 52)],
            biggestMonth: MonthlySpend(month: date(2024, 12, 1), amountMinor: 150_000),
            quietestMonth: MonthlySpend(month: date(2024, 2, 1), amountMinor: 60_000),
            streak: .init(kind: .withinAllowance, days: 21), noSpendDays: 40, paymentCount: 800)
        let text = YearRecapText(recap: recap)
        XCTAssertEqual(text.title, "Your 2024 in review")
        let slides = text.slides
        XCTAssertEqual(slides.map(\.page), [.total, .topCategories, .topMerchants, .months, .streak, .noSpendDays, .payments])

        XCTAssertEqual(slides[0].headline, "£12,000.00")
        XCTAssertEqual(slides[0].detail, "That's £1,000.00 less than in 2023.")
        XCTAssertEqual(slides[0].tone, .positive)
        XCTAssertEqual(slides[1].rows.map(\.title), ["Groceries", "Eating out"])
        XCTAssertTrue(slides[1].rows[0].value.hasPrefix("£3,000.00 · 25"), slides[1].rows[0].value)
        XCTAssertEqual(slides[2].headline, "Tesco")
        XCTAssertEqual(slides[2].detail, "£2,100.00 over 52 payments.")
        XCTAssertTrue(slides[3].detail.contains("£1,500.00"), slides[3].detail)
        XCTAssertEqual(slides[4].headline, "21 days")
        XCTAssertEqual(slides[5].headline, "40 days")
        XCTAssertEqual(slides[6].headline, "800 payments")
        XCTAssertEqual(slides[6].detail, "An average of £15.00 each.")
    }

    func testAYearSoFarComparesTheSameDates() {
        let year = calendar.dateInterval(of: .year, for: date(2024, 6, 1))!
        let period = DateInterval(start: year.start, end: date(2024, 12, 20))
        let rise = YearRecapText(recap: YearRecap(year: 2024, period: period, isWholeYear: false, totalMinor: 150_000,
                                                  previousTotalMinor: 140_000))
        XCTAssertEqual(rise.slides.map(\.page), [.total])
        XCTAssertEqual(rise.slides[0].detail, "So far this year. That's £100.00 more than over the same dates in 2023.")
        XCTAssertEqual(rise.slides[0].tone, .warning)

        let alone = YearRecapText(recap: YearRecap(year: 2024, period: period, isWholeYear: false, totalMinor: 150_000))
        XCTAssertTrue(alone.slides[0].detail.contains("enough of 2023"), alone.slides[0].detail)
    }

    func testShareCardWordingHasNoAmounts() {
        let card = ShareCardText(year: .topCategories(year: 2024, categories: [.groceries, .eatingOut, .transport],
                                                      sharePercents: [28, 14, 9]))
        XCTAssertEqual(card.kicker, "Top categories of 2024")
        XCTAssertEqual(card.headline, "Groceries")
        XCTAssertEqual(card.detail, "28% of my year.")
        XCTAssertEqual(card.footnote, "Then Eating out (14%) and Transport (9%).")
        XCTAssertFalse([card.kicker, card.lead, card.headline, card.detail, card.footnote ?? ""].joined().contains("£"))

        let total = ShareCardText(year: .total(year: 2024, changePercent: -8, paymentCount: 1))
        XCTAssertEqual(total.headline, "8% less")
        XCTAssertEqual(total.detail, "than in 2023.")
        XCTAssertEqual(total.footnote, "1 payment")
        XCTAssertEqual(ShareCardText.shareTitle(year: .payments(year: 2024, count: 3)), "My 2024 on DayLedger")
    }
}
