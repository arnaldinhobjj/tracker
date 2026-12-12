import Foundation

/// Finding a category by what someone typed or said ("pets", "eating"), for the Shortcuts and
/// widget category pickers.
public enum CategoryOptions {
    /// The options whose name contains `text` (ignoring case and accents), names that start with it
    /// first. Empty text matches everything.
    public static func matching<Option>(_ text: String, in options: [Option], name: (Option) -> String) -> [Option] {
        let key = fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return options }
        let found = options.filter { fold(name($0)).contains(key) }
        return found.filter { fold(name($0)).hasPrefix(key) } + found.filter { !fold(name($0)).hasPrefix(key) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
