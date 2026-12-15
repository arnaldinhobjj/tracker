import Foundation

/// DayLedger's spending categories: the built-in ones, which bank categories are mapped onto, and
/// the ones the user makes (`CustomCategories`).
///
/// Stored and synced by raw value, so built-in categories are only ever added (older versions read
/// an unknown value as `.other`). A category the user made has a raw value starting with
/// `custom-`; once it is deleted (or on a device that doesn't know it) it reads as `.other`, which
/// is how deleting a category moves its payments to Other.
public struct SpendCategory: RawRepresentable, Codable, CaseIterable, Sendable, Hashable {
    public let rawValue: String

    /// A built-in category, or one of the user's that still exists. A user's category that was
    /// deleted reads as `.other`; any other unknown value is nil.
    public init?(rawValue: String) {
        if Self.builtInRawValues.contains(rawValue) {
            self.rawValue = rawValue
        } else if CustomCategories.isCustomRawValue(rawValue) {
            self.rawValue = CustomCategories.category(withID: rawValue) == nil ? Self.other.rawValue : rawValue
        } else {
            return nil
        }
    }

    private init(builtIn rawValue: String) {
        self.rawValue = rawValue
    }

    /// A user's category (made only by `CustomCategory`, so it isn't checked against the list).
    init(customID: String) {
        self.rawValue = customID
    }

    public static let groceries = SpendCategory(builtIn: "groceries")
    public static let eatingOut = SpendCategory(builtIn: "eatingOut")
    public static let coffee = SpendCategory(builtIn: "coffee")
    public static let transport = SpendCategory(builtIn: "transport")
    public static let shopping = SpendCategory(builtIn: "shopping")
    public static let bills = SpendCategory(builtIn: "bills")
    /// Streaming, software and memberships billed every month or year.
    public static let subscriptions = SpendCategory(builtIn: "subscriptions")
    /// Fuel, charging, parking, servicing and other running costs of a car.
    public static let car = SpendCategory(builtIn: "car")
    /// Rent or mortgage, council tax, energy and water, and DIY and furnishing.
    public static let home = SpendCategory(builtIn: "home")
    public static let entertainment = SpendCategory(builtIn: "entertainment")
    public static let health = SpendCategory(builtIn: "health")
    public static let travel = SpendCategory(builtIn: "travel")
    public static let cash = SpendCategory(builtIn: "cash")
    public static let transfer = SpendCategory(builtIn: "transfer")
    public static let income = SpendCategory(builtIn: "income")
    public static let other = SpendCategory(builtIn: "other")

    /// DayLedger's own categories, in the order they are listed.
    public static let builtIn: [SpendCategory] = [
        .groceries, .eatingOut, .coffee, .transport, .shopping, .bills, .subscriptions, .car, .home,
        .entertainment, .health, .travel, .cash, .transfer, .income, .other,
    ]

    private static let builtInRawValues = Set(builtIn.map(\.rawValue))

    /// Every category that can be chosen now: the built-in ones, with the user's own after the
    /// spending categories (before Cash, Transfer, Income and Other).
    public static var allCases: [SpendCategory] {
        let custom = CustomCategories.all.map(\.category)
        guard !custom.isEmpty, let index = builtIn.firstIndex(of: .cash) else { return builtIn }
        var all = builtIn
        all.insert(contentsOf: custom, at: index)
        return all
    }

    /// True for a category the user made.
    public var isCustom: Bool { CustomCategories.isCustomRawValue(rawValue) }

    /// The user's category behind this one, if it is one that still exists.
    public var custom: CustomCategory? { isCustom ? CustomCategories.category(withID: rawValue) : nil }

    public var displayName: String {
        if isCustom { return custom?.name ?? Self.other.displayName }
        switch rawValue {
        case Self.groceries.rawValue: return String(localized: "Groceries")
        case Self.eatingOut.rawValue: return String(localized: "Eating out")
        case Self.coffee.rawValue: return String(localized: "Coffee")
        case Self.transport.rawValue: return String(localized: "Transport")
        case Self.shopping.rawValue: return String(localized: "Shopping")
        case Self.bills.rawValue: return String(localized: "Bills")
        case Self.subscriptions.rawValue: return String(localized: "Subscriptions")
        case Self.car.rawValue: return String(localized: "Car")
        case Self.home.rawValue: return String(localized: "Home")
        case Self.entertainment.rawValue: return String(localized: "Entertainment")
        case Self.health.rawValue: return String(localized: "Health & fitness")
        case Self.travel.rawValue: return String(localized: "Travel")
        case Self.cash.rawValue: return String(localized: "Cash")
        case Self.transfer.rawValue: return String(localized: "Transfer")
        case Self.income.rawValue: return String(localized: "Income")
        default: return String(localized: "Other")
        }
    }

    /// SF Symbol name used in lists and widgets.
    public var symbolName: String {
        if isCustom { return custom?.symbolName ?? Self.other.symbolName }
        switch rawValue {
        case Self.groceries.rawValue: return "cart"
        case Self.eatingOut.rawValue: return "fork.knife"
        case Self.coffee.rawValue: return "cup.and.saucer"
        case Self.transport.rawValue: return "tram"
        case Self.shopping.rawValue: return "bag"
        case Self.bills.rawValue: return "doc.text"
        case Self.subscriptions.rawValue: return "repeat"
        case Self.car.rawValue: return "car"
        case Self.home.rawValue: return "house"
        case Self.entertainment.rawValue: return "ticket"
        case Self.health.rawValue: return "heart"
        case Self.travel.rawValue: return "airplane"
        case Self.cash.rawValue: return "banknote"
        case Self.transfer.rawValue: return "arrow.left.arrow.right"
        case Self.income.rawValue: return "arrow.down.circle"
        default: return "creditcard"
        }
    }

    /// The colour the user picked (0xRRGGBB), for their own categories only.
    public var colorHex: UInt32? { custom?.colorHex }

    /// Categories added after the first release. Older stored transactions in the category each
    /// replaced are sorted again once (see `TransactionCategoriser.newerCategory`).
    public static let addedInVersion2: Set<SpendCategory> = [.subscriptions, .car, .home]

    /// Categories where the purchase usually happens in person. Used to decide
    /// whether a transaction may be matched to a visit on time alone.
    public var isTypicallyInPerson: Bool {
        // Entertainment is often a subscription (Netflix, Spotify), so it needs a name match. The
        // user's own categories could be anything, so they need one too.
        [.groceries, .eatingOut, .coffee, .shopping, .health, .cash].contains(self)
    }

    // MARK: Codable

    /// Read like the enum this used to be: an unknown built-in value is an error; a deleted
    /// category of the user's reads as `.other`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let category = SpendCategory(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown category \(raw)")
        }
        self = category
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
