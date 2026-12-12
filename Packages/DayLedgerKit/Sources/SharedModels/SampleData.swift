import Foundation

/// Made-up transactions for trying DayLedger before connecting a bank.
///
/// Everything here is marked as sample data (`accountID`, and the statement description every
/// row carries), so it can always be told apart from a real bank's transactions. The same day
/// always produces the same transactions with the same ids, whenever it is asked for.
public enum SampleData {
    /// The only account sample transactions belong to.
    public static let accountID = "sample-current"
    /// Starts every sample transaction's statement description (and so every exported row).
    public static let descriptionPrefix = "SAMPLE DATA "
    /// How far back the sample history goes: long enough for monthly payments to be spotted
    /// and for month-on-month comparisons.
    public static let defaultDays = 120

    public static func isSample(_ transaction: BankTransaction) -> Bool {
        transaction.accountID == accountID
    }

    /// Monthly budgets (minor units) that fit the sample spending, so budgets have something to show.
    public static let budgets: [SpendCategory: Int] = [
        .groceries: 32_000,
        .eatingOut: 18_000,
        .coffee: 4_000,
        .transport: 9_000,
    ]

    /// Starts the id of every sample savings goal.
    public static let goalIDPrefix = "sample-goal-"

    public static func isSample(_ goal: SavingsGoal) -> Bool {
        goal.id.hasPrefix(goalIDPrefix)
    }

    /// Three savings goals, so the goals screens have something to show: one with a target date
    /// (an amount a month), one without (an amount to go) and one already reached. The target
    /// date is counted from `now`, so the monthly amount stays sensible whenever this is asked for.
    public static func goals(asOf now: Date, calendar: Calendar = .current) -> [SavingsGoal] {
        let today = calendar.startOfDay(for: now)
        return [
            SavingsGoal(id: goalIDPrefix + "holiday", name: "Summer holiday", targetMinor: 150_000, savedMinor: 62_000,
                        targetDate: calendar.date(byAdding: .month, value: 7, to: today)),
            SavingsGoal(id: goalIDPrefix + "rainy-day", name: "Rainy day fund", targetMinor: 100_000, savedMinor: 45_000),
            SavingsGoal(id: goalIDPrefix + "concert", name: "Concert tickets", targetMinor: 18_000, savedMinor: 18_000),
        ]
    }

    /// A few months of ordinary spending up to `now`: salary, rent, bills and subscriptions every
    /// month, a weekly shop, commuting, coffee and lunches on weekdays, and a filled-in today.
    /// Nothing is dated after `now`. Newest first.
    public static func transactions(asOf now: Date, days: Int = defaultDays, calendar: Calendar = .current) -> [BankTransaction] {
        let today = calendar.startOfDay(for: now)
        var result: [BankTransaction] = []
        for offset in stride(from: -(max(1, days) - 1), through: 0, by: 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            result += transactions(on: day, isToday: offset == 0, now: now, calendar: calendar)
        }
        return result.sorted { $0.timestamp != $1.timestamp ? $0.timestamp > $1.timestamp : $0.id < $1.id }
    }

    // MARK: One day

    private struct Item {
        var slug: String
        var merchant: String
        var pence: Int
        var category: SpendCategory
        var hour: Int
        var minute: Int
        var direction: TransactionDirection = .debit
        var bankCategory = "PURCHASE"
    }

