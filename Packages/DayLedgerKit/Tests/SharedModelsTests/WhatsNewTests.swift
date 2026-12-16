import Foundation
@testable import SharedModels
import XCTest

final class WhatsNewTests: XCTestCase {
    private let releases = [
        WhatsNew.Release(version: "0.2.0", items: [WhatsNew.Item(id: "a", symbolName: "a")]),
        WhatsNew.Release(version: "0.3.0", items: [WhatsNew.Item(id: "b", symbolName: "b")]),
        WhatsNew.Release(version: "0.10.0", items: [WhatsNew.Item(id: "c", symbolName: "c")]),
    ]

    private func ids(current: String, lastSeen: String?, existing: Bool = true) -> [String] {
        WhatsNew.itemsToShow(current: current, lastSeen: lastSeen, isExistingUser: existing, releases: releases).map(\.id)
    }

    func testAFirstInstallShowsNothing() {
        XCTAssertEqual(ids(current: "0.3.0", lastSeen: nil, existing: false), [])
    }

    func testAnUpdateFromBeforeTheFeatureShowsTheRunningVersion() {
        XCTAssertEqual(ids(current: "0.3.0", lastSeen: nil), ["b"])
        XCTAssertEqual(ids(current: "0.3.1", lastSeen: nil), [], "No items for a bug-fix version")
    }

    func testAnUpdateShowsEveryVersionSinceTheLastOneSeenNewestFirst() {
        XCTAssertEqual(ids(current: "0.10.0", lastSeen: "0.2.0"), ["c", "b"])
        XCTAssertEqual(ids(current: "0.3.0", lastSeen: "0.1.0"), ["b", "a"])
    }

    func testTheSameOrAnOlderVersionShowsNothing() {
        XCTAssertEqual(ids(current: "0.3.0", lastSeen: "0.3.0"), [])
        XCTAssertEqual(ids(current: "0.2.0", lastSeen: "0.3.0"), [])
    }

    func testVersionsCompareByNumberNotText() {
        XCTAssertEqual(WhatsNew.compare("0.10.0", "0.9.1"), .orderedDescending)
        XCTAssertEqual(WhatsNew.compare("1.2", "1.2.0"), .orderedSame)
        XCTAssertEqual(WhatsNew.compare("1.0", "1.0.1"), .orderedAscending)
    }

    func testTheShippedListIsInOrderWithUniqueItems() {
        let versions = WhatsNew.releases.map(\.version)
        XCTAssertEqual(versions, versions.sorted { WhatsNew.compare($0, $1) == .orderedAscending })
        let all = WhatsNew.releases.flatMap(\.items).map(\.id)
        XCTAssertEqual(all.count, Set(all).count)
        XCTAssertFalse(WhatsNew.latestItems.isEmpty)
    }
}
