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

final class MerchantRenameLogTests: XCTestCase {
    private let early = Date(timeIntervalSince1970: 1_800_000_000)
    private var later: Date { early.addingTimeInterval(60) }

    private func renamed(_ pairs: [(String, String?)]) -> MerchantRenames {
        var renames = MerchantRenames()
        for (merchant, name) in pairs { renames.rename(merchant, to: name) }
        return renames
    }

    func testTheNewerChangeWinsForEachMerchant() {
        let ours = renamed([("AMZN Mktp", "Amazon"), ("TESCO STORES", "Tesco")])
        var ourLog = MerchantRenameLog()
        ourLog.record("AMZN Mktp", in: ours, at: early)
        ourLog.record("TESCO STORES", in: ours, at: later)
        let theirs = renamed([("AMZN Mktp", "Amazon shopping"), ("TESCO STORES", "Big shop")])
        var theirLog = MerchantRenameLog()
        theirLog.record("AMZN Mktp", in: theirs, at: later)
        theirLog.record("TESCO STORES", in: theirs, at: early)

        let merged = MerchantRenameLog.merge(names: ours, log: ourLog, remote: theirLog)
        XCTAssertEqual(merged.names.displayName(for: "AMZN Mktp"), "Amazon shopping", "Theirs is newer")
        XCTAssertEqual(merged.names.displayName(for: "TESCO STORES"), "Tesco", "Ours is newer")
    }

    func testARenameTakenAwayElsewhereIsTakenAwayHere() {
        let ours = renamed([("AMZN Mktp", "Amazon")])
        var ourLog = MerchantRenameLog()
        ourLog.record("AMZN Mktp", in: ours, at: early)
        var theirLog = MerchantRenameLog()
        theirLog.record("AMZN Mktp", in: MerchantRenames(), at: later)

        let merged = MerchantRenameLog.merge(names: ours, log: ourLog, remote: theirLog)
        XCTAssertNil(merged.names.customName(for: "AMZN Mktp"))
        XCTAssertEqual(merged.log.entries.count, 1, "The removal is kept, for the next device")
    }

    func testNamesFromBeforeSyncAreKeptUnlessChangedElsewhere() {
        let ours = renamed([("AMZN Mktp", "Amazon"), ("Pret A Manger", "Pret")])
        var theirLog = MerchantRenameLog()
        theirLog.record("Pret A Manger", in: renamed([("Pret A Manger", "Lunch")]), at: early)

        let merged = MerchantRenameLog.merge(names: ours, log: MerchantRenameLog(), remote: theirLog)
        XCTAssertEqual(merged.names.displayName(for: "AMZN Mktp"), "Amazon", "Sent to the account on the next push")
        XCTAssertEqual(merged.names.displayName(for: "Pret A Manger"), "Lunch")
        XCTAssertEqual(merged.log.entries.count, 2)
        XCTAssertEqual(MerchantRenameLog.merge(names: ours, log: MerchantRenameLog(), remote: nil).names, ours)
    }

    func testTheLogIsKeptInDefaults() {
        let defaults = UserDefaults(suiteName: "renames.log.\(UUID().uuidString)")!
        var log = MerchantRenameLog()
        log.record("AMZN Mktp", in: renamed([("AMZN Mktp", "Amazon")]), at: early)
        log.write(to: defaults)
        XCTAssertEqual(MerchantRenameLog.read(from: defaults), log)
        MerchantRenameLog().write(to: defaults)
        XCTAssertNil(defaults.object(forKey: MerchantRenameLog.storageKey))
    }
}
