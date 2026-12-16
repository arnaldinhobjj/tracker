import Foundation

/// The small, pre-computed payload the widget reads from the App Group container.
/// The widget never touches the database or the network.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var merchant: String
        public var amountMinor: Int
        public var currency: String
        public var isCredit: Bool
        public var time: Date?
        public var symbolName: String
        public var isPending: Bool

        public init(id: String, merchant: String, amountMinor: Int, currency: String, isCredit: Bool, time: Date?, symbolName: String, isPending: Bool) {
            self.id = id
            self.merchant = merchant
            self.amountMinor = amountMinor
            self.currency = currency
            self.isCredit = isCredit
            self.time = time
            self.symbolName = symbolName
            self.isPending = isPending
        }

        public var formattedAmount: String {
            let base = MoneyFormatting.string(minorUnits: amountMinor, currencyCode: currency)
            return isCredit ? "+\(base)" : base
        }
    }

    /// Start of the day the totals refer to.
    public var day: Date
    public var generatedAt: Date
    public var totalSpentMinor: Int
    public var currency: String
    public var transactionCount: Int
    /// Newest first, at most `maxItems`.
    public var latest: [Item]
    public var hasBankConnection: Bool
    public var needsReconnect: Bool
    /// This month's budgets and what's been spent against them, for Siri. Nil without budgets
    /// (and in snapshots written by versions before budgets were included).
    public var budgets: Budgets?
    /// Regular payments expected in the next week, soonest first, for Siri. Nil in snapshots
    /// written by versions before this was included.
    public var upcoming: [UpcomingPayment]?
    /// This month's spending so far, for Siri. Nil in snapshots from earlier versions.
    public var monthTotal: MonthTotal?
    /// Yesterday and a typical day, for Siri and the daily summary. Nil in snapshots from earlier
    /// versions.
    public var recentDays: RecentDays?
    /// The under-budget streak, for the streak widget. Nil without budgets, and in snapshots
    /// from earlier versions.
    public var streak: Streak?
    /// Today's spending per category (`SpendCategory` raw value), for the category widget. Nil in
    /// snapshots from earlier versions.
    public var todayByCategory: [String: Int]?

    /// A regular payment expected soon.
    public struct UpcomingPayment: Codable, Equatable, Sendable {
        public var merchant: String
        public var amountMinor: Int
        public var date: Date

        public init(merchant: String, amountMinor: Int, date: Date) {
            self.merchant = merchant
            self.amountMinor = amountMinor
            self.date = date
        }
    }

    /// Budgets as they stood when the snapshot was written.
    public struct Budgets: Codable, Equatable, Sendable {
        public struct Entry: Codable, Equatable, Sendable {
            /// `SpendCategory` raw value (kept as text so a newer category doesn't stop an older
            /// app reading the file).
            public var category: String
            public var limitMinor: Int
            public var spentMinor: Int
            /// The amount the user set, before rollover. Nil in snapshots from earlier versions.
            public var setMinor: Int?
            /// Whether the budget rolls over into next month. Nil in snapshots from earlier versions.
            public var rollsOver: Bool?

            public init(category: String, limitMinor: Int, spentMinor: Int, setMinor: Int? = nil, rollsOver: Bool? = nil) {
                self.category = category
                self.limitMinor = limitMinor
                self.spentMinor = spentMinor
                self.setMinor = setMinor
                self.rollsOver = rollsOver
            }
        }

        /// Start of the month the figures are for.
        public var month: Date
        public var entries: [Entry]

        public init(month: Date, entries: [Entry]) {
            self.month = month
            self.entries = entries
        }

        public init?(month: Date, statuses: [BudgetStatus]) {
            guard !statuses.isEmpty else { return nil }
            self.init(month: month, entries: statuses.map {
                Entry(category: $0.category.rawValue, limitMinor: $0.limitMinor, spentMinor: $0.spentMinor,
                      setMinor: $0.setMinor, rollsOver: BudgetRollover.isEnabled(for: $0.category))
            })
        }

        /// The budgets as statuses (any category this version doesn't know is left out).
        public var statuses: [BudgetStatus] {
            entries.compactMap { entry in
                SpendCategory(rawValue: entry.category).map {
                    BudgetStatus(category: $0, limitMinor: entry.limitMinor, spentMinor: entry.spentMinor)
                }
            }
        }
    }

    public static let maxItems = 3

    public init(day: Date, generatedAt: Date, totalSpentMinor: Int, currency: String = "GBP", transactionCount: Int,
                latest: [Item], hasBankConnection: Bool, needsReconnect: Bool, budgets: Budgets? = nil,
                upcoming: [UpcomingPayment]? = nil, monthTotal: MonthTotal? = nil,
                recentDays: RecentDays? = nil, streak: Streak? = nil, todayByCategory: [String: Int]? = nil) {
        self.day = day
        self.generatedAt = generatedAt
        self.totalSpentMinor = totalSpentMinor
        self.currency = currency
        self.transactionCount = transactionCount
        self.latest = latest
        self.hasBankConnection = hasBankConnection
        self.needsReconnect = needsReconnect
        self.budgets = budgets
        self.upcoming = upcoming
        self.monthTotal = monthTotal
        self.recentDays = recentDays
        self.streak = streak
        self.todayByCategory = todayByCategory
    }

    /// Builds a snapshot for the day containing `now`.
    public static func make(from transactions: [BankTransaction], now: Date, calendar: Calendar = .current,
                            hasBankConnection: Bool, needsReconnect: Bool, budgets: Budgets? = nil,
                            upcoming: [UpcomingPayment]? = nil, monthTotal: MonthTotal? = nil,
                recentDays: RecentDays? = nil, streak: Streak? = nil) -> WidgetSnapshot {
        let today = SpendingCalculator.transactions(transactions, on: now, calendar: calendar)
        let items = today.prefix(maxItems).map { transaction in
            Item(
                id: transaction.id,
                merchant: transaction.merchant,
                amountMinor: transaction.amountMinor,
                currency: transaction.currency,
                isCredit: transaction.direction == .credit,
                time: transaction.hasTime ? transaction.timestamp : nil,
                symbolName: transaction.category.symbolName,
                isPending: transaction.isPending
            )
        }
        return WidgetSnapshot(
            day: calendar.startOfDay(for: now),
            generatedAt: now,
            totalSpentMinor: SpendingCalculator.netSpendMinor(today),
            currency: today.first?.currency ?? "GBP",
            transactionCount: today.count,
            latest: Array(items),
            hasBankConnection: hasBankConnection,
            needsReconnect: needsReconnect,
            budgets: budgets,
            upcoming: upcoming,
            monthTotal: monthTotal,
            recentDays: recentDays,
            streak: streak,
            todayByCategory: SpendingInsights.byCategoryRaw(today)
        )
    }

    /// What the widget should show at `date`. After midnight a stale snapshot shows an empty day
    /// rather than yesterday's spending.
    public func displayed(at date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        guard !calendar.isDate(date, inSameDayAs: day) else { return self }
        var empty = self
        empty.day = calendar.startOfDay(for: date)
        empty.totalSpentMinor = 0
        empty.transactionCount = 0
        empty.latest = []
        empty.todayByCategory = [:]
        return empty
    }

    /// Whether the widgets would look the same: everything but `generatedAt` and the recent days
    /// (which only Siri and the daily summary read, so a change there is saved without reloading
    /// the widgets). The budgets, upcoming payments and month's total stay in: the large and
    /// category widgets show them. So does the streak: the streak widget shows it.
    public func widgetLooksTheSame(as other: WidgetSnapshot) -> Bool {
        var a = self, b = other
        a.recentDays = nil
        b.recentDays = nil
        return a.hasSameContent(as: b)
    }

    /// Ignores `generatedAt`, so rewriting identical data doesn't trigger a widget reload.
    public func hasSameContent(as other: WidgetSnapshot) -> Bool {
        var a = self, b = other
        a.generatedAt = .distantPast
        b.generatedAt = .distantPast
        return a == b
    }

    public static let placeholder = WidgetSnapshot(
        day: Calendar.current.startOfDay(for: Date()),
        generatedAt: Date(),
        totalSpentMinor: 2_552,
        transactionCount: 4,
        latest: [
            Item(id: "1", merchant: "Tesco Express", amountMinor: 1_287, currency: "GBP", isCredit: false, time: Date(), symbolName: "cart", isPending: true),
            Item(id: "2", merchant: "Pret A Manger", amountMinor: 645, currency: "GBP", isCredit: false, time: Date(), symbolName: "fork.knife", isPending: false),
            Item(id: "3", merchant: "Costa Coffee", amountMinor: 340, currency: "GBP", isCredit: false, time: Date(), symbolName: "cup.and.saucer", isPending: false),
        ],
        hasBankConnection: true,
        needsReconnect: false
    )
}

