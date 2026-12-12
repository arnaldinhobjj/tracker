@testable import SharedModels
import XCTest

final class GoalPlanningTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private var now: Date { date(2026, 12, 12) }

    private func goal(_ name: String = "Holiday", id: String? = nil, target: Int = 120_000, saved: Int = 0,
                      by targetDate: Date? = nil) -> SavingsGoal {
        SavingsGoal(id: id ?? name, name: name, targetMinor: target, savedMinor: saved, targetDate: targetDate)
    }

    // MARK: Amounts

    func testTypedAmounts() {
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "1200"), 120_000)
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "£1,200"), 120_000)
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: " 12.50 "), 1_250)
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "12,5"), 1_250)
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: ""))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "abc"))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "-5"))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "12.345"))
    }

    func testZeroIsOnlyAnAmountWhenAllowed() {
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "0"))
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "0", allowingZero: true), 0)
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "£0.00", allowingZero: true), 0)
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "25", allowingZero: true), 2_500)
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "", allowingZero: true))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "0.", allowingZero: true))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "0.000", allowingZero: true))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "zero", allowingZero: true))
    }

    func testAnAmountOverTheMaximumIsRefused() {
        XCTAssertEqual(GoalAmount.minorUnits(fromTyped: "1000000000"), GoalAmount.maximumMinor)
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "1000000000.01"))
        XCTAssertNil(GoalAmount.minorUnits(fromTyped: "99999999999999999999999999"))
    }

    func testTextForAnAmountField() {
        XCTAssertEqual(GoalAmount.typedText(forMinorUnits: 120_000), "1200")
        XCTAssertEqual(GoalAmount.typedText(forMinorUnits: 1_250), "12.50")
        XCTAssertEqual(GoalAmount.typedText(forMinorUnits: 1_205), "12.05")
        XCTAssertEqual(GoalAmount.typedText(forMinorUnits: 0), "")
        XCTAssertEqual(GoalAmount.typedText(forMinorUnits: -5), "")
        for amount in [1, 99, 100, 1_205, 120_000] {
            XCTAssertEqual(GoalAmount.minorUnits(fromTyped: GoalAmount.typedText(forMinorUnits: amount)), amount)
        }
    }

    // MARK: Adding money

    func testAddingMoney() {
        let added = goal(saved: 30_000).adding(2_550)
        XCTAssertEqual(added.savedMinor, 32_550)
        XCTAssertEqual(added.id, "Holiday")
        XCTAssertEqual(added.targetMinor, 120_000)
    }

    func testAddingMoneyCanPassTheTarget() {
        let added = goal(target: 10_000, saved: 9_000).adding(5_000)
        XCTAssertEqual(added.savedMinor, 14_000)
        XCTAssertTrue(added.isReached)
        XCTAssertEqual(added.remainingMinor, 0)
    }

    func testAddingNothingOrLessChangesNothing() {
        let start = goal(saved: 30_000)
        XCTAssertEqual(start.adding(0), start)
        XCTAssertEqual(start.adding(-100), start)
    }

    func testAddingStartsFromNothingForANegativeBalanceAndStopsAtTheMaximum() {
        XCTAssertEqual(goal(saved: -500).adding(1_000).savedMinor, 1_000)
        XCTAssertEqual(goal(saved: GoalAmount.maximumMinor - 10).adding(1_000).savedMinor, GoalAmount.maximumMinor)
        XCTAssertEqual(goal(saved: 5).adding(Int.max).savedMinor, GoalAmount.maximumMinor)
    }

    // MARK: Editing

    func testAnEditKeepsWhatChangedElsewhereMeanwhile() {
        let opened = goal(id: "g1", target: 120_000, saved: 30_000)
        // Another device added £100 while the form was open; the user only renamed the goal.
        let latest = goal(id: "g1", target: 120_000, saved: 40_000)
        var edited = opened
        edited.name = "Summer holiday"

        let result = latest.applying(edited, editedFrom: opened)

        XCTAssertEqual(result, SavingsGoal(id: "g1", name: "Summer holiday", targetMinor: 120_000, savedMinor: 40_000))
    }

    func testAnEditedFieldWinsOverAChangeElsewhere() {
        let opened = goal(id: "g1", target: 120_000, saved: 30_000, by: date(2027, 6, 1))
        let latest = goal("Renamed elsewhere", id: "g1", target: 150_000, saved: 40_000, by: date(2027, 6, 1))
        var edited = opened
        edited.savedMinor = 25_000
        edited.targetDate = nil

        let result = latest.applying(edited, editedFrom: opened)

        XCTAssertEqual(result, SavingsGoal(id: "g1", name: "Renamed elsewhere", targetMinor: 150_000, savedMinor: 25_000))
    }

    func testAnEditWithNothingChangedElsewhereIsTheEditedGoal() {
        let opened = goal(id: "g1", target: 120_000, saved: 30_000)
        var edited = opened
        edited.name = "Trip"
        edited.targetMinor = 99_900
        XCTAssertEqual(opened.applying(edited, editedFrom: opened), edited)
        XCTAssertEqual(opened.applying(opened, editedFrom: opened), opened)
    }

    // MARK: Status

    func testStatusOfAReachedGoal() {
        XCTAssertEqual(goal(target: 10_000, saved: 10_000, by: date(2026, 1, 1)).status(now: now, calendar: calendar), .reached)
    }

    func testStatusOfAnOverdueGoal() {
        XCTAssertEqual(goal(saved: 20_000, by: date(2026, 12, 11)).status(now: now, calendar: calendar),
                       .overdue(remainingMinor: 100_000))
    }

    func testStatusWithATargetDateGivesTheMonthlyAmount() {
        // 12 Dec to 12 Jun is six months: £1,000 left is £166.67 a month, rounded up.
        XCTAssertEqual(goal(saved: 20_000, by: date(2027, 6, 12)).status(now: now, calendar: calendar),
                       .monthly(amountMinor: 16_667, months: 6))
        // Due today still counts as one month.
        XCTAssertEqual(goal(saved: 20_000, by: now).status(now: now, calendar: calendar),
                       .monthly(amountMinor: 100_000, months: 1))
    }

    func testStatusWithoutATargetDate() {
        XCTAssertEqual(goal(saved: 20_000).status(now: now, calendar: calendar), .open(remainingMinor: 100_000))
    }

    // MARK: The form

    func testANewFormIsEmptyAndCannotBeSaved() {
        let draft = GoalDraft(suggestedDate: GoalDraft.suggestedDate(now: now, calendar: calendar))
        XCTAssertEqual(draft.problems, [.nameMissing, .targetInvalid])
        XCTAssertFalse(draft.isValid)
        XCTAssertNil(draft.goal())
        XCTAssertFalse(draft.hasTargetDate)
        XCTAssertEqual(draft.targetDate, calendar.startOfDay(for: date(2027, 6, 12)))
        // Empty fields aren't mistakes yet.
        XCTAssertFalse(draft.showsWarning(for: .nameMissing))
        XCTAssertFalse(draft.showsWarning(for: .targetInvalid))
        XCTAssertFalse(draft.showsWarning(for: .savedInvalid))
    }

    func testAFilledInFormMakesAGoal() {
        var draft = GoalDraft(suggestedDate: now)
        draft.name = "  New bike "
        draft.targetText = "£850"
        let made = draft.goal(id: "g1", calendar: calendar)
        XCTAssertEqual(made, SavingsGoal(id: "g1", name: "New bike", targetMinor: 85_000, savedMinor: 0, targetDate: nil))
        XCTAssertTrue(draft.isValid)

        draft.savedText = "100.50"
        draft.hasTargetDate = true
        draft.targetDate = date(2027, 3, 1, 17)
        XCTAssertEqual(draft.goal(id: "g1", calendar: calendar),
                       SavingsGoal(id: "g1", name: "New bike", targetMinor: 85_000, savedMinor: 10_050,
                                   targetDate: calendar.startOfDay(for: date(2027, 3, 1))))
    }

    func testTheFormRefusesWrongAmounts() {
        var draft = GoalDraft(suggestedDate: now)
        draft.name = "Car"
        draft.targetText = "lots"
        draft.savedText = "some"
        XCTAssertEqual(draft.problems, [.targetInvalid, .savedInvalid])
        XCTAssertTrue(draft.showsWarning(for: .targetInvalid))
        XCTAssertTrue(draft.showsWarning(for: .savedInvalid))
        XCTAssertNil(draft.goal())

        draft.targetText = "0"
        draft.savedText = "0"
        XCTAssertEqual(draft.problems, [.targetInvalid], "A target of nothing isn't a goal; nothing saved yet is fine")
    }

    func testANameOfOnlySpacesIsMissingAndALongOneIsCut() {
        var draft = GoalDraft(suggestedDate: now)
        draft.targetText = "10"
        draft.name = "   "
        XCTAssertEqual(draft.problems, [.nameMissing])
        draft.name = String(repeating: "a", count: 59) + " bcd"
        XCTAssertEqual(draft.goal()?.name, String(repeating: "a", count: 59))
    }

    func testEditingAGoalFillsInTheFormAndKeepsItsID() {
        let existing = goal(id: "g7", target: 120_050, saved: 30_000, by: date(2027, 8, 1, 0))
        var draft = GoalDraft(goal: existing, suggestedDate: now)
        XCTAssertEqual(draft.name, "Holiday")
        XCTAssertEqual(draft.targetText, "1200.50")
        XCTAssertEqual(draft.savedText, "300")
        XCTAssertTrue(draft.hasTargetDate)
        XCTAssertEqual(draft.goal(id: existing.id, calendar: calendar), existing, "Saving without a change changes nothing")

        draft.hasTargetDate = false
        draft.savedText = ""
        XCTAssertEqual(draft.goal(id: existing.id, calendar: calendar),
                       SavingsGoal(id: "g7", name: "Holiday", targetMinor: 120_050, savedMinor: 0, targetDate: nil))

        let undated = GoalDraft(goal: goal(), suggestedDate: now)
        XCTAssertFalse(undated.hasTargetDate)
        XCTAssertEqual(undated.targetDate, now)
        XCTAssertEqual(undated.savedText, "")
    }

    // MARK: The list

    func testGoalsAreListedSoonestFirstThenUndatedThenReached() {
        let overview = GoalsOverview([
            goal("Zebra fund"),
            goal("Done", target: 5_000, saved: 5_000, by: date(2026, 1, 1)),
            goal("Summer", by: date(2027, 7, 1)),
            goal("apple fund"),
            goal("Late", by: date(2026, 11, 1)),
            goal("Also done", target: 5_000, saved: 9_000),
            goal("Spring", by: date(2027, 3, 1)),
        ], now: now, calendar: calendar)

        XCTAssertEqual(overview.goals.map(\.name), ["Late", "Spring", "Summer", "apple fund", "Zebra fund", "Also done", "Done"])
        XCTAssertEqual(overview.reachedCount, 2)
    }

    func testGoalsWithTheSameNameAndDateKeepASteadyOrder() {
        let first = GoalsOverview([goal("Trip", id: "b"), goal("Trip", id: "a")], now: now, calendar: calendar)
        let second = GoalsOverview([goal("Trip", id: "a"), goal("Trip", id: "b")], now: now, calendar: calendar)
        XCTAssertEqual(first.goals.map(\.id), ["a", "b"])
        XCTAssertEqual(first, second)
    }

    func testTotals() {
        let overview = GoalsOverview([
            goal("Holiday", target: 120_000, saved: 30_000, by: date(2027, 6, 12)),
            // Over-saved: counts up to its target, so it can't hide what the others still need.
            goal("Bike", target: 50_000, saved: 80_000),
            goal("Rainy day", target: 30_000, saved: 0, by: date(2027, 3, 12)),
            goal("Late", target: 10_000, saved: 0, by: date(2026, 12, 1)),
        ], now: now, calendar: calendar)

        XCTAssertEqual(overview.targetMinor, 210_000)
        XCTAssertEqual(overview.savedMinor, 80_000)
        XCTAssertEqual(overview.remainingMinor, 130_000)
        XCTAssertEqual(overview.fraction, 80_000.0 / 210_000.0, accuracy: 0.0001)
        // £900 over 6 months plus £300 over 3; the reached and the overdue goal add nothing.
        XCTAssertEqual(overview.monthlyNeededMinor, 15_000 + 10_000)
    }

    func testNoGoals() {
        let overview = GoalsOverview([], now: now, calendar: calendar)
        XCTAssertTrue(overview.isEmpty)
        XCTAssertEqual(overview.fraction, 0)
        XCTAssertEqual(overview.savedMinor, 0)
        XCTAssertEqual(overview.monthlyNeededMinor, 0)
        XCTAssertTrue(overview.preview().shown.isEmpty)
        XCTAssertEqual(overview.preview().hiddenCount, 0)
    }

    func testTheCardShowsTheFirstThreeGoals() {
        let overview = GoalsOverview([
            goal("A", by: date(2027, 1, 1)), goal("B", by: date(2027, 2, 1)), goal("C", by: date(2027, 3, 1)),
            goal("D", by: date(2027, 4, 1)), goal("E", target: 100, saved: 100),
        ], now: now, calendar: calendar)
        let preview = overview.preview()
        XCTAssertEqual(preview.shown.map(\.name), ["A", "B", "C"])
        XCTAssertEqual(preview.hiddenCount, 2)
    }
}
