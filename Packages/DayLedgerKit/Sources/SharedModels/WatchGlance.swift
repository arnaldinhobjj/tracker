import Foundation

/// What the Apple Watch app and its complications show: today's total, what's left to spend
/// today (or how much over it is) and the under-budget streak; on the app's second page, up to
/// four budgets and the last five payments.
///
/// The iPhone works it out from the widget snapshot (`WatchGlance(snapshot:)`) and sends it over
/// WatchConnectivity. The watch keeps the last one it received and never reaches a bank, the
/// network or an account.
///
/// This file uses Foundation only, because the watch targets compile it directly instead of
/// linking SharedModels (see project.yml). Keep it that way.
public struct WatchGlance: Codable, Equatable, Sendable {
    /// Start of the day the figures are for.
    public var day: Date
    /// When the iPhone worked them out.
    public var generatedAt: Date
    public var currency: String
    /// Spent today (refunds netted).
    public var spentTodayMinor: Int
    public var transactionCount: Int
    /// What can still be spent today within the budgets; 0 once today is over. Nil without
    /// budgets, or on a new day the iPhone hasn't worked out yet.
    public var leftTodayMinor: Int?
    /// The under-budget streak. Nil without budgets.
    public var streak: Streak?
    /// False until a bank is connected on the iPhone.
    public var hasBankConnection: Bool
    /// How much today has gone over its allowance. Nil while it hasn't, when it isn't known, or
    /// from an iPhone that didn't send it.
    public var overTodayMinor: Int?
    /// This month's budgets that most need a look (most used first), at most `maxBudgets`. Nil
    /// without budgets, or from an iPhone that didn't send them.
    public var budgets: [Budget]?
    /// The month `budgets` are for (its first moment).
    public var budgetsMonth: Date?
    /// The latest payments, newest first, at most `maxPayments`. Nil from an iPhone that didn't
    /// send them.
    public var recent: [Payment]?
    /// What the watch's Add payment screen offers: recent merchants and the categories. Nil from
    /// an iPhone that didn't send them (or without a bank, when payments can't be added).
    public var addChoices: AddChoices?

    /// Budgets on the second page.
    public static let maxBudgets = 4
    /// Payments on the second page.
    public static let maxPayments = 5

    /// One budget on the second page, named on the iPhone (the watch doesn't know categories).
    public struct Budget: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        /// "Groceries".
        public var name: String
        /// An SF Symbol.
        public var symbolName: String
        public var spentMinor: Int
        public var limitMinor: Int

        public init(id: String, name: String, symbolName: String, spentMinor: Int, limitMinor: Int) {
            self.id = id
            self.name = name
            self.symbolName = symbolName
            self.spentMinor = spentMinor
            self.limitMinor = limitMinor
        }

