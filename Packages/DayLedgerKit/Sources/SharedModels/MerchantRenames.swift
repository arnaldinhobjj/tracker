import Foundation

/// The names the user gave merchants ("AMZN Mktp" shown as "Amazon").
///
/// A rename belongs to the merchant, not to one payment: every payment whose merchant normalises
/// to the same key (`key(for:)`, built with `MerchantNameNormaliser`) shows the new name, including
/// payments that arrive later. The bank's own text is never changed: the transaction keeps its
/// `merchant` and `rawDescription`, so a rename can be taken back at any time.
///
/// Kept on this iPhone in the app's defaults (`storageKey`). The copy in use (`current`) is
/// readable from any thread, so search can match the new names off the main actor.
public struct MerchantRenames: Codable, Equatable, Sendable {
    public static let storageKey = "merchants.renames"
    /// Longer names are cut: a row has room for about this.
    public static let maximumNameLength = 40

    /// Normalised merchant key → the name the user chose.
    public private(set) var names: [String: String]

    public init(names: [String: String] = [:]) {
        self.names = names
    }

    public var isEmpty: Bool { names.isEmpty }

    // MARK: Keys and names

    /// The key a merchant's rename is stored under: its identity words, so "TESCO STORES 1234" and
    /// "Tesco" share one name. A merchant with no identity words falls back to its lower-cased name.
    public static func key(for merchant: String) -> String {
        let tokens = MerchantNameNormaliser.tokens(merchant)
        if !tokens.isEmpty { return tokens.joined(separator: " ") }
        return merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A name as it will be kept: trimmed, inner runs of spaces collapsed, cut to the maximum length.
    public static func cleanName(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(maximumNameLength))
            .trimmingCharacters(in: .whitespaces)
    }

    /// The user's name for this merchant, or nil when it hasn't been renamed.
    public func customName(for merchant: String) -> String? {
        names[Self.key(for: merchant)]
    }

    /// The name to show: the user's, or the merchant as the bank gave it.
    public func displayName(for merchant: String) -> String {
        customName(for: merchant) ?? merchant
    }

    /// Renames the merchant. An empty name, or the merchant's own name, takes the rename away.
    public mutating func rename(_ merchant: String, to name: String?) {
        let key = Self.key(for: merchant)
        let cleaned = Self.cleanName(name ?? "")
        if cleaned.isEmpty || cleaned == merchant {
            names[key] = nil
        } else {
            names[key] = cleaned
        }
    }

    /// Whether `query` is in the merchant's own name or in the name the user gave it,
    /// ignoring case and accents.
    public func merchantMatches(_ merchant: String, query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if merchant.range(of: query, options: options) != nil { return true }
        return customName(for: merchant)?.range(of: query, options: options) != nil
    }

    // MARK: Storage

    public static func read(from defaults: UserDefaults) -> MerchantRenames {
        guard let data = defaults.data(forKey: storageKey),
              let names = try? JSONDecoder().decode([String: String].self, from: data)
        else { return MerchantRenames() }
        return MerchantRenames(names: names)
    }

    public func write(to defaults: UserDefaults) {
        if names.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(names) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: The copy in use

    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var renames = MerchantRenames()
    }

    private static let store = Store()

    /// The renames the app is using now (empty until the app loads them).
    public static var current: MerchantRenames {
        store.lock.withLock { store.renames }
    }

    /// Makes `renames` the copy in use.
    public static func use(_ renames: MerchantRenames) {
        store.lock.withLock { store.renames = renames }
    }
}
