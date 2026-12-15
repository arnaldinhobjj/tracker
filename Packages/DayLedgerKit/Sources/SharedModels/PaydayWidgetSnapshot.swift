import Foundation

/// What the Until payday widget shows: the forecast's range, written by the app to the App Group.
/// Only the figures the widget needs; never the transactions or balances themselves.
public struct PaydayWidgetSnapshot: Codable, Equatable, Sendable {
    public enum Outlook: String, Codable, Sendable {
        case comfortable, tight, short
    }

    /// Start of the day pay is expected.
    public var payday: Date
    public var currency: String
    public var lowMinor: Int
    public var likelyMinor: Int
    public var highMinor: Int
    public var outlook: Outlook
    public var generatedAt: Date

    public init(payday: Date, currency: String, lowMinor: Int, likelyMinor: Int, highMinor: Int, outlook: Outlook, generatedAt: Date) {
        self.payday = payday
        self.currency = currency
        self.lowMinor = lowMinor
        self.likelyMinor = likelyMinor
        self.highMinor = highMinor
        self.outlook = outlook
        self.generatedAt = generatedAt
    }

    public init(_ forecast: PaydayForecast, generatedAt: Date) {
        let outlook: Outlook = switch forecast.outlook {
        case .comfortable: .comfortable
        case .tight: .tight
        case .short: .short
        }
        self.init(payday: forecast.payday, currency: forecast.currency, lowMinor: forecast.lowMinor,
                  likelyMinor: forecast.likelyMinor, highMinor: forecast.highMinor, outlook: outlook, generatedAt: generatedAt)
    }

    /// Days from the start of `now`'s day to payday; nil once payday has come (the forecast is
    /// out of date until the app works out the next one).
    public func daysLeft(at now: Date, calendar: Calendar = .current) -> Int? {
        guard let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: payday).day, days >= 1 else {
            return nil
        }
        return days
    }

    /// Whether the widget would look the same (ignores `generatedAt`).
    public func hasSameContent(as other: PaydayWidgetSnapshot) -> Bool {
        var a = self, b = other
        a.generatedAt = .distantPast
        b.generatedAt = .distantPast
        return a == b
    }

    public static let placeholder = PaydayWidgetSnapshot(
        payday: Calendar.current.date(byAdding: .day, value: 9, to: Calendar.current.startOfDay(for: Date())) ?? Date(),
        currency: "GBP", lowMinor: 42_000, likelyMinor: 51_000, highMinor: 61_000, outlook: .comfortable, generatedAt: Date())
}

/// Reads and writes the Until payday widget's snapshot as JSON in the shared App Group container.
public struct PaydayWidgetStore: Sendable {
    public static let widgetKind = "DayLedgerPaydayWidget"
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `nil` when the App Group isn't available (e.g. unsigned simulator builds).
    public init?(appGroupID: String, fileManager: FileManager = .default) {
        guard let snapshotStore = WidgetSnapshotStore(appGroupID: appGroupID, fileManager: fileManager) else { return nil }
        self.init(fileURL: snapshotStore.fileURL.deletingLastPathComponent().appendingPathComponent("payday-forecast.json"))
    }

    public func load() -> PaydayWidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PaydayWidgetSnapshot.self, from: data)
    }

    public func save(_ snapshot: PaydayWidgetSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
