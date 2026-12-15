import Foundation

/// A tag written into a payment's note: a word starting with # ("Dinner with Sam #holiday").
/// Tags are case-insensitive, so "#Holiday" and "#holiday" are the same tag. Nothing is stored
/// for them: they are read from the notes whenever they are needed.
public struct TransactionTag: Hashable, Comparable, Sendable {
    /// The tag without its #, in lower case ("holiday").
    public let name: String

    /// Nil when `name` (with or without a leading #) isn't a tag: it must be letters, digits
    /// and dashes, start with a letter or digit, and hold at least one letter.
    public init?(_ name: String) {
        var text = Substring(name.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.first == "#" { text = text.dropFirst() }
        guard let first = text.first, !Self.isDash(first), text.allSatisfy(Self.isTagCharacter),
              text.contains(where: \.isLetter) else { return nil }
        self.name = Self.normalised(text)
    }

    /// The tag as it's shown: "#holiday".
    public var displayName: String { "#" + name }

    public static func < (lhs: TransactionTag, rhs: TransactionTag) -> Bool { lhs.name < rhs.name }

    static func isTagCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || isDash(character)
    }

    static func isDash(_ character: Character) -> Bool { character == "-" }

    /// Lower case in a fixed way, so a tag doesn't change with the phone's language.
    static func normalised(_ text: Substring) -> String {
        text.lowercased(with: Locale(identifier: "en_GB"))
    }
}

/// Reading tags out of notes, and adding up what each tag was spent on.
public enum TransactionTags {
    /// The tags in a note, in the order they first appear, each once.
    ///
    /// A tag is a # followed by letters, digits and dashes. The # must start the note or follow
    /// something that can't be part of a word ("a#b" and "##x" hold no tag). Dashes at the end
    /// are dropped ("#trip-" is "#trip"), and a # followed only by digits ("invoice #123") isn't
    /// a tag.
    public static func tags(in note: String?) -> [TransactionTag] {
        guard let note, note.contains("#") else { return [] }
        var found: [TransactionTag] = []
        var seen = Set<TransactionTag>()
        let characters = Array(note)
        var index = 0
        while index < characters.count {
            defer { index += 1 }
            guard characters[index] == "#" else { continue }
            if index > 0 {
                let before = characters[index - 1]
                if TransactionTag.isTagCharacter(before) || before == "#" { continue }
            }
            var end = index + 1
            while end < characters.count, TransactionTag.isTagCharacter(characters[end]) { end += 1 }
            var word = characters[(index + 1)..<end]
            while let last = word.last, TransactionTag.isDash(last) { word = word.dropLast() }
            if let tag = TransactionTag(String(word)), seen.insert(tag).inserted {
                found.append(tag)
            }
            index = end - 1
        }
        return found
    }

    /// Whether the payment's note holds the tag.
    public static func transaction(_ transaction: BankTransaction, has tag: TransactionTag) -> Bool {
        tags(in: transaction.note).contains(tag)
    }

    /// Every tag used in these payments' notes, A to Z.
    public static func tagsInUse(_ transactions: [BankTransaction]) -> [TransactionTag] {
        Set(transactions.flatMap { tags(in: $0.note) }).sorted()
    }

    /// One tag with what it adds up to over a period.
    public struct Summary: Equatable, Identifiable, Sendable {
        public var tag: TransactionTag
        /// Net spending on the tag's payments (refunds take away; income and transfers don't count).
        public var spentMinor: Int
        /// How many payments carry the tag, whatever their kind.
        public var paymentCount: Int
        public var id: String { tag.name }

        public init(tag: TransactionTag, spentMinor: Int, paymentCount: Int) {
            self.tag = tag
            self.spentMinor = spentMinor
            self.paymentCount = paymentCount
        }
    }

    /// Every tag used in these payments' notes, A to Z, with its spending and payment count in
    /// the calendar year of `now`. A tag only used in earlier years is listed with zeros.
    public static func summaries(of transactions: [BankTransaction], now: Date,
                                 calendar: Calendar = .current) -> [Summary] {
        let year = calendar.dateInterval(of: .year, for: now)
        var byTag: [TransactionTag: [BankTransaction]] = [:]
        for transaction in transactions {
            let isThisYear = year.map { $0.start <= transaction.timestamp && transaction.timestamp < $0.end } ?? false
            for tag in tags(in: transaction.note) {
                byTag[tag, default: []] += isThisYear ? [transaction] : []
            }
        }
        return byTag.map { tag, payments in
            Summary(tag: tag, spentMinor: SpendingCalculator.netSpendMinor(payments), paymentCount: payments.count)
        }
        .sorted { $0.tag < $1.tag }
    }
}