    private static func transactions(on day: Date, isToday: Bool, now: Date, calendar: Calendar) -> [BankTransaction] {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let year = parts.year, let month = parts.month, let dayOfMonth = parts.day, let weekday = parts.weekday else { return [] }
        // The same for a given date whatever the time zone or `now`.
        let seed = year * 372 + month * 31 + dayOfMonth
        let week = seed / 7
        let isWeekday = (2...6).contains(weekday)

        var items: [Item] = []

        // Every month.
        switch dayOfMonth {
        case 1: items.append(Item(slug: "rent", merchant: "Oakfield Lettings", pence: 95_000, category: .home, hour: 6, minute: 0,
                                  bankCategory: "STANDING_ORDER"))
        case 3: items.append(Item(slug: "netflix", merchant: "Netflix", pence: 1_099, category: .subscriptions, hour: 6, minute: 5,
                                  bankCategory: "DIRECT_DEBIT"))
        case 8: items.append(Item(slug: "spotify", merchant: "Spotify", pence: 1_199, category: .subscriptions, hour: 6, minute: 5,
                                  bankCategory: "DIRECT_DEBIT"))
        case 12: items.append(Item(slug: "gym", merchant: "PureGym", pence: 2_499, category: .health, hour: 7, minute: 0,
                                   bankCategory: "DIRECT_DEBIT"))
        case 15: items.append(Item(slug: "energy", merchant: "Octopus Energy", pence: 8_400 + pick(seed, 1, 600), category: .bills,
                                   hour: 6, minute: 10, bankCategory: "DIRECT_DEBIT"))
        case 18: items.append(Item(slug: "mobile", merchant: "EE Mobile", pence: 2_200, category: .bills, hour: 6, minute: 10,
                                   bankCategory: "DIRECT_DEBIT"))
        case 25: items.append(Item(slug: "salary", merchant: "Northwind Ltd Salary", pence: 265_000, category: .income, hour: 5, minute: 30,
                                   direction: .credit, bankCategory: "CREDIT"))
        default: break
        }

        // Commute, coffee and lunch on working days; today always has them, so Today is filled in.
        if isWeekday || isToday {
            items.append(Item(slug: "travel", merchant: "TfL Travel", pence: [280, 560, 340][pick(seed, 2, 3)], category: .transport,
                              hour: 8, minute: 32))
        }
        if (isWeekday && pick(seed, 3, 5) < 3) || isToday {
            let shop = ["Costa Coffee", "Caffè Nero", "Pret A Manger"][pick(seed, 4, 3)]
            items.append(Item(slug: "coffee", merchant: shop, pence: 295 + 15 * pick(seed, 5, 7), category: .coffee, hour: 9, minute: 14))
        }
        if (isWeekday && pick(seed, 6, 5) < 3) || isToday {
            let shop = ["Pret A Manger", "Greggs", "Itsu", "Leon"][pick(seed, 7, 4)]
            items.append(Item(slug: "lunch", merchant: shop, pence: 450 + 35 * pick(seed, 8, 12), category: .eatingOut, hour: 12, minute: 41))
        }

        // Every week.
        switch weekday {
        case 4: // Wednesday: a top-up shop.
            items.append(Item(slug: "topup", merchant: "Tesco Express", pence: 800 + 55 * pick(seed, 9, 18), category: .groceries,
                              hour: 18, minute: 5))
        case 6: // Friday: dinner out.
            let place = ["Dishoom", "Nando's", "Wagamama", "Franco Manca"][pick(week, 10, 4)]
            items.append(Item(slug: "dinner", merchant: place, pence: 1_800 + 120 * pick(seed, 11, 20), category: .eatingOut,
                              hour: 19, minute: 48))
        case 7: // Saturday: the weekly shop, and the cinema every third week.
            items.append(Item(slug: "shop", merchant: "Sainsbury's", pence: 4_000 + 125 * pick(seed, 12, 20), category: .groceries,
                              hour: 10, minute: 20))
            if week % 3 == 0 {
                items.append(Item(slug: "cinema", merchant: "Odeon", pence: 1_250, category: .entertainment, hour: 20, minute: 15))
            }
        case 1: // Sunday: something online every other week, sometimes sent back.
            if week % 2 == 0 {
                items.append(Item(slug: "online", merchant: "Amazon", pence: 1_200 + 165 * pick(seed, 13, 20), category: .shopping,
                                  hour: 16, minute: 30))
            } else if week % 4 == 1 {
                items.append(Item(slug: "refund", merchant: "Amazon", pence: 1_499, category: .shopping, hour: 11, minute: 0,
                                  direction: .credit))
            }
        default: break
        }
        if isToday, weekday != 4 {
            items.append(Item(slug: "topup", merchant: "Tesco Express", pence: 1_287, category: .groceries, hour: 18, minute: 5))
        }

        let dayKey = String(format: "%04d%02d%02d", year, month, dayOfMonth)
        let latestSpend = items.last { $0.direction == .debit && $0.bankCategory == "PURCHASE" }?.slug
        return items.enumerated().map { index, item in
            var timestamp = calendar.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: day) ?? day
            if timestamp > now {
                // Later today hasn't happened yet: bring it back to just before now.
                timestamp = max(day, now.addingTimeInterval(-Double(items.count - index) * 60))
            }
            return BankTransaction(
                id: "\(accountID):\(dayKey)-\(item.slug)",
                accountID: accountID,
                merchant: item.merchant,
                rawDescription: descriptionPrefix + item.merchant.uppercased(),
                amountMinor: item.pence,
                direction: item.direction,
                bankCategory: item.bankCategory,
                category: item.category,
                timestamp: timestamp,
                hasTime: true,
                // Like a real bank feed, today's latest card payment hasn't settled.
                isPending: isToday && item.slug == latestSpend
            )
        }
    }

    /// A repeatable choice in `0..<count` for a day (`seed`) and a purpose (`salt`).
    static func pick(_ seed: Int, _ salt: Int, _ count: Int) -> Int {
        var value = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(truncatingIfNeeded: salt) &* 0xBF58_476D_1CE4_E5B9
        value ^= value >> 31
        value = value &* 0x94D0_49BB_1331_11EB
        value ^= value >> 29
        return Int(value % UInt64(max(1, count)))
    }
}
