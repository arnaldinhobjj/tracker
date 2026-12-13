import Foundation

/// Reads older history from a bank statement saved as CSV: a date, a description and an amount
/// on each row, in whatever columns the bank uses. `suggestedMapping` guesses the columns from
/// the header (DayLedger's own export included); the user can change the guess before importing.
/// Rows that are already in DayLedger are skipped (`ImportPlan`).
public enum CSVImport {
    /// The account every imported transaction belongs to, so imported history is never mixed up
    /// with (or replaced by) a connected bank's own transactions.
    public static let accountID = "imported"
    /// The bank category given to imported rows (they have none of their own).
    public static let bankCategory = "IMPORTED"
    /// A file bigger than this is refused rather than parsed (years of statements are far smaller).
    public static let maximumRows = 50_000

    // MARK: Reading the file

    /// The file's rows as fields. Fields are split on the file's delimiter (comma, semicolon or
    /// tab, whichever the first line uses most), following RFC 4180 quoting. Blank lines are
    /// left out; a byte order mark is ignored.
    public static func rows(in text: String) -> [[String]] {
        var source = Substring(text)
        if source.first == "\u{FEFF}" { source = source.dropFirst() }
        let delimiter = delimiter(for: source)

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var fieldWasQuoted = false
        var iterator = source.makeIterator()
        var pending: Character?

        func endField() {
            row.append(fieldWasQuoted ? field : field.trimmingCharacters(in: .whitespaces))
            field = ""
            fieldWasQuoted = false
        }
        func endRow() {
            endField()
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }

        while let character = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if character == "\"" {
                    let next = iterator.next()
                    if next == "\"" {
                        field.append("\"")
                    } else {
                        inQuotes = false
                        pending = next
                    }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"" where field.trimmingCharacters(in: .whitespaces).isEmpty:
                field = ""
                inQuotes = true
                fieldWasQuoted = true
            case delimiter:
                endField()
            case "\r\n", "\n", "\r":
                endRow()
            default:
                // Text after a closing quote ("abc" x) is kept, as spreadsheets do.
                field.append(character)
            }
        }
        if !field.isEmpty || !row.isEmpty || fieldWasQuoted { endRow() }
        return rows
    }

    static func delimiter(for text: Substring) -> Character {
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let candidates: [Character] = [",", ";", "\t"]
        let counts = candidates.map { candidate in firstLine.filter { $0 == candidate }.count }
        guard let best = counts.max(), best > 0, let index = counts.firstIndex(of: best) else { return "," }
        return candidates[index]
    }

    // MARK: Columns

    /// Which column holds what, and how to read it.
    public struct Mapping: Equatable, Sendable {
        /// Money out and in in one column, or in two.
        public enum Amounts: Equatable, Sendable {
            /// One signed column. `spendingIsPositive`: the file shows money out as a positive
            /// number (some card statements do), so the signs are flipped.
            case signed(column: Int, spendingIsPositive: Bool)
            /// "Money out" and "Money in" columns (either can be missing). Each holds a positive
            /// number; a negative one is taken to mean the other direction.
            case split(out: Int?, in: Int?)
        }

        public var hasHeader: Bool
        public var date: Int
        public var description: Int
        public var amounts: Amounts
        public var dateFormat: DateFormat
        /// A column holding each row's ISO currency code ("GBP", "EUR"), as in DayLedger's own
        /// export. Without one, every row is taken to be in pounds.
        public var currency: Int?

        public init(hasHeader: Bool, date: Int, description: Int, amounts: Amounts, dateFormat: DateFormat,
                    currency: Int? = nil) {
            self.hasHeader = hasHeader
            self.date = date
            self.description = description
            self.amounts = amounts
            self.dateFormat = dateFormat
            self.currency = currency
        }

        /// Every column the mapping reads.
        var columns: [Int] {
            let money: [Int]
            switch amounts {
            case .signed(let column, _): money = [column]
            case .split(let out, let `in`): money = [out, `in`].compactMap { $0 }
            }
            return [date, description] + money + [currency].compactMap { $0 }
        }

        /// True when the columns are inside the file and the amounts come from somewhere.
        public func isValid(columnCount: Int) -> Bool {
            if case .split(nil, nil) = amounts { return false }
            return columns.allSatisfy { $0 >= 0 && $0 < columnCount }
        }
    }

    /// How dates are written in the file.
    public enum DateFormat: String, CaseIterable, Sendable {
        case yearMonthDay = "yyyy-MM-dd"
        case dayMonthYear = "dd/MM/yyyy"
        case monthDayYear = "MM/dd/yyyy"
        case dayMonthNameYear = "d MMM yyyy"

        /// An example for the picker ("31/01/2025").
        public var example: String {
            switch self {
            case .yearMonthDay: "2025-01-31"
            case .dayMonthYear: "31/01/2025"
            case .monthDayYear: "01/31/2025"
            case .dayMonthNameYear: "31 Jan 2025"
            }
        }

        /// The calendar day in `text`, or nil when it isn't one in this format. Any separator
        /// (/ - . or space) is accepted, two-digit years are 20xx, and anything after the date
        /// (a time) is ignored.
        public func day(from text: String) -> DateComponents? {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(whereSeparator: { "/-. T,".contains($0) }).map(String.init)
            guard parts.count >= 3 else { return nil }
            let year: Int?
            let month: Int?
            let day: Int?
            switch self {
            case .yearMonthDay:
                guard parts[0].count == 4 else { return nil }
                (year, month, day) = (Int(parts[0]), Int(parts[1]), Int(parts[2]))
            case .dayMonthYear:
                (day, month, year) = (Int(parts[0]), Int(parts[1]), Self.year(parts[2]))
            case .monthDayYear:
                (month, day, year) = (Int(parts[0]), Int(parts[1]), Self.year(parts[2]))
            case .dayMonthNameYear:
                (day, month, year) = (Int(parts[0]), Self.month(named: parts[1]), Self.year(parts[2]))
            }
            guard let year, let month, let day, (1...12).contains(month), (1...31).contains(day),
                  (1900...2999).contains(year) else { return nil }
            // 31 April and 30 February aren't days.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components),
                  calendar.component(.day, from: date) == day else { return nil }
            return components
        }

        private static func year(_ text: String) -> Int? {
            let digits = text.prefix(while: \.isNumber)
            guard digits.count == text.count || digits.count >= 2, let value = Int(digits) else { return nil }
            switch digits.count {
            case 2: return 2000 + value
            case 4: return value
            default: return nil
            }
        }

        private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

        private static func month(named text: String) -> Int? {
            let prefix = text.lowercased().prefix(3)
            return monthNames.firstIndex(of: String(prefix)).map { $0 + 1 }
        }
    }

    /// A guess at the columns from the file's first rows, or nil when there's no date column or
    /// no amount column to be found. A header row is recognised by its names ("Date",
    /// "Description", "Amount", "Money out", "Paid in"...); without one, the columns are found
    /// by what they hold.
    public static func suggestedMapping(for rows: [[String]]) -> Mapping? {
        guard let first = rows.first else { return nil }
        let names = first.map(normalisedName)
        let headerDate = firstIndex(in: names, matching: dateNames)
        let headerDescription = firstIndex(in: names, matching: descriptionNames)
        let headerAmount = firstIndex(in: names, matching: amountNames)
        let headerOut = firstIndex(in: names, matching: moneyOutNames)
        let headerIn = firstIndex(in: names, matching: moneyInNames)
        let looksLikeHeader = headerDate != nil && (headerAmount != nil || headerOut != nil || headerIn != nil)
        let headerCurrency = looksLikeHeader ? firstIndex(in: names, matching: currencyNames) : nil

        let body = Array(rows.dropFirst(looksLikeHeader ? 1 : 0).prefix(50))
        guard !body.isEmpty else { return nil }
        let width = rows.map(\.count).max() ?? 0

        let date: Int
        let description: Int
        let amounts: Mapping.Amounts
        if looksLikeHeader, let headerDate {
            date = headerDate
            if let headerAmount {
                amounts = .signed(column: headerAmount, spendingIsPositive: false)
            } else {
                amounts = .split(out: headerOut, in: headerIn)
            }
            let used = Set([date, headerAmount, headerOut, headerIn, headerCurrency].compactMap { $0 })
            description = headerDescription.flatMap { used.contains($0) ? nil : $0 }
                ?? textColumn(in: body, width: width, excluding: used) ?? date
        } else {
            // No header: the first column of dates, the last column of amounts, the widest text.
            guard let found = (0..<width).first(where: { column in
                fraction(of: body, column: column) { dateFormat(for: [$0]) != nil } > 0.8
            }) else { return nil }
            date = found
            guard let amount = (0..<width).reversed().first(where: { column in
                column != date && fraction(of: body, column: column) { amountMinor(from: $0) != nil } > 0.8
            }) else { return nil }
            amounts = .signed(column: amount, spendingIsPositive: false)
            description = textColumn(in: body, width: width, excluding: [date, amount]) ?? date
        }
        let dates = body.compactMap { $0.indices.contains(date) ? $0[date] : nil }
        return Mapping(hasHeader: looksLikeHeader, date: date, description: description, amounts: amounts,
                       dateFormat: dateFormat(for: dates) ?? .dayMonthYear, currency: headerCurrency)
    }

    /// The format that reads every date given, preferring day before month (UK statements) when
    /// both would. Nil when none reads them all.
    public static func dateFormat(for values: [String]) -> DateFormat? {
        let values = values.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !values.isEmpty else { return nil }
        let order: [DateFormat] = [.yearMonthDay, .dayMonthYear, .dayMonthNameYear, .monthDayYear]
        return order.first { format in values.allSatisfy { format.day(from: $0) != nil } }
    }

    static let dateNames = ["date", "transaction date", "posted date", "posting date", "booking date", "value date", "completed date", "started date"]
    static let descriptionNames = ["merchant", "description", "transaction description", "details", "payee", "name",
                                   "narrative", "memo", "reference", "counter party", "statement description", "transaction details"]
    static let amountNames = ["amount", "amount gbp", "value", "transaction amount", "amount (gbp)", "billing amount"]
    static let moneyOutNames = ["money out", "paid out", "debit", "debit amount", "withdrawals", "withdrawal", "out", "spent"]
    static let currencyNames = ["currency", "currency code", "ccy"]
    static let moneyInNames = ["money in", "paid in", "credit", "credit amount", "deposits", "deposit", "in", "received"]

    static func normalisedName(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    /// The first column whose name is one of `names`, trying the names in order (so "Merchant"
    /// wins over "Statement description" in DayLedger's own export).
    private static func firstIndex(in header: [String], matching names: [String]) -> Int? {
        for name in names {
            if let index = header.firstIndex(of: name) { return index }
        }
        return nil
    }

    private static func fraction(of rows: [[String]], column: Int, where test: (String) -> Bool) -> Double {
        let values = rows.compactMap { $0.indices.contains(column) ? $0[column] : nil }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !values.isEmpty else { return 0 }
        return Double(values.filter(test).count) / Double(rows.count)
    }

    /// The column with the longest text on average that isn't a number or a date.
    private static func textColumn(in rows: [[String]], width: Int, excluding: Set<Int>) -> Int? {
        let scored = (0..<width).filter { !excluding.contains($0) }.map { column -> (Int, Double) in
            let values = rows.compactMap { $0.indices.contains(column) ? $0[column] : nil }
            let text = values.filter { amountMinor(from: $0) == nil && dateFormat(for: [$0]) == nil && !$0.isEmpty }
            let length = text.map(\.count).reduce(0, +)
            return (column, values.isEmpty ? 0 : Double(length) / Double(values.count))
        }
        return scored.filter { $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }

    // MARK: Amounts

    /// A signed amount in pence: "-12.50", "£1,234.56", "(3.40)", "12,50", "1.234,56", "3.40 DR",
    /// "-£5". Nil for anything else (including blank).
    public static func amountMinor(from text: String) -> Int? {
        var value = text.trimmingCharacters(in: .whitespaces)
        // A leading apostrophe stops spreadsheets reading "-3.40" as a formula (DayLedger's export).
        if value.hasPrefix("'") { value.removeFirst() }
        var negative = false
        if value.hasPrefix("("), value.hasSuffix(")") {
            negative = true
            value = String(value.dropFirst().dropLast())
        }
        let upper = value.uppercased()
        if upper.hasSuffix("DR") {
            negative = true
            value = String(value.dropLast(2))
        } else if upper.hasSuffix("CR") {
            value = String(value.dropLast(2))
        }
        value = value.filter { !" £$€\u{00A0}".contains($0) }
        if value.hasPrefix("GBP") { value = String(value.dropFirst(3)) }
        if value.hasSuffix("GBP") { value = String(value.dropLast(3)) }
        if value.hasPrefix("-") {
            negative.toggle()
            value.removeFirst()
        } else if value.hasPrefix("+") {
            value.removeFirst()
        }
        // Again after the sign: "-£5".
        value = value.filter { !"£$€".contains($0) }
        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }

        // The last separator is the decimal one when two digits or fewer follow it; the other
        // kind is a thousands separator.
        let lastSeparator = value.lastIndex { $0 == "." || $0 == "," }
        var whole = value
        var fraction = ""
        if let lastSeparator {
            let after = value[value.index(after: lastSeparator)...]
            let separator = value[lastSeparator]
            let sameKindBefore = value[..<lastSeparator].contains(separator)
            if after.count <= 2, !after.isEmpty, !sameKindBefore {
                whole = String(value[..<lastSeparator])
                fraction = String(after)
                whole.removeAll { $0 == "." || $0 == "," }
            } else if after.count == 3 {
                whole.removeAll { $0 == "." || $0 == "," }
            } else {
                return nil
            }
        }
        guard !whole.isEmpty || !fraction.isEmpty, whole.count <= 12, let units = Int(whole.isEmpty ? "0" : whole) else { return nil }
        let pence = Int(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        let minor = units * 100 + pence
        return negative ? -minor : minor
    }

    // MARK: Rows

    /// One statement line read with a mapping.
    public struct Row: Equatable, Sendable {
        /// 1-based line number in the file (for "line 12 couldn't be read").
        public var line: Int
        public var day: DateComponents
        public var description: String
        /// Signed, in pence: money out is negative.
        public var amountMinor: Int
        /// ISO 4217 code: the row's Currency column, or "GBP" when the file has none.
        public var currency: String

        public init(line: Int, day: DateComponents, description: String, amountMinor: Int, currency: String = "GBP") {
            self.line = line
            self.day = day
            self.description = description
            self.amountMinor = amountMinor
            self.currency = currency
        }
    }

    /// The rows read with `mapping`, and the line numbers of those that couldn't be (no date, no
    /// amount, an amount of zero, or a currency column that doesn't hold a three-letter code).
    public static func read(_ rows: [[String]], with mapping: Mapping) -> (rows: [Row], unreadable: [Int]) {
        var read: [Row] = []
        var unreadable: [Int] = []
        for (offset, fields) in rows.enumerated() {
            if mapping.hasHeader && offset == 0 { continue }
            let line = offset + 1
            func field(_ index: Int?) -> String {
                guard let index, fields.indices.contains(index) else { return "" }
                return fields[index]
            }
            guard let day = mapping.dateFormat.day(from: field(mapping.date)) else {
                unreadable.append(line)
                continue
            }
            let amount: Int?
            switch mapping.amounts {
            case .signed(let column, let spendingIsPositive):
                amount = amountMinor(from: field(column)).map { spendingIsPositive ? -$0 : $0 }
            case .split(let out, let `in`):
                let spent = amountMinor(from: field(out))
                let received = amountMinor(from: field(`in`))
                switch (spent, received) {
                case (let spent?, let received?) where spent != 0 && received != 0: amount = nil
                case (let spent?, _) where spent != 0: amount = -spent
                case (_, let received?) where received != 0: amount = received
                default: amount = nil
                }
            }
            guard let amount, amount != 0 else {
                unreadable.append(line)
                continue
            }
            var currency = "GBP"
            if mapping.currency != nil {
                let code = field(mapping.currency).trimmingCharacters(in: .whitespaces).uppercased()
                if !code.isEmpty {
                    guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isLetter }) else {
                        unreadable.append(line)
                        continue
                    }
                    currency = code
                }
            }
            var description = CSVExport.unescapedText(field(mapping.description))
            description = description.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            read.append(Row(line: line, day: day, description: description.isEmpty ? "Imported payment" : description,
                            amountMinor: amount, currency: currency))
        }
        return (read, unreadable)
    }

    // MARK: Matching what's already there

    /// What importing would do: the rows to add, and how many are already in DayLedger.
    public struct Plan: Equatable, Sendable {
        public var new: [Row]
        /// Rows matching a transaction already stored (a bank's, or one imported before).
        public var duplicates: Int
        /// Rows dated before the history the user keeps: they'd be deleted again straight away.
        public var tooOld: Int
        /// Rows dated after today.
        public var inFuture: Int
    }

    /// Splits `rows` into new ones and ones already in `existing`. A row matches an existing
    /// transaction with the same signed amount and currency on the same day, or up to two days apart when
    /// the names match too (banks date a card payment by when it was made or when it settled).
    /// Each existing transaction matches at most one row, so two identical coffees on a
    /// statement against one already stored add the second.
    public static func plan(_ rows: [Row], existing: [BankTransaction], keepingSince cutoff: Date?, now: Date,
                            calendar: Calendar = .current) -> Plan {
        let today = calendar.startOfDay(for: now)
        var plan = Plan(new: [], duplicates: 0, tooOld: 0, inFuture: 0)

        struct Candidate {
            let day: Date
            let names: [String]
            var used = false
        }
        struct Money: Hashable {
            let amountMinor: Int
            let currency: String
        }
        var byAmount: [Money: [Candidate]] = [:]
        for transaction in existing {
            byAmount[Money(amountMinor: transaction.signedAmountMinor, currency: transaction.currency.uppercased()), default: []].append(
                Candidate(day: calendar.startOfDay(for: transaction.timestamp), names: [transaction.merchant, transaction.rawDescription])
            )
        }

        for row in rows {
            guard let date = calendar.date(from: row.day) else { continue }
            let day = calendar.startOfDay(for: date)
            if day > today {
                plan.inFuture += 1
                continue
            }
            if let cutoff, day < calendar.startOfDay(for: cutoff) {
                plan.tooOld += 1
                continue
            }
            let money = Money(amountMinor: row.amountMinor, currency: row.currency)
            var candidates = byAmount[money] ?? []
            func daysApart(_ other: Date) -> Int {
                abs(calendar.dateComponents([.day], from: other, to: day).day ?? .max)
            }
            func namesMatch(_ candidate: Candidate) -> Bool {
                candidate.names.contains { name in
                    name.caseInsensitiveCompare(row.description) == .orderedSame
                        || MerchantNameNormaliser.similarity(name, row.description) >= 0.5
                }
            }
            // Best first: same day and same name, then same day, then a close day with the same name.
            // Only candidates that can match are ranked, so a closer unrelated payment can't hide
            // a matching one further away.
            let eligible = candidates.indices.compactMap { index -> (index: Int, score: Int)? in
                guard !candidates[index].used else { return nil }
                let apart = daysApart(candidates[index].day)
                let sameName = namesMatch(candidates[index])
                guard apart == 0 || (apart <= 2 && sameName) else { return nil }
                return (index, score(apart, sameName))
            }
            let match = eligible.min { $0.score < $1.score }?.index
            if let match {
                candidates[match].used = true
                byAmount[money] = candidates
                plan.duplicates += 1
            } else {
                plan.new.append(row)
            }
        }
        return plan
    }

    private static func score(_ daysApart: Int, _ namesMatch: Bool) -> Int {
        daysApart * 2 + (namesMatch ? 0 : 1)
    }

    // MARK: Transactions

    /// The transactions to store for new rows, dated at midday on their day (statements have no
    /// time). IDs come from the row's content, so the same row imported twice has the same ID;
    /// identical rows are numbered, skipping numbers in `existingIDs` (a row identical to one
    /// imported earlier gets the next free number rather than replacing it).
    public static func transactions(for rows: [Row], existingIDs: Set<String> = [], calendar: Calendar = .current,
                                    category: (_ merchant: String, _ direction: TransactionDirection) -> SpendCategory) -> [BankTransaction] {
        var seen: [String: Int] = [:]
        var taken = existingIDs
        return rows.compactMap { row in
            var components = row.day
            components.hour = 12
            guard let timestamp = calendar.date(from: components) else { return nil }
            let direction: TransactionDirection = row.amountMinor < 0 ? .debit : .credit
            let merchant = MerchantNameNormaliser.displayName(from: row.description)
            // Pounds keep the key they had before currencies were read, so re-importing a file
            // still finds the rows imported from it earlier.
            let money = row.currency == "GBP" ? "\(row.amountMinor)" : "\(row.amountMinor) \(row.currency)"
            let key = "\(row.day.year ?? 0)-\(row.day.month ?? 0)-\(row.day.day ?? 0)|\(money)|\(row.description.lowercased())"
            let prefix = "\(accountID):\(fingerprint(key))-"
            var occurrence = seen[key, default: 0]
            while taken.contains(prefix + String(occurrence)) { occurrence += 1 }
            seen[key] = occurrence + 1
            taken.insert(prefix + String(occurrence))
            return BankTransaction(
                id: prefix + String(occurrence),
                accountID: accountID,
                merchant: merchant,
                rawDescription: row.description,
                amountMinor: abs(row.amountMinor),
                currency: row.currency,
                direction: direction,
                bankCategory: bankCategory,
                category: category(merchant, direction),
                timestamp: timestamp,
                hasTime: false,
                isPending: false
            )
        }
    }

    /// FNV-1a, as 16 hex digits: stable across launches (unlike `Hasher`).
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}

extension CSVExport {
    /// Undoes `text(_:)`: the apostrophe put before a leading =, +, - or @.
    static func unescapedText(_ value: String) -> String {
        guard value.hasPrefix("'"), let second = value.dropFirst().first, "=+-@\t\r".contains(second) else { return value }
        return String(value.dropFirst())
    }
}
