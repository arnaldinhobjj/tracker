import Foundation

/// An amount range the user typed for the history, in minor units (pence). Both ends are
/// included, so "£10 to £50" shows a £50.00 payment. Either end can be left open.
public struct HistoryCustomAmountRange: Equatable, Hashable, Sendable {
    /// The smallest amount shown. Nil: no lower limit.
    public private(set) var minimumMinor: Int?
    /// The largest amount shown. Nil: no upper limit.
    public private(set) var maximumMinor: Int?

    /// Nil when neither end is given. Ends the wrong way round are swapped.
    public init?(minimumMinor: Int?, maximumMinor: Int?) {
        let lower = minimumMinor.map { max(0, $0) }
        let upper = maximumMinor.map { max(0, $0) }
        guard lower != nil || upper != nil else { return nil }
        if let lower, let upper, lower > upper {
            self.minimumMinor = upper
            self.maximumMinor = lower
        } else {
            self.minimumMinor = lower
            self.maximumMinor = upper
        }
    }

    /// What typing into the two fields gives.
    public enum Input: Equatable, Sendable {
        /// Both fields are blank.
        case empty
        /// A field holds something that isn't an amount.
        case invalid
        case range(HistoryCustomAmountRange)
    }

    /// Reads the "from" and "to" fields. A blank field leaves that end open.
    public static func parse(minimum: String, maximum: String) -> Input {
        func read(_ text: String) -> Int?? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return .some(nil) }
            guard let amount = amountMinor(from: trimmed) else { return nil }
            return .some(amount)
        }
        guard let lower = read(minimum), let upper = read(maximum) else { return .invalid }
        guard let range = HistoryCustomAmountRange(minimumMinor: lower, maximumMinor: upper) else { return .empty }
        return .range(range)
    }

    /// "12", "12.5", "£12.50" or "1,200" as pence. Nil when the text isn't an amount. A comma
    /// before one or two final digits is a decimal comma ("12,50"), as the number pad types it
    /// in regions that use one; any other comma groups thousands.
    public static func amountMinor(from text: String) -> Int? {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if rest.hasPrefix("£") { rest = rest.dropFirst() }
        let isDecimalComma = rest.range(of: #"^\d+,\d{1,2}$"#, options: .regularExpression) != nil
        let number = rest.replacingOccurrences(of: ",", with: isDecimalComma ? "." : "")
        guard number.range(of: #"^\d{1,9}(\.\d{0,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard let pounds = Int(parts[0]) else { return nil }
        let fraction = parts.count > 1 ? String(parts[1]) : ""
        let pence = Int(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        return pounds * 100 + pence
    }

    /// Money in or out: the size of the amount is what counts.
    public func contains(amountMinor: Int) -> Bool {
        if let minimumMinor, amountMinor < minimumMinor { return false }
        if let maximumMinor, amountMinor > maximumMinor { return false }
        return true
    }

    /// "£10 to £50", "£10 or more", "Up to £50" or "Exactly £12.50".
    public var displayName: String {
        switch (minimumMinor, maximumMinor) {
        case let (lower?, upper?) where lower == upper: return String(localized: "Exactly \(Self.short(lower))")
        case let (lower?, upper?): return String(localized: "\(Self.short(lower)) to \(Self.short(upper))")
        case let (lower?, nil): return String(localized: "\(Self.short(lower)) or more")
        case let (nil, upper?): return String(localized: "Up to \(Self.short(upper))")
        case (nil, nil): return String(localized: "Any amount")
        }
    }

    /// The text to put back in a field: "10" or "12.50". Blank for an open end.
    public static func fieldText(_ minor: Int?) -> String {
        guard let minor else { return "" }
        return minor % 100 == 0 ? "\(minor / 100)" : String(format: "%d.%02d", minor / 100, minor % 100)
    }

    /// Whole pounds without pence ("£10"), otherwise with them ("£12.50").
    static func short(_ minor: Int) -> String {
        "£" + fieldText(minor)
    }
}

/// A period the user picked for the history, as whole days: both the first and the last day
/// are included.
public struct HistoryCustomDateRange: Equatable, Hashable, Sendable {
    /// Any moment of the first day.
    public private(set) var start: Date
    /// Any moment of the last day.
    public private(set) var end: Date

    /// Days the wrong way round are swapped.
    public init(from start: Date, to end: Date) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    /// From the start of the first day up to (not including) the start of the day after the last.
    public func interval(calendar: Calendar = .current) -> DateInterval {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        let after = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        return DateInterval(start: first, end: max(first, after))
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let interval = interval(calendar: calendar)
        return date >= interval.start && date < interval.end
    }

    /// "3 Mar 2026", "3 to 9 Mar 2026", "3 Mar to 9 Apr 2026" or "20 Dec 2025 to 4 Jan 2026".
    public func displayName(calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_GB")) -> String {
        func text(_ date: Date, _ template: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let full = "dMMMyyyy"
        if calendar.isDate(start, inSameDayAs: end) { return text(start, full) }
        let first = calendar.dateComponents([.year, .month], from: start)
        let last = calendar.dateComponents([.year, .month], from: end)
        if first.year != last.year { return String(localized: "\(text(start, full)) to \(text(end, full))") }
        if first.month != last.month { return String(localized: "\(text(start, "dMMM")) to \(text(end, full))") }
        return String(localized: "\(text(start, "d")) to \(text(end, full))")
    }
}

/// The custom ranges set in the history. They work alongside the chips' presets
/// (`HistoryFilter`): a transaction is shown when it passes every one that is set.
public struct HistoryCustomFilter: Equatable, Sendable {
    public var amount: HistoryCustomAmountRange?
    public var dates: HistoryCustomDateRange?

    public init(amount: HistoryCustomAmountRange? = nil, dates: HistoryCustomDateRange? = nil) {
        self.amount = amount
        self.dates = dates
    }

    /// At least one custom range is set.
    public var isActive: Bool { activeCount > 0 }

    /// How many custom ranges are set.
    public var activeCount: Int {
        (amount == nil ? 0 : 1) + (dates == nil ? 0 : 1)
    }

    public func matches(_ transaction: BankTransaction, calendar: Calendar = .current) -> Bool {
        if let amount, !amount.contains(amountMinor: transaction.amountMinor) { return false }
        if let dates, !dates.contains(transaction.timestamp, calendar: calendar) { return false }
        return true
    }

    /// The transactions that pass, in the order given.
    public func apply(to transactions: [BankTransaction], calendar: Calendar = .current) -> [BankTransaction] {
        guard isActive else { return transactions }
        return transactions.filter { matches($0, calendar: calendar) }
    }
}
