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

    /// The store for the data on screen. It uses the same preferences as the running
    /// `AppEnvironment` (the rule in `AppEnvironment.makeDefault`), so the searches are removed
    /// by "Delete all my data" and when a different account signs in, and the ones made while
    /// trying sample data are kept apart from the user's own and go when sample data is left.
    @MainActor
    static func current(processInfo: ProcessInfo = .processInfo) -> RecentSearchStore {
        RecentSearchStore(defaults: currentDefaults(processInfo: processInfo))
    }

    @MainActor
    private static func currentDefaults(processInfo: ProcessInfo) -> UserDefaults {
        if processInfo.arguments.contains("-UITestMockData") {
            // Nothing is carried from one UI test to the next.
            return UserDefaults(suiteName: "uitests.history.\(UUID().uuidString)") ?? .standard
        }
        if SampleDataMode.isActive() {
            return UserDefaults(suiteName: SampleDataMode.settingsSuite) ?? .standard
        }
        #if DEBUG
        if DeveloperLogin.isSignedIn() {
            return UserDefaults(suiteName: "app.dayledger.developer") ?? .standard
        }
        #endif
        let appGroupID = AppConfiguration.fromBundle().appGroupID
        return UserDefaults(suiteName: appGroupID.isEmpty ? nil : appGroupID) ?? .standard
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
