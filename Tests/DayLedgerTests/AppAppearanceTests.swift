import SwiftUI
import XCTest
@testable import DayLedger

final class AppAppearanceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        suiteName = "AppAppearanceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testSystemFollowsTheDeviceAndTheOthersForceTheirScheme() {
        XCTAssertNil(AppAppearance.system.colorScheme)
        XCTAssertEqual(AppAppearance.light.colorScheme, .light)
        XCTAssertEqual(AppAppearance.dark.colorScheme, .dark)
        XCTAssertEqual(AppAppearance.allCases, [.system, .light, .dark], "The picker's order")
    }

    func testNothingStoredMeansSystem() {
        XCTAssertEqual(AppAppearance.stored(in: defaults), .system)
    }

    func testTheStoredChoiceIsRead() {
        defaults.set(AppAppearance.dark.rawValue, forKey: AppAppearance.defaultsKey)
        XCTAssertEqual(AppAppearance.stored(in: defaults), .dark)
        defaults.set(AppAppearance.light.rawValue, forKey: AppAppearance.defaultsKey)
        XCTAssertEqual(AppAppearance.stored(in: defaults), .light)
    }

    func testAnUnknownValueReadsAsSystem() {
        defaults.set("sepia", forKey: AppAppearance.defaultsKey)
        XCTAssertEqual(AppAppearance.stored(in: defaults), .system)
    }

    func testClearingTheDefaultsGoesBackToSystem() {
        // "Delete all my data" removes every key in environment.defaults.
        defaults.set(AppAppearance.dark.rawValue, forKey: AppAppearance.defaultsKey)
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
        XCTAssertEqual(AppAppearance.stored(in: defaults), .system)
    }
}
