import SwiftUI

/// Search on the Settings screen: each section's title and the words people might type for it
/// ("Face ID" finds Lock), matched without caring about case or accents.
enum SettingsSearch {
    enum Section: String, CaseIterable, Identifiable, Hashable {
        case account, bank, location, calendar, ai, history, notifications, categories, export, lock,
             appearance, privacy, support, about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .account: String(localized: "Account")
            case .bank: String(localized: "Bank accounts")
            case .location: String(localized: "Location")
            case .calendar: String(localized: "Calendar")
            case .ai: String(localized: "DayLedger AI")
            case .history: String(localized: "History")
            case .notifications: String(localized: "Notifications")
            case .categories: String(localized: "Categories")
            case .export: String(localized: "Export")
            case .lock: String(localized: "Lock")
            case .appearance: String(localized: "Appearance")
            case .privacy: String(localized: "Privacy & your data")
            case .support: String(localized: "Help & feedback")
            case .about: String(localized: "About")
            }
        }

        var symbolName: String {
            switch self {
            case .account: "person.crop.circle"
            case .bank: "building.columns"
            case .location: "location"
            case .calendar: "calendar"
            case .ai: "sparkles"
            case .history: "clock.arrow.circlepath"
            case .notifications: "bell"
            case .categories: "square.grid.2x2"
            case .export: "square.and.arrow.up"
            case .lock: "faceid"
            case .appearance: "paintbrush"
            case .privacy: "hand.raised"
            case .support: "questionmark.circle"
            case .about: "info.circle"
            }
        }

        /// Other words for what's in the section, in the app's language.
        var keywords: [String] {
            switch self {
            case .account: [String(localized: "sign in"), String(localized: "sign out"), String(localized: "log in"),
                            String(localized: "subscription"), "Pro", String(localized: "delete account"), String(localized: "sync")]
            case .bank: ["TrueLayer", String(localized: "connect"), String(localized: "reconnect"), String(localized: "disconnect"),
                         String(localized: "access expires"), String(localized: "open banking")]
            case .location: [String(localized: "places"), String(localized: "visits"), String(localized: "background")]
            case .calendar: ["Google", String(localized: "events"), String(localized: "diary")]
            case .ai: ["Claude", String(localized: "suggest"), String(localized: "assistant")]
            case .history: [String(localized: "keep history"), String(localized: "delete older history"), String(localized: "retention")]
            case .notifications: [String(localized: "alerts"), String(localized: "daily summary"), String(localized: "weekly summary"),
                                  String(localized: "budget alerts"), String(localized: "spending pace"), String(localized: "large payments"),
                                  String(localized: "quiet hours"), String(localized: "reminders"), String(localized: "trial")]
            case .categories: [String(localized: "category rules"), String(localized: "your categories"), String(localized: "custom")]
            case .export: ["CSV", String(localized: "spreadsheet"), String(localized: "download")]
            case .lock: ["Face ID", "Touch ID", String(localized: "passcode"), String(localized: "require after"), String(localized: "privacy")]
            case .appearance: [String(localized: "app icon"), String(localized: "light"), String(localized: "dark"), String(localized: "theme")]
            case .privacy: [String(localized: "delete all my data"), String(localized: "erase")]
            case .support: [String(localized: "email"), String(localized: "support"), String(localized: "rate"), String(localized: "privacy policy")]
            case .about: [String(localized: "version")]
            }
        }
    }

    /// The sections matching `query`: every word of it appears in the title or a keyword. Title
    /// matches come first. Empty for an empty query.
    static func results(for query: String, in sections: [Section] = Section.allCases) -> [Section] {
        let words = normalised(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let matches = sections.filter { section in
            let haystack = normalised(([section.title] + section.keywords).joined(separator: " "))
            return words.allSatisfy { haystack.contains($0) }
        }
        return matches.sorted { lhs, rhs in
            let left = words.allSatisfy { normalised(lhs.title).contains($0) }
            let right = words.allSatisfy { normalised(rhs.title).contains($0) }
            return left && !right
        }
    }

    static func normalised(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The matching sections while searching; tapping one closes the search and scrolls to it.
struct SettingsSearchResults: View {
    let query: String
    let onSelect: (SettingsSearch.Section) -> Void

    @Environment(\.dismissSearch) private var dismissSearch

    var body: some View {
        let results = SettingsSearch.results(for: query)
        List {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(results) { section in
                    Button {
                        dismissSearch()
                        onSelect(section)
                    } label: {
                        Label(section.title, systemImage: section.symbolName)
                    }
                    .accessibilityIdentifier("settingsResult.\(section.rawValue)")
                }
            }
        }
        .accessibilityIdentifier("settingsSearchResults")
    }
}
