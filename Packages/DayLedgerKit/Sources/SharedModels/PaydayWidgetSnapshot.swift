import Foundation

/// What the Until payday widget shows: what's left after bills and the usual pace, written by the
/// app to the App Group.
/// Only the figures the widget needs; never the transactions or balances themselves.
public struct PaydayWidgetSnapshot: Codable, Equatable, Sendable {
    /// Start of the day pay is expected.
    public var payday: Date
    public var currency: String
    /// Counted: the balances plus income and minus bills due before payday.
    public var knownMinor: Int
    /// What usual everyday spending comes to a day.
    public var perDayMinor: Int
    /// About what's left on payday at that pace.
    public var likelyMinor: Int
    public var generatedAt: Date

    public init(payday: Date, currency: String, knownMinor: Int, perDayMinor: Int, likelyMinor: Int, generatedAt: Date) {
        self.payday = payday
        self.currency = currency
        self.knownMinor = knownMinor
        self.perDayMinor = perDayMinor
        self.likelyMinor = likelyMinor
        self.generatedAt = generatedAt
    }

    public init(_ forecast: PaydayForecast, generatedAt: Date) {
        self.init(payday: forecast.payday, currency: forecast.currency, knownMinor: forecast.knownMinor,
                  perDayMinor: forecast.perDayMinor, likelyMinor: forecast.likelyMinor, generatedAt: generatedAt)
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
        currency: "GBP", knownMinor: 91_250, perDayMinor: 4_000, likelyMinor: 55_000, generatedAt: Date())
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
