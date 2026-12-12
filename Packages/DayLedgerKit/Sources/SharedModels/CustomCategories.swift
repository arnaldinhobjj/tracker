import Foundation

/// A category the user made, with its own name, icon and colour.
public struct CustomCategory: Codable, Hashable, Identifiable, Sendable {
    /// The category's raw value: `custom-` and a random id, so renaming keeps its payments.
    public var id: String
    public var name: String
    /// SF Symbol name, one of `CustomCategories.symbolChoices`.
    public var symbolName: String
    /// 0xRRGGBB, one of `CustomCategories.colorChoices`.
    public var colorHex: UInt32

    public init(id: String = CustomCategories.newID(), name: String, symbolName: String, colorHex: UInt32) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
    }

    /// The category to put payments, budgets and rules in.
    public var category: SpendCategory { SpendCategory(customID: id) }
}

/// The user's own categories: the rules for naming them, and the list the app is using now.
///
/// The list is kept on this iPhone in the app's defaults (`storageKey`) and read once when the app
/// starts (`load(from:)`), before anything reads a stored category, so `SpendCategory(rawValue:)`
/// knows them. Deleting a category takes it off the list, and every payment, budget and rule that
/// used it then reads as Other (see `SpendCategory`).
///
/// The app keeps its defaults in the App Group, so the widget and Siri read the same list
/// (`loadIfNeeded(from:)`). Every change made here is also noted for cloud sync
/// (`CustomCategorySyncState`), which sends it to the user's other devices.
public enum CustomCategories {
    public static let storageKey = "categories.custom"
    /// Posted (on the thread that made the change) whenever the list in use changes.
    public static let didChangeNotification = Notification.Name("CustomCategories.didChange")
    public static let rawValuePrefix = "custom-"
    /// Names longer than this are cut (a chip on the transaction page has room for about this).
    public static let maximumNameLength = 24
    /// Enough for anyone, and keeps the transaction page's grid short.
    public static let maximumCount = 20

    /// Icons offered for a new category.
    public static let symbolChoices: [String] = [
        "tag", "star", "gift", "pawprint", "graduationcap", "book", "gamecontroller", "music.note",
        "tshirt", "scissors", "dumbbell", "figure.walk", "leaf", "drop", "bolt", "wrench.and.screwdriver",
        "hammer", "paintbrush", "camera", "laptopcomputer", "phone", "stroller", "cross.case", "pills",
        "building.columns", "briefcase", "heart.circle", "sparkles", "sun.max", "moon",
    ]

    /// Colours offered for a new category (0xRRGGBB): readable as an icon on light and dark backgrounds.
    public static let colorChoices: [UInt32] = [
        0xE5484D, 0xF76B15, 0xB08800, 0x30A46C, 0x12A594, 0x0090FF, 0x3E63DD, 0x8E4EC6, 0xD6409F, 0x8D8D8D,
    ]

    public static func newID() -> String {
        rawValuePrefix + UUID().uuidString.lowercased()
    }

    public static func isCustomRawValue(_ raw: String) -> Bool {
        raw.hasPrefix(rawValuePrefix)
    }

