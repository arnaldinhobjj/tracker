import XCTest
@testable import SharedModels

final class WidgetGuideTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func used(at date: Date, earliest: Date? = nil) -> WidgetGuideState {
        WidgetGuidePolicy.registeringUse(WidgetGuideState(), at: date, earliestKnownUse: earliest)
    }

    // MARK: A week of use

    func testFirstUseIsRememberedAndNeverMovesLater() {
        var state = used(at: start)
        XCTAssertEqual(state.firstUse, start)
        state = WidgetGuidePolicy.registeringUse(state, at: start.addingTimeInterval(3 * day))
        XCTAssertEqual(state.firstUse, start)
    }

    func testAnOlderFirstOpenFromAnotherFeatureCounts() {
        let older = start.addingTimeInterval(-30 * day)
        let state = used(at: start, earliest: older)
        XCTAssertEqual(state.firstUse, older)
        XCTAssertTrue(WidgetGuidePolicy.isDue(state, now: start))
    }

    func testNotDueBeforeAWeek() {
        let state = used(at: start)
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: start))
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: start.addingTimeInterval(7 * day - 1)))
    }

    func testDueAfterAWeek() {
        XCTAssertTrue(WidgetGuidePolicy.isDue(used(at: start), now: start.addingTimeInterval(7 * day)))
    }

    func testNotDueWithoutAnyUse() {
        XCTAssertFalse(WidgetGuidePolicy.isDue(WidgetGuideState(), now: start))
    }

    // MARK: Showing and closing

    func testDontShowAgainStopsIt() {
        let week = start.addingTimeInterval(7 * day)
        var state = WidgetGuidePolicy.recordingShown(used(at: start), at: week)
        state = WidgetGuidePolicy.recordingDismissal(state, dontShowAgain: true)
        XCTAssertTrue(state.isFinished)
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: week.addingTimeInterval(365 * day)))
    }

    func testClosingAllowsOneMoreShowingTwoWeeksLater() {
        let week = start.addingTimeInterval(7 * day)
        var state = WidgetGuidePolicy.recordingShown(used(at: start), at: week)
        state = WidgetGuidePolicy.recordingDismissal(state, dontShowAgain: false)
        XCTAssertFalse(state.isFinished)
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: week.addingTimeInterval(14 * day - 1)))
        let later = week.addingTimeInterval(14 * day)
        XCTAssertTrue(WidgetGuidePolicy.isDue(state, now: later))

        state = WidgetGuidePolicy.recordingShown(state, at: later)
        state = WidgetGuidePolicy.recordingDismissal(state, dontShowAgain: false)
        XCTAssertEqual(state.timesShown, 2)
        XCTAssertTrue(state.isFinished)
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: later.addingTimeInterval(60 * day)))
    }

    func testAClockSetBackwardsIsTooSoon() {
        let week = start.addingTimeInterval(7 * day)
        let state = WidgetGuidePolicy.recordingShown(used(at: start), at: week)
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: week.addingTimeInterval(-30 * day)))
    }

    // MARK: Installed widgets

    func testFindingAWidgetFinishesIt() {
        let state = WidgetGuidePolicy.recordingWidgetFound(used(at: start))
        XCTAssertFalse(WidgetGuidePolicy.isDue(state, now: start.addingTimeInterval(30 * day)))
    }

    func testOnlyDayLedgerWidgetKindsCount() {
        XCTAssertTrue(WidgetGuidePolicy.hasDayLedgerWidget(installedKinds: ["com.other.Weather", WidgetSnapshotStore.widgetKind]))
        XCTAssertTrue(WidgetGuidePolicy.hasDayLedgerWidget(installedKinds: [WidgetSnapshotStore.streakWidgetKind]))
        XCTAssertFalse(WidgetGuidePolicy.hasDayLedgerWidget(installedKinds: ["com.other.Weather"]))
        XCTAssertFalse(WidgetGuidePolicy.hasDayLedgerWidget(installedKinds: []))
    }

    func testStateSurvivesEncoding() throws {
        let state = WidgetGuideState(firstUse: start, timesShown: 1, lastShown: start.addingTimeInterval(day), isFinished: false)
        let decoded = try JSONDecoder().decode(WidgetGuideState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded, state)
    }
}
