import AppIntents
import Foundation
import SharedModels
import WidgetKit

/// The refresh button on the medium widget. The widget does no networking, so this re-reads the
/// snapshot the app last saved to the App Group and redraws: it catches the widget up with the app
/// (and rolls it over to a new day) without opening DayLedger. It can't fetch from the bank.
struct RefreshSpendWidgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Refresh today's spending" }
    static var description: IntentDescription {
        IntentDescription("Redraws the DayLedger widget from the app's latest bank update.")
    }
    /// Only meaningful as the widget's button, so it stays out of Shortcuts and Siri.
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult {
        // WidgetKit reloads the widget after its own button's intent; this also covers other
        // instances of the widget on the Home Screen.
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
        return .result()
    }
}

/// The links the widget opens DayLedger with.
enum WidgetLink {
    /// The whole widget: opens the app on Today.
    static let today = URL(string: "dayledger://today")!

    /// One row of the medium widget: `dayledger://today?transaction=<id>`, so the app can tell
    /// which transaction was tapped.
    static func transaction(id: String) -> URL {
        var components = URLComponents()
        components.scheme = "dayledger"
        components.host = "today"
        components.queryItems = [URLQueryItem(name: "transaction", value: id)]
        return components.url ?? today
    }
}

/// The goal widget's add button: puts the widget's set amount (Edit Widget, £10 by default)
/// aside for its goal. The widget can't reach the app's database, so the tap is noted in the App
/// Group (`GoalWidgetDepositStore`) and shown on the widget straight away; DayLedger adds it to
/// the goal and syncs it the next time it opens.
struct AddMoneyToGoalWidgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Add money to this goal" }
    static var description: IntentDescription {
        IntentDescription("Puts the widget's amount aside for its savings goal.")
    }
    /// Only meaningful as the widget's button, so it stays out of Shortcuts and Siri.
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Goal ID")
    var goalID: String

    @Parameter(title: "Amount in pence")
    var amountMinor: Int

    init() {}

    init(goalID: String, amountMinor: Int) {
        self.goalID = goalID
        self.amountMinor = amountMinor
    }

    func perform() async throws -> some IntentResult {
        guard amountMinor > 0, let goals = GoalWidgetData.store(),
              let goal = goals.load()?.goals.first(where: { $0.id == goalID }), !goal.isDone else { return .result() }
        try GoalWidgetDepositStore(next: goals).append(GoalWidgetDeposit(goalID: goalID, amountMinor: amountMinor, date: Date()))
        // Shown at once: the stored snapshot with the new money on top.
        if let snapshot = goals.load() {
            try? goals.save(snapshot.applying([GoalWidgetDeposit(goalID: goalID, amountMinor: amountMinor, date: Date())]))
        }
        WidgetCenter.shared.reloadTimelines(ofKind: GoalWidgetStore.widgetKind)
        return .result()
    }
}
