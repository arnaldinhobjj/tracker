import Foundation
import SharedModels

/// Where the history's recent searches are kept: on this device only, under their own key.
/// They aren't synced or uploaded, and "Delete all my data" removes them with the app's other
/// preferences.
struct RecentSearchStore {
    static let key = "history.recentSearches"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The store for the data on screen: searches made while trying sample data are kept apart
    /// from the user's own, and go when sample data is left.
    @MainActor
    static func current() -> RecentSearchStore {
        guard SampleDataMode.isActive(), let sample = UserDefaults(suiteName: SampleDataMode.settingsSuite) else {
            return RecentSearchStore()
        }
        return RecentSearchStore(defaults: sample)
    }

    func load() -> RecentSearches {
        RecentSearches(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func save(_ searches: RecentSearches) {
        if searches.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(searches.terms, forKey: Self.key)
        }
    }
}