        /// 0 and up; over 1 when over the limit.
        public var fraction: Double { limitMinor > 0 ? Double(max(0, spentMinor)) / Double(limitMinor) : 0 }
        public var isOver: Bool { spentMinor > limitMinor }
    }

    /// One recent payment on the second page.
    public struct Payment: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        /// As renamed on the iPhone. Nil while Require Face ID is on there: the watch shows no
        /// merchants then.
        public var merchant: String?
        public var amountMinor: Int
        public var isCredit: Bool
        public var date: Date

        public init(id: String, merchant: String?, amountMinor: Int, isCredit: Bool, date: Date) {
            self.id = id
            self.merchant = merchant
            self.amountMinor = amountMinor
            self.isCredit = isCredit
            self.date = date
        }
    }

    /// The Add payment screen's choices, worked out on the iPhone.
    public struct AddChoices: Codable, Equatable, Sendable {
        /// Recent merchants, newest first, as renamed on the iPhone. Empty while Require Face ID
        /// is on there.
        public var merchants: [String]
        /// Cash first, then the categories used most lately, then Other.
        public var categories: [Category]

        public init(merchants: [String], categories: [Category]) {
            self.merchants = merchants
            self.categories = categories
        }

        /// The merchants offered.
        public static let maxMerchants = 6
        /// The categories offered.
        public static let maxCategories = 8
    }

    /// A category, named on the iPhone (the watch doesn't know categories).
    public struct Category: Codable, Equatable, Sendable, Identifiable, Hashable {
        /// The category's raw value, sent back with the payment.
        public var id: String
        public var name: String
        /// An SF Symbol.
        public var symbolName: String

        public init(id: String, name: String, symbolName: String) {
            self.id = id
            self.name = name
            self.symbolName = symbolName
        }
    }

    public struct Streak: Codable, Equatable, Sendable {
        /// Finished days in a row within the allowance, ending yesterday.
        public var currentDays: Int
        /// Today hasn't gone over its allowance yet.
        public var isTodaySafe: Bool

        public init(currentDays: Int, isTodaySafe: Bool) {
            self.currentDays = max(0, currentDays)
            self.isTodaySafe = isTodaySafe
        }
    }

    public init(day: Date, generatedAt: Date, currency: String = "GBP", spentTodayMinor: Int, transactionCount: Int,
                leftTodayMinor: Int?, streak: Streak?, hasBankConnection: Bool, overTodayMinor: Int? = nil,
                budgets: [Budget]? = nil, budgetsMonth: Date? = nil, recent: [Payment]? = nil,
                addChoices: AddChoices? = nil) {
        self.overTodayMinor = overTodayMinor
        self.addChoices = addChoices
        self.budgets = budgets
        self.budgetsMonth = budgetsMonth
        self.recent = recent
        self.day = day
        self.generatedAt = generatedAt
        self.currency = currency
        self.spentTodayMinor = spentTodayMinor
        self.transactionCount = transactionCount
        self.leftTodayMinor = leftTodayMinor
        self.streak = streak
        self.hasBankConnection = hasBankConnection
    }

    /// Whether today is over its allowance.
    public var isOverToday: Bool {
        if let streak { return !streak.isTodaySafe }
        return (leftTodayMinor ?? 1) < 0
    }

    /// What to show at `date`. On a later day than the one the iPhone sent, today starts empty
    /// (nothing spent, allowance not known yet) and the streak moves on as the streak widget's
    /// does: the sent day joins the run if it stayed safe, and every quiet day after it counts.
    public func displayed(at date: Date, calendar: Calendar = .current) -> WatchGlance {
        let today = calendar.startOfDay(for: date)
        let elapsed = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        guard elapsed > 0 else { return self }
        var next = self
        next.day = today
        next.spentTodayMinor = 0
        next.transactionCount = 0
        next.leftTodayMinor = nil
        next.overTodayMinor = nil
        // A new month: last month's budgets would mislead.
        if let month = budgetsMonth, !calendar.isDate(month, equalTo: today, toGranularity: .month) {
            next.budgets = nil
            next.budgetsMonth = nil
        }
        if let streak {
            let held = streak.isTodaySafe ? streak.currentDays + 1 : 0
            next.streak = Streak(currentDays: held + elapsed - 1, isTodaySafe: true)
        }
        return next
    }

    /// Ignores `generatedAt`, so sending identical figures again can be skipped.
    public func hasSameContent(as other: WatchGlance) -> Bool {
        var a = self, b = other
        a.generatedAt = .distantPast
        b.generatedAt = .distantPast
        return a == b
    }

    // MARK: - Wording

    /// Formats minor units as money, e.g. 340 -> "£3.40". Same output as `MoneyFormatting`.
    public static func money(_ minorUnits: Int, currency: String = "GBP", locale: Locale = Locale(identifier: "en_GB")) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = locale
        let value = Decimal(minorUnits) / 100
        return formatter.string(from: value as NSDecimalNumber) ?? "\(currency) \(value)"
    }

    public var spentText: String { Self.money(spentTodayMinor, currency: currency) }

    /// "£18.40 left today", "£4.20 over today", "Over today's allowance", or nil when the
    /// allowance isn't known.
    public var leftText: String? {
        if isOverToday {
            if let over = overTodayMinor, over > 0 {
                return String(localized: "\(Self.money(over, currency: currency)) over today")
            }
            return String(localized: "Over today's allowance")
        }
        guard let leftTodayMinor else { return nil }
        return String(localized: "\(Self.money(leftTodayMinor, currency: currency)) left today")
    }

    /// Just the amount left, for small complications ("£18.40", "£0.00" once over).
    public var leftShortText: String? {
        if isOverToday { return Self.money(0, currency: currency) }
        guard let leftTodayMinor else { return nil }
        return Self.money(max(0, leftTodayMinor), currency: currency)
    }

    /// "£120.00 of £300.00".
    public func budgetText(_ budget: Budget) -> String {
        String(localized: "\(Self.money(budget.spentMinor, currency: currency)) of \(Self.money(budget.limitMinor, currency: currency))")
    }

    /// "£4.50", or "+£20.00" for money in.
    public func paymentAmountText(_ payment: Payment) -> String {
        let amount = Self.money(payment.amountMinor, currency: currency)
        return payment.isCredit ? "+" + amount : amount
    }

    /// Whether the second page has anything to show.
    public var hasDetails: Bool { !(budgets ?? []).isEmpty || !(recent ?? []).isEmpty }

    /// "5-day streak", "Streak ended today", or nil without budgets.
    public var streakText: String? {
        guard let streak else { return nil }
        guard streak.isTodaySafe else { return String(localized: "Streak ended today") }
        return streak.currentDays == 1 ? String(localized: "1-day streak") : String(localized: "\(streak.currentDays)-day streak")
    }

    // MARK: - WatchConnectivity

    /// The application-context key the glance travels under. A context without it means the
    /// iPhone has nothing to show (its data was erased), so the watch clears what it kept.
    public static let contextKey = "glance"
    /// Bumped if the format ever changes in a way an older watch app can't read.
    public static let versionKey = "glanceVersion"
    public static let version = 1

    /// The WatchConnectivity application context for `glance` (nil: clear the watch).
    public static func applicationContext(for glance: WatchGlance?) -> [String: Any] {
        var context: [String: Any] = [versionKey: version]
        if let glance, let data = try? JSONEncoder().encode(glance) {
            context[contextKey] = data
        }
        return context
    }

    /// Reads an application context. `.some(nil)` means "cleared"; nil means the context isn't
    /// one this version understands (empty, or from a newer format), so keep what's shown.
    public static func fromApplicationContext(_ context: [String: Any]) -> WatchGlance?? {
        guard let version = context[versionKey] as? Int, version == Self.version else { return nil }
        guard let data = context[contextKey] as? Data else { return .some(nil) }
        guard let glance = try? JSONDecoder().decode(WatchGlance.self, from: data) else { return nil }
        return .some(glance)
    }

    /// Shown in the complication gallery and previews.
    public static var placeholder: WatchGlance {
        WatchGlance(day: Calendar.current.startOfDay(for: Date()), generatedAt: Date(), spentTodayMinor: 2_552,
                    transactionCount: 4, leftTodayMinor: 1_840, streak: Streak(currentDays: 5, isTodaySafe: true),
                    hasBankConnection: true)
    }
}
