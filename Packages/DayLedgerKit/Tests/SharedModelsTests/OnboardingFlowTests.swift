@testable import SharedModels
import XCTest

final class OnboardingFlowTests: XCTestCase {
    private func shouldShow(completed: Bool = false, uiTesting: Bool = false, arguments: [String] = [], bank: Bool = false) -> Bool {
        OnboardingFlow.shouldShow(hasCompleted: completed, isUITesting: uiTesting, arguments: arguments, hasBankConnection: bank)
    }

    func testStepsRunInOrderAndFinishAfterTheLast() {
        var flow = OnboardingFlow()
        XCTAssertEqual(flow.step, .welcome)
        XCTAssertFalse(flow.isFinished)

        flow.advance()
        XCTAssertEqual(flow.step, .connectBank)
        flow.advance()
        XCTAssertEqual(flow.step, .summaries)
        XCTAssertFalse(flow.isFinished, "Still on the last step until it is completed or skipped")

        flow.advance()
        XCTAssertTrue(flow.isFinished)
        XCTAssertEqual(flow.step, .summaries)

        flow.advance()
        XCTAssertTrue(flow.isFinished, "Advancing a finished flow changes nothing")
        XCTAssertEqual(flow.step, .summaries)
    }

    func testThereAreThreeStepsAndOnlyTheFirstCannotBeSkipped() {
        XCTAssertEqual(OnboardingStep.allCases, [.welcome, .connectBank, .summaries])
        XCTAssertFalse(OnboardingStep.welcome.isSkippable)
        XCTAssertTrue(OnboardingStep.connectBank.isSkippable)
        XCTAssertTrue(OnboardingStep.summaries.isSkippable)
    }

    func testShownOnFirstLaunchOnly() {
        XCTAssertTrue(shouldShow())
        XCTAssertFalse(shouldShow(completed: true))
    }

    func testNotShownToSomeoneWhoAlreadyConnectedABank() {
        XCTAssertFalse(shouldShow(bank: true), "Used DayLedger before onboarding existed")
    }

    func testUITestsSkipItUnlessTheLaunchArgumentAsks() {
        XCTAssertFalse(shouldShow(uiTesting: true, arguments: ["-UITestMockData"]))
        XCTAssertTrue(shouldShow(uiTesting: true, arguments: ["-UITestMockData", OnboardingFlow.launchArgument]))
        XCTAssertTrue(shouldShow(completed: true, uiTesting: true, arguments: [OnboardingFlow.launchArgument], bank: true),
                      "The launch argument wins over everything else")
        XCTAssertEqual(OnboardingFlow.launchArgument, "-UITestOnboarding")
    }
}