/// Reads and writes the snapshot as JSON in the shared App Group container.
public struct WidgetSnapshotStore: Sendable {
    public static let widgetKind = "DayLedgerSpendWidget"
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `nil` when the App Group isn't available (e.g. unsigned simulator builds).
    public init?(appGroupID: String, fileManager: FileManager = .default) {
        guard !appGroupID.isEmpty,
              let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else { return nil }
        self.init(fileURL: container.appendingPathComponent("widget-snapshot.json"))
    }

    public func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public func save(_ snapshot: WidgetSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        // Readable after first unlock so the lock screen widget can show it.
        try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// "Hide amounts" in a widget's Edit Widget settings: amounts show as "••••", the style of the
/// app's eye button. Percentages, counts, names and dates still show.
public enum WidgetAmounts {
    public static let mask = "••••"

    public static func money(minorUnits: Int, currencyCode: String, hidden: Bool) -> String {
        hidden ? mask : MoneyFormatting.string(minorUnits: minorUnits, currencyCode: currencyCode)
    }

    /// An amount already formatted (a transaction row's).
    public static func amount(_ formatted: String, hidden: Bool) -> String {
        hidden ? mask : formatted
    }
}

public extension WidgetSnapshotStore {
    /// The Lock Screen "Next bill" widget, which reads this snapshot too.
    static let nextBillWidgetKind = "DayLedgerNextBillWidget"
}

public extension WidgetSnapshot {
    /// The next regular payment due, today or later, for the Next bill widget.
    func nextBill(at date: Date, calendar: Calendar = .current) -> UpcomingPayment? {
        displayedUpcoming(at: date, calendar: calendar).first
    }
}
