import SharedModels
import UIKit
import XCTest
@testable import DayLedger

@MainActor
final class QuickActionsTests: XCTestCase {
    // MARK: Quick actions

    func testEachShortcutTypeLeadsBackToItsAction() {
        for action in QuickAction.allCases {
            XCTAssertEqual(QuickAction(shortcutType: action.shortcutItem.type), action)
        }
        XCTAssertNil(QuickAction(shortcutType: "com.example.other"), "Only DayLedger's own shortcuts are handled")
    }

    func testTheMenuOffersTodayAddToAGoalAndSearchInThatOrder() {
        XCTAssertEqual(QuickAction.menuOrder, [.today, .addToGoal, .search])
        XCTAssertEqual(Set(QuickAction.menuOrder), Set(QuickAction.allCases), "Every action is on the menu once")
        for action in QuickAction.allCases {
            XCTAssertFalse(action.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: action.systemImage), "\(action.systemImage) isn't an SF Symbol")
        }
    }

    func testEachActionOpensItsScreenOverTheRightTab() {
        XCTAssertEqual(QuickAction.today.tab, .today)
        XCTAssertNil(QuickAction.today.sheet, "Today is the tab itself")
        XCTAssertEqual(QuickAction.search.tab, .today)
        XCTAssertEqual(QuickAction.search.sheet, .search)
        XCTAssertEqual(QuickAction.addToGoal.tab, .insights, "Goals live on Insights")
        XCTAssertEqual(QuickAction.addToGoal.sheet, .addToGoal)
    }

    func testATappedShortcutWaitsUntilTheScreensCanShowIt() {
        let center = QuickActionCenter()
        let navigation = AppNavigation()
        let items = ItemLinkCenter()
        items.open(.merchant("PureGym"))

        XCTAssertFalse(center.perform(shortcutType: "com.example.other"))
        XCTAssertNil(center.pending)

        XCTAssertTrue(center.perform(shortcutType: QuickAction.search.rawValue))
        XCTAssertEqual(center.pending, .search)
        XCTAssertNil(center.presented, "Nothing is shown before the app is ready")

        center.showPending(navigation: navigation, items: items)
        XCTAssertNil(center.pending)
        XCTAssertEqual(center.presented, .search)
        XCTAssertEqual(navigation.requestedTab, .today)
        XCTAssertNil(items.presented, "A page an earlier search result opened would cover the search")

        // Nothing pending: showing again changes nothing.
        center.presented = nil
        center.showPending(navigation: navigation, items: items)
        XCTAssertNil(center.presented)
    }

    func testOtherDataDropsAWaitingShortcut() {
        let center = QuickActionCenter()
        center.perform(shortcutType: QuickAction.addToGoal.rawValue)
        center.presented = .search
        center.reset()
        XCTAssertNil(center.pending)
        XCTAssertNil(center.presented)
    }

    // MARK: Add to a goal

    func testWithoutGoalsAddToAGoalOffersToCreateOne() {
        XCTAssertEqual(AddToGoalStep(goals: []), .createFirstGoal)
    }

    func testOneGoalStillShortGoesStraightToTheAmount() {
        let holiday = SavingsGoal(id: "h", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)
        let car = SavingsGoal(id: "c", name: "Car", targetMinor: 50_000, savedMinor: 50_000)
        XCTAssertEqual(AddToGoalStep(goals: [holiday]), .addMoney(goalID: "h"))
        XCTAssertEqual(AddToGoalStep(goals: [car, holiday]), .addMoney(goalID: "h"), "A reached goal isn't offered")
    }

    func testSeveralGoalsArePickedFromAndReachedOnesAreLeftOut() {
        let holiday = SavingsGoal(id: "h", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)
        let deposit = SavingsGoal(id: "d", name: "Deposit", targetMinor: 900_000)
        let car = SavingsGoal(id: "c", name: "Car", targetMinor: 50_000, savedMinor: 50_000)
        XCTAssertEqual(AddToGoalStep(goals: [holiday, car, deposit]), .pick(goalIDs: ["h", "d"]))
    }

    func testWhenEveryGoalIsReachedTheyCanStillBeToppedUp() {
        let car = SavingsGoal(id: "c", name: "Car", targetMinor: 50_000, savedMinor: 50_000)
        let bike = SavingsGoal(id: "b", name: "Bike", targetMinor: 20_000, savedMinor: 25_000)
        XCTAssertEqual(AddToGoalStep(goals: [car]), .addMoney(goalID: "c"))
        XCTAssertEqual(AddToGoalStep(goals: [car, bike]), .pick(goalIDs: ["c", "b"]))
    }

    // MARK: App icons

    func testEachIconNamesASetInTheAssetCatalog() {
        XCTAssertNil(AppIconChoice.standard.alternateIconName)
        XCTAssertNil(AppIconChoice.standard.previewImageName)
        let alternates = AppIconChoice.allCases.compactMap(\.alternateIconName)
        XCTAssertEqual(alternates, ["AppIcon-Midnight", "AppIcon-Mint", "AppIcon-Sunrise"],
                       "Must match ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES in project.yml")
        for choice in AppIconChoice.allCases {
            guard let preview = choice.previewImageName else { continue }
            XCTAssertNotNil(UIImage(named: preview), "\(preview) is missing from the asset catalog")
        }
    }

    func testTheCurrentIconIsReadBackFromItsName() {
        for choice in AppIconChoice.allCases {
            XCTAssertEqual(AppIconChoice(alternateIconName: choice.alternateIconName), choice)
        }
        XCTAssertEqual(AppIconChoice(alternateIconName: "AppIcon-FromALaterVersion"), .standard)
    }

    func testMidnightIsFreeAndTheOtherAlternatesComeWithPro() {
        XCTAssertFalse(AppIconChoice.standard.needsPro)
        XCTAssertFalse(AppIconChoice.midnight.needsPro)
        XCTAssertTrue(AppIconChoice.mint.needsPro)
        XCTAssertTrue(AppIconChoice.sunrise.needsPro)
    }

    func testAProIconWithoutProAsksForProInstead() {
        let access: [ProAccess] = [.available, .signInRequired, .subscriptionRequired, .checking, .unavailable]
        for level in access {
            XCTAssertEqual(AppIconChoice.standard.action(access: level), .apply)
            XCTAssertEqual(AppIconChoice.midnight.action(access: level), .apply, "Free icons work without an account")
        }
        XCTAssertEqual(AppIconChoice.mint.action(access: .available), .apply)
        XCTAssertEqual(AppIconChoice.mint.action(access: .signInRequired), .requestPro)
        XCTAssertEqual(AppIconChoice.mint.action(access: .subscriptionRequired), .requestPro)
        XCTAssertEqual(AppIconChoice.sunrise.action(access: .checking), .requestPro)
        XCTAssertEqual(AppIconChoice.sunrise.action(access: .unavailable), .unavailable)
    }
}
