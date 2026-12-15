import Foundation
@testable import SharedModels
import XCTest

final class MerchantRenamesTests: XCTestCase {
    override func tearDown() {
        // The copy in use is shared by the whole process: leave it empty for other tests.
        MerchantRenames.use(MerchantRenames())
        super.tearDown()
    }

    func testARenameAppliesToEveryNameOfTheSameMerchant() {
        var renames = MerchantRenames()
        renames.rename("Tesco Stores", to: "Big shop")
        XCTAssertEqual(renames.displayName(for: "Tesco Stores"), "Big shop")
        XCTAssertEqual(renames.displayName(for: "TESCO STORES 1234 LONDON"), "Big shop")
        XCTAssertEqual(renames.displayName(for: "Tesco"), "Big shop")
        XCTAssertEqual(renames.displayName(for: "Sainsbury's"), "Sainsbury's")
        XCTAssertNil(renames.customName(for: "Costa Coffee"))
    }

    func testAnEmptyNameOrTheBanksOwnNamePutsTheBanksNameBack() {
        var renames = MerchantRenames()
        renames.rename("Amzn Mktp", to: "Amazon")
        XCTAssertEqual(renames.displayName(for: "Amzn Mktp"), "Amazon")
        renames.rename("Amzn Mktp", to: "   ")
        XCTAssertTrue(renames.isEmpty)
        renames.rename("Amzn Mktp", to: "Amazon")
        renames.rename("Amzn Mktp", to: "Amzn Mktp")
        XCTAssertTrue(renames.isEmpty)
        renames.rename("Amzn Mktp", to: nil)
        XCTAssertEqual(renames.displayName(for: "Amzn Mktp"), "Amzn Mktp")
    }

    func testNamesAreTidiedAndCut() {
        XCTAssertEqual(MerchantRenames.cleanName("  Corner   shop \n"), "Corner shop")
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(MerchantRenames.cleanName(long).count, MerchantRenames.maximumNameLength)
    }

    func testAMerchantWithNoNameWordsStillGetsItsOwnKey() {
        XCTAssertEqual(MerchantRenames.key(for: " 1234 "), "1234")
        var renames = MerchantRenames()
        renames.rename("1234", to: "Parking")
        XCTAssertEqual(renames.displayName(for: "1234"), "Parking")
        XCTAssertEqual(renames.displayName(for: "5678"), "5678")
    }

    func testSearchMatchesBothNames() {
        var renames = MerchantRenames()
        renames.rename("Amzn Mktp", to: "Amazon")
        XCTAssertTrue(renames.merchantMatches("Amzn Mktp", query: "amzn"))
        XCTAssertTrue(renames.merchantMatches("Amzn Mktp", query: "amazón"))
        XCTAssertFalse(renames.merchantMatches("Amzn Mktp", query: "tesco"))
        XCTAssertFalse(MerchantRenames().merchantMatches("Amzn Mktp", query: "amazon"))
    }

    func testRenamesAreKeptInDefaultsAndRemovedWhenEmpty() throws {
        let suite = "MerchantRenamesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(MerchantRenames.read(from: defaults).isEmpty)
        var renames = MerchantRenames()
        renames.rename("Pret A Manger", to: "Pret")
        renames.write(to: defaults)
        XCTAssertEqual(MerchantRenames.read(from: defaults), renames)

        renames.rename("Pret A Manger", to: nil)
        renames.write(to: defaults)
        XCTAssertNil(defaults.object(forKey: MerchantRenames.storageKey))
    }

    func testTheCopyInUseIsWhatWasLastUsed() {
        XCTAssertTrue(MerchantRenames.current.isEmpty)
        var renames = MerchantRenames()
        renames.rename("Uber Trip", to: "Taxi")
        MerchantRenames.use(renames)
        XCTAssertEqual(MerchantRenames.current.displayName(for: "UBER TRIP"), "Taxi")
    }
}
