import Foundation

/// The lines of a receipt read on the iPhone (Live Text), turned into items with prices, so the
/// user can tick what was theirs and split the payment: their share counts in spending, the rest
/// stays in history without counting (`TransactionSplit.Part.excludedFromSpending`).
public enum ReceiptItems {
    public struct Item: Hashable, Identifiable, Sendable {
        /// Its line number on the receipt (items can share a name).
        public var id: Int
        public var name: String
        public var amountMinor: Int

        public init(id: Int, name: String, amountMinor: Int) {
            self.id = id
            self.name = name
            self.amountMinor = amountMinor
        }
    }

    /// Words on lines that aren't items: totals, tax, payment and change.
    static let summaryWords = ["total", "subtotal", "sub-total", "sub total", "vat", "tax", "change", "cash", "card", "visa",
                               "mastercard", "amex", "contactless", "balance", "due", "tendered", "paid", "payment",
                               "service charge", "tip", "gratuity", "discount", "savings", "you saved", "amount"]

    /// Items from the receipt's lines: a line with a name and a price at its end ("Flat white
    /// 3.20", "2 x Bread £2.40"). Totals, tax, payment and change lines, prices on their own and
    /// zero or negative amounts are left out.
    public static func parse(lines: [String]) -> [Item] {
        lines.enumerated().compactMap { index, line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard let match = text.range(of: #"(-?)£?\s?(\d{1,4}(?:,\d{3})*)[.,](\d{2})\s*[A-Z]?$"#, options: .regularExpression)
            else { return nil }
            let priceText = String(text[match])
            guard !priceText.hasPrefix("-") else { return nil }
            let name = text[..<match.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " .:£*-\t"))
            guard name.contains(where: \.isLetter) else { return nil }
            let lowered = name.lowercased()
            guard !summaryWords.contains(where: { lowered.contains($0) }) else { return nil }
            guard let amount = minorUnits(priceText), amount > 0 else { return nil }
            return Item(id: index, name: name, amountMinor: amount)
        }
    }

    /// "£2.40", "3,20", "1,250.00 A" → pence.
    static func minorUnits(_ text: String) -> Int? {
        let digits = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard digits.count >= 4 else { return nil }
        let pounds = digits.dropLast(3).filter(\.isNumber)
        let pence = digits.suffix(2)
        guard let whole = Int(pounds.isEmpty ? "0" : String(pounds)), let fraction = Int(pence) else { return nil }
        return whole * 100 + fraction
    }

    /// The user's share of a payment: the ticked items, never more than the payment.
    public static func share(of items: [Item], ticked: Set<Int>, paymentMinor: Int) -> Int {
        min(items.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.amountMinor }, paymentMinor)
    }

    /// The payment split in two: the user's share in `category`, counted, and everyone else's,
    /// kept in history but not counted. Nil when there's nothing to split (no share, or all of it).
    public static func split(paymentMinor: Int, shareMinor: Int, category: SpendCategory) -> TransactionSplit? {
        guard shareMinor > 0, shareMinor < paymentMinor else { return nil }
        return TransactionSplit(parts: [
            .init(amountMinor: shareMinor, category: category),
            .init(amountMinor: paymentMinor - shareMinor, category: category, excludedFromSpending: true),
        ])
    }
}

/// Asking the others for their share: a message with the amount and, if the user has set one, a
/// PayPal.me or Monzo.me link with the amount filled in.
public enum PaymentRequest {
    /// The user's PayPal.me or Monzo.me link (the app's defaults), typed once.
    public static let linkKey = "receiptSplit.paymentLink"

    /// The link as typed, made a web address: "paypal.me/sam" → "https://paypal.me/sam". Nil when
    /// it isn't a PayPal.me or Monzo.me link.
    public static func link(from typed: String) -> URL? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host?.lowercased(),
              ["paypal.me", "www.paypal.me", "monzo.me", "www.monzo.me"].contains(host),
              url.path.split(separator: "/").count == 1 else { return nil }
        return url
    }

    /// The link with the amount on the end, as both services read it: ".../sam/12.50".
    public static func link(_ base: URL, amountMinor: Int) -> URL {
        base.appendingPathComponent(String(format: "%d.%02d", amountMinor / 100, amountMinor % 100))
    }

    /// Each person's share of `othersMinor` split between `people`, rounded up to the penny so the
    /// payer is never short.
    public static func perPerson(othersMinor: Int, people: Int) -> Int {
        let people = max(people, 1)
        return (othersMinor + people - 1) / people
    }

    /// "Your share of Pizza Express comes to £18.50." plus the link when there is one.
    public static func message(merchant: String, shareMinor: Int, link: URL?) -> String {
        let amount = MoneyFormatting.string(minorUnits: shareMinor)
        var text = String(localized: "Your share of \(merchant) comes to \(amount).")
        if let link {
            text += " " + String(localized: "You can pay me here: \(self.link(link, amountMinor: shareMinor).absoluteString)")
        }
        return text
    }
}