    // MARK: The list in use

    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var categories: [CustomCategory] = []
        var defaults: UserDefaults?
    }

    private static let store = Store()

    /// The user's categories, in the order they were made.
    public static var all: [CustomCategory] {
        store.lock.withLock { store.categories }
    }

    public static func category(withID id: String) -> CustomCategory? {
        store.lock.withLock { store.categories.first { $0.id == id } }
    }

    /// Reads the user's categories from `defaults`, and keeps changes there from now on.
    public static func load(from defaults: UserDefaults) {
        let categories = decode(defaults.data(forKey: storageKey))
        store.lock.withLock {
            store.categories = categories
            store.defaults = defaults
        }
    }

    /// True once `load(from:)` has run in this process.
    public static var isLoaded: Bool {
        store.lock.withLock { store.defaults != nil }
    }

    /// For the widget and for Siri, which may run before (or without) the app's own start-up, and
    /// in another process than the app's: loads the list from `defaults` the first time, and after
    /// that reads it again from where it was loaded, so the app's latest changes are seen.
    public static func loadIfNeeded(from defaults: UserDefaults?) {
        if isLoaded {
            reloaded()
        } else if let defaults {
            load(from: defaults)
        }
    }

    /// Reads the list again from where `load(from:)` read it (after "Delete all data" emptied
    /// the defaults, say) and returns it.
    @discardableResult
    public static func reloaded() -> [CustomCategory] {
        guard let defaults = store.lock.withLock({ store.defaults }) else { return all }
        let categories = decode(defaults.data(forKey: storageKey))
        store.lock.withLock { store.categories = categories }
        return categories
    }

    /// Uses `categories` from now on, and stores them where `load(from:)` read them. The changes
    /// are noted for cloud sync: added, renamed and recoloured categories are sent to the account,
    /// and deleted ones are deleted there too.
    public static func replace(with categories: [CustomCategory], at date: Date = Date()) {
        store.lock.withLock {
            let old = store.categories
            store.categories = categories
            if let defaults = store.defaults {
                defaults.set(encode(categories), forKey: storageKey)
                CustomCategorySyncState.read(from: defaults).recording(from: old, to: categories, at: date).write(to: defaults)
            }
        }
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// What cloud sync knows about the list on this device (empty before `load(from:)`).
    public static var syncState: CustomCategorySyncState {
        store.lock.withLock { store.defaults.map(CustomCategorySyncState.read(from:)) ?? CustomCategorySyncState() }
    }

    /// Changes only the sync bookkeeping (after an upload, say).
    public static func updateSyncState(_ change: (inout CustomCategorySyncState) -> Void) {
        store.lock.withLock {
            guard let defaults = store.defaults else { return }
            var state = CustomCategorySyncState.read(from: defaults)
            change(&state)
            state.write(to: defaults)
        }
    }

    /// Uses a list that came from the user's account, with its bookkeeping. Unlike `replace(with:)`,
    /// nothing is noted to be sent back.
    public static func applyFromSync(_ categories: [CustomCategory], state: CustomCategorySyncState) {
        store.lock.withLock {
            store.categories = categories
            if let defaults = store.defaults {
                defaults.set(encode(categories), forKey: storageKey)
                state.write(to: defaults)
            }
        }
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }

    /// Stored as JSON. Entries that can't be read are dropped, so one bad entry doesn't lose the rest.
    public static func decode(_ data: Data?) -> [CustomCategory] {
        guard let data, let entries = try? JSONDecoder().decode([Lenient].self, from: data) else { return [] }
        var seen = Set<String>()
        return entries.compactMap(\.category).filter { isCustomRawValue($0.id) && seen.insert($0.id).inserted }
    }

    public static func encode(_ categories: [CustomCategory]) -> Data? {
        try? JSONEncoder().encode(categories)
    }

    private struct Lenient: Decodable {
        let category: CustomCategory?
        init(from decoder: Decoder) throws {
            category = try? CustomCategory(from: decoder)
        }
    }

    // MARK: Editing

    public enum NameProblem: Equatable, Sendable {
        case empty
        /// A built-in category or another of the user's already has this name.
        case taken
    }

    /// The name as it will be kept: spaces trimmed and runs of spaces made one, cut to the maximum.
    public static func cleanName(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.prefix(maximumNameLength)).trimmingCharacters(in: .whitespaces)
    }

    /// Why `name` can't be used for a category (nil when it can). `editing` is the category being
    /// renamed, which may keep its own name.
    public static func problem(with name: String, among categories: [CustomCategory], editing: String? = nil) -> NameProblem? {
        let cleaned = cleanName(name)
        guard !cleaned.isEmpty else { return .empty }
        let key = cleaned.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        func same(_ other: String) -> Bool {
            other.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == key
        }
        if SpendCategory.builtIn.contains(where: { same($0.displayName) }) { return .taken }
        if categories.contains(where: { $0.id != editing && same($0.name) }) { return .taken }
        return nil
    }

    /// Adds a category. Nil when the name can't be used or there are already `maximumCount`.
    public static func adding(name: String, symbolName: String, colorHex: UInt32,
                              to categories: [CustomCategory], id: String = newID()) -> [CustomCategory]? {
        guard categories.count < maximumCount, problem(with: name, among: categories) == nil else { return nil }
        return categories + [CustomCategory(id: id, name: cleanName(name), symbolName: symbolName, colorHex: colorHex)]
    }

    /// Renames a category and changes its icon and colour; its payments stay in it. Nil when the
    /// name can't be used or the category isn't there.
    public static func updating(_ id: String, name: String, symbolName: String, colorHex: UInt32,
                                in categories: [CustomCategory]) -> [CustomCategory]? {
        guard let index = categories.firstIndex(where: { $0.id == id }),
              problem(with: name, among: categories, editing: id) == nil else { return nil }
        var updated = categories
        updated[index].name = cleanName(name)
        updated[index].symbolName = symbolName
        updated[index].colorHex = colorHex
        return updated
    }

    /// Removes a category. Its payments then read as Other.
    public static func deleting(_ id: String, from categories: [CustomCategory]) -> [CustomCategory] {
        categories.filter { $0.id != id }
    }

    /// The colour a new category gets: the first one not used yet (or the least used).
    public static func suggestedColor(among categories: [CustomCategory]) -> UInt32 {
        let used = Dictionary(categories.map { ($0.colorHex, 1) }, uniquingKeysWith: +)
        return colorChoices.min { used[$0, default: 0] < used[$1, default: 0] } ?? colorChoices[0]
    }
}
