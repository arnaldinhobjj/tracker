import Foundation

/// What's new in each version of DayLedger, and which of it to show after an update.
///
/// After an update (never a first install), one sheet lists the items of every version newer than
/// the last one seen, up to the running version. The words for each item live in the app
/// (`WhatsNewView`); this list only says which items belong to which version.
public enum WhatsNew {
    /// One new thing: an id the app maps to a title and a line, and an SF Symbol.
    public struct Item: Equatable, Hashable, Sendable, Identifiable {
        public let id: String
        public let symbolName: String

        public init(id: String, symbolName: String) {
            self.id = id
            self.symbolName = symbolName
        }
    }

    public struct Release: Equatable, Sendable {
        public let version: String
        public let items: [Item]

        public init(version: String, items: [Item]) {
            self.version = version
            self.items = items
        }
    }

    /// The releases with something to tell, oldest first. Add a release here (and its words in
    /// `WhatsNewView`) with the version it ships in (MARKETING_VERSION in project.yml).
    public static let releases: [Release] = [
        Release(version: "0.2.0", items: [
            Item(id: "yearRecap", symbolName: "sparkles.rectangle.stack"),
            Item(id: "rollover", symbolName: "arrow.uturn.forward.circle"),
            Item(id: "renameMerchant", symbolName: "character.cursor.ibeam"),
            Item(id: "tags", symbolName: "number"),
            Item(id: "paceAlert", symbolName: "gauge.with.needle"),
            Item(id: "appearance", symbolName: "circle.lefthalf.filled"),
        ]),
    ]

    /// Where the last version seen is kept, in the app's preferences.
    public static let lastSeenKey = "whatsNew.lastSeenVersion"

    /// What to show now, newest version first, and the version to remember as seen.
    ///
    /// - Parameters:
    ///   - lastSeen: The version recorded last time; nil on a first install, or on the first
    ///     launch of a version that has this feature.
    ///   - isExistingUser: Someone who used DayLedger before this launch (finished onboarding).
    ///     With no `lastSeen`, they've updated from a version before this feature, so they see the
    ///     running version's items; a new user sees nothing.
    public static func itemsToShow(current: String, lastSeen: String?, isExistingUser: Bool,
                                   releases: [Release] = releases) -> [Item] {
        guard let lastSeen else {
            guard isExistingUser else { return [] }
            return releases.filter { compare($0.version, current) == .orderedSame }.flatMap(\.items)
        }
        guard compare(lastSeen, current) == .orderedAscending else { return [] }
        return releases
            .filter { compare($0.version, lastSeen) == .orderedDescending && compare($0.version, current) != .orderedDescending }
            .sorted { compare($0.version, $1.version) == .orderedDescending }
            .flatMap(\.items)
    }

    /// The newest release's items, for UI tests and previews.
    public static var latestItems: [Item] { releases.last?.items ?? [] }

    /// Compares dotted version numbers part by part ("0.10.0" is after "0.9.1"; "1.2" equals "1.2.0").
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}
