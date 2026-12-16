import Foundation

/// Spreadsheet-friendly CSV (RFC 4180) of transactions and visits, for the user's own records.
public enum CSVExport {
    public static let transactionHeader = ["Date", "Time", "Merchant", "Statement description", "Amount", "Currency",
                                           "Direction", "Category", "Category chosen by you", "Bank category", "Pending", "Account",
                                           "Counted in spending", "Note", "Your name for the merchant"]
    public static let visitHeader = ["Arrival", "Departure", "Minutes", "Place", "Place type", "Latitude", "Longitude"]

    /// Oldest first. Amounts are signed decimals (money out is negative), in the transaction's
    /// currency; dates are ISO 8601 (`yyyy-MM-dd`) in `timeZone`. The merchant is the bank's; the
    /// name the user gave it (`renames`) is the last column, so importing an export still works.
    public static func transactions(_ transactions: [BankTransaction], timeZone: TimeZone = .current,
                                    renames: MerchantRenames = .current) -> String {
        let rows = transactions.sorted { $0.timestamp < $1.timestamp }.map { transaction in
            [
                day(transaction.timestamp, timeZone),
                transaction.hasTime ? time(transaction.timestamp, timeZone) : "",
                text(transaction.merchant),
                text(transaction.rawDescription),
                decimal(transaction.signedAmountMinor),
                transaction.currency,
                transaction.direction == .debit ? "out" : "in",
                transaction.category.displayName,
                transaction.userCategory == nil ? "no" : "yes",
                text(transaction.bankCategory),
                transaction.isPending ? "yes" : "no",
                text(transaction.accountID),
                transaction.isExcludedFromSpending ? "no" : "yes",
                text(transaction.note ?? ""),
                text(renames.customName(for: transaction.merchant) ?? ""),
            ]
        }
        return document([transactionHeader] + rows)
    }

    /// Oldest first. Visits still in progress have no departure.
    public static func visits(_ visits: [PlaceVisit], timeZone: TimeZone = .current) -> String {
        let rows = visits.sorted { $0.arrival < $1.arrival }.map { visit in
            [
                dateTime(visit.arrival, timeZone),
                visit.departure.map { dateTime($0, timeZone) } ?? "",
                visit.duration.map { String(Int(($0 / 60).rounded())) } ?? "",
                text(visit.placeName ?? ""),
                visit.categoryName ?? "",
                String(format: "%.5f", visit.latitude),
                String(format: "%.5f", visit.longitude),
            ]
        }
        return document([visitHeader] + rows)
    }

    // MARK: Formatting

    static func document(_ rows: [[String]]) -> String {
        rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a field containing a comma, quote or line break, doubling inner quotes.
    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Free text from a bank or a map: a leading =, +, - or @ would make a spreadsheet run it as a
    /// formula ("CSV injection"), so it's prefixed with an apostrophe.
    static func text(_ value: String) -> String {
        guard let first = value.first, "=+-@\t\r".contains(first) else { return value }
        return "'" + value
    }

    /// -340 -> "-3.40".
    static func decimal(_ minor: Int) -> String {
        let sign = minor < 0 ? "-" : ""
        let magnitude = abs(minor)
        return "\(sign)\(magnitude / 100).\(String(format: "%02d", magnitude % 100))"
    }

    private static func formatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    static func day(_ date: Date, _ timeZone: TimeZone) -> String { formatter("yyyy-MM-dd", timeZone).string(from: date) }
    static func time(_ date: Date, _ timeZone: TimeZone) -> String { formatter("HH:mm", timeZone).string(from: date) }
    static func dateTime(_ date: Date, _ timeZone: TimeZone) -> String { formatter("yyyy-MM-dd HH:mm", timeZone).string(from: date) }
}
