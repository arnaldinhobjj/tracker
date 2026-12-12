import Foundation
import OSLog
import SwiftUI
import TipKit

// Short TipKit tips that point out features people miss. Each one is shown once: it stays until
// it is closed or the feature is used, and is never shown again after that. TipKit also spaces
// new tips out (at most one new tip an hour), so a first launch isn't a row of popovers.

/// Setting up TipKit for the app.
enum FeatureTips {
    /// The launch argument the UI tests start the app with.
    static let uiTestArgument = "-UITestMockData"

    /// Tips are never shown in UI tests: a popover over a button would swallow the test's tap.
    static func isEnabled(arguments: [String]) -> Bool {
        !arguments.contains(uiTestArgument)
    }

    /// The tips, for checks that their ids stay distinct (TipKit keys each tip's state by id).
    static let allIDs: [String] = [
        HistoryFiltersTip().id,
        ReviewQueueTip().id,
        SwipeToReviewTip().id,
        SiriPhraseTip().id,
    ]

    /// Called once at launch, before any view asks for a tip.
    static func configure(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if !isEnabled(arguments: arguments) {
            // Must come before `configure`. Hides every tip for this run.
            Tips.hideAllTipsForTesting()
        }
        do {
            try Tips.configure([
                .displayFrequency(.hourly),
                .datastoreLocation(.applicationDefault),
            ])
        } catch {
            // Already configured (e.g. a second scene). Tips simply keep their current state.
            Logger(subsystem: Log.subsystem, category: "tips").info("TipKit not configured: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// On History's filter chips.
struct HistoryFiltersTip: Tip {
    var id: String { "tip.historyFilters" }
    var title: Text { Text("Narrow down your payments") }
    var message: Text? {
        Text("Use the chips to show one category, an amount range or a period. Tap a chip again to pick your own range.")
    }
    var image: Image? { Image(systemName: "line.3.horizontal.decrease.circle") }
    var options: [any TipOption] { [Tips.MaxDisplayCount(1)] }
}

/// On History's Review button, shown while payments are waiting to be checked.
struct ReviewQueueTip: Tip {
    var id: String { "tip.reviewQueue" }
    var title: Text { Text("Check categories in one go") }
    var message: Text? { Text("Review goes through recent payments one at a time so your budgets stay right.") }
    var image: Image? { Image(systemName: "rectangle.stack") }
    var options: [any TipOption] { [Tips.MaxDisplayCount(1)] }
}

/// Under the review's card stack, the first time the review opens.
struct SwipeToReviewTip: Tip {
    var id: String { "tip.swipeToReview" }
    var title: Text { Text("Swipe a payment") }
    var message: Text? {
        Text("Swipe right if the category looks right, left to skip it, or pick another category below the card.")
    }
    var image: Image? { Image(systemName: "hand.draw") }
    // Shown as soon as the review opens, even if another tip appeared in the last hour: this is
    // the moment it helps.
    var options: [any TipOption] { [Tips.MaxDisplayCount(1), Tips.IgnoresDisplayFrequency(true)] }
}

/// On Today, once it has been opened a few times.
struct SiriPhraseTip: Tip {
    /// Today was opened. The tip waits for a few of these so it isn't part of the first look.
    nonisolated(unsafe) static let todayOpened = Tips.Event(id: "tip.todayOpened")

    var id: String { "tip.siriPhrase" }
    var title: Text { Text("Ask Siri") }
    var message: Text? { Text("Say \u{201C}How much have I spent today in DayLedger\u{201D} to hear today's total without opening the app.") }
    var image: Image? { Image(systemName: "mic") }
    var rules: [Rule] {
        #Rule(Self.todayOpened) { $0.donations.count >= 3 }
    }
    var options: [any TipOption] { [Tips.MaxDisplayCount(1)] }
}
