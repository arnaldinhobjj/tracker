import AppIntents
import Foundation
import Observation
import SharedModels

/// "How much have I spent today?" Answered from the snapshot the app keeps for its widgets (in
/// the App Group), so it works without opening the app and never touches the network.
struct SpentTodayIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent today" }
    static var description: IntentDescription { IntentDescription("Tells you how much you've spent today, from DayLedger's latest bank update.") }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = WidgetSnapshotStore(appGroupID: AppConfiguration.fromBundle().appGroupID)?.load()
        let answer = SpendingAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// Opens DayLedger on the Insights tab.
struct OpenInsightsIntent: AppIntent {
    static var title: LocalizedStringResource { "Show spending insights" }
    static var description: IntentDescription { IntentDescription("Opens DayLedger's Insights: this month's spending, budgets and regular payments.") }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppNavigation.shared.requestedTab = .insights
        return .result()
    }
}

struct DayLedgerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SpentTodayIntent(),
            phrases: [
                "How much have I spent today in \(.applicationName)",
                "What have I spent today in \(.applicationName)",
                "\(.applicationName) spent today",
            ],
            shortTitle: "Spent today",
            systemImageName: "sterlingsign.circle"
        )
        AppShortcut(
            intent: OpenInsightsIntent(),
            phrases: [
                "Show my spending in \(.applicationName)",
                "Open \(.applicationName) insights",
            ],
            shortTitle: "Spending insights",
            systemImageName: "chart.bar.xaxis"
        )
    }
}

/// Tab requests from outside the views (App Intents, notifications).
@MainActor
@Observable
final class AppNavigation {
    static let shared = AppNavigation()
    var requestedTab: RootView.Tab?
}

/// The sentence Siri says (and the daily summary shows) about today's spending.
struct SpendingAnswer: Equatable {
    let totalMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        let today = snapshot.displayed(at: now, calendar: calendar)
        totalMinor = today.totalSpentMinor
        var text: String
        if today.transactionCount == 0 {
            text = String(localized: "You haven't spent anything today.")
        } else {
            let amount = MoneyFormatting.string(minorUnits: today.totalSpentMinor, currencyCode: today.currency)
            text = String(localized: "You've spent \(amount) today, across \(today.transactionCount) transactions.")
        }
        if snapshot.needsReconnect {
            text += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        self.text = text
    }
}
