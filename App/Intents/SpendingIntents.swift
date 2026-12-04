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

/// "How much budget have I got left?", for all budgets together or one category. Answered from
/// the snapshot the app keeps in the App Group, like "Spent today".
struct BudgetLeftIntent: AppIntent {
    static var title: LocalizedStringResource { "Budget left" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much is left of this month's budgets in DayLedger, or of one category's budget.")
    }

    @Parameter(title: "Category", description: "Leave empty for all your budgets together.")
    var category: BudgetCategoryOption?

    static var parameterSummary: some ParameterSummary {
        Summary("Budget left for \(\.$category)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = WidgetSnapshotStore(appGroupID: AppConfiguration.fromBundle().appGroupID)?.load()
        let answer = BudgetLeftAnswer(snapshot: snapshot, category: category?.spendCategory, now: Date())
        return .result(value: Double(answer.remainingMinor) / 100, dialog: "\(answer.text)")
    }
}

/// The categories a budget can be set for, for Siri and Shortcuts.
enum BudgetCategoryOption: String, AppEnum {
    case groceries, eatingOut, coffee, transport, shopping, bills, subscriptions, car, home, entertainment, health, travel, cash, other

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Budget category" }

    static var caseDisplayRepresentations: [BudgetCategoryOption: DisplayRepresentation] {
        [
            .groceries: "Groceries",
            .eatingOut: "Eating out",
            .coffee: "Coffee",
            .transport: "Transport",
            .shopping: "Shopping",
            .bills: "Bills",
            .subscriptions: "Subscriptions",
            .car: "Car",
            .home: "Home",
            .entertainment: "Entertainment",
            .health: "Health & fitness",
            .travel: "Travel",
            .cash: "Cash",
            .other: "Other",
        ]
    }

    var spendCategory: SpendCategory { SpendCategory(rawValue: rawValue) ?? .other }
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
            intent: BudgetLeftIntent(),
            phrases: [
                "How much budget have I got left in \(.applicationName)",
                "What's left of my budget in \(.applicationName)",
                "How much is left of my \(\.$category) budget in \(.applicationName)",
                "\(.applicationName) \(\.$category) budget left",
            ],
            shortTitle: "Budget left",
            systemImageName: "chart.pie"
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

/// The sentence Siri says about this month's budgets.
struct BudgetLeftAnswer: Equatable {
    /// What's left (negative when over); zero when there's nothing to answer from.
    let remainingMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, category: SpendCategory?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            remainingMinor = 0
            text = String(localized: "Connect a bank in DayLedger to keep track of your budgets.")
            return
        }
        guard let budgets = snapshot.budgets, !budgets.statuses.isEmpty else {
            remainingMinor = 0
            text = String(localized: "You haven't set any budgets yet. Add them in DayLedger, under Insights.")
            return
        }
        guard calendar.isDate(budgets.month, equalTo: now, toGranularity: .month) else {
            remainingMinor = 0
            text = String(localized: "Open DayLedger to bring this month's budgets up to date.")
            return
        }
        let money = { (minor: Int) in MoneyFormatting.string(minorUnits: minor, currencyCode: snapshot.currency) }
        if let category {
            guard let status = budgets.statuses.first(where: { $0.category == category }) else {
                remainingMinor = 0
                text = String(localized: "You haven't set a budget for \(category.displayName).")
                return
            }
            let left = status.limitMinor - max(0, status.spentMinor)
            remainingMinor = left
            if left >= 0 {
                text = String(localized: "You have \(money(left)) left of your \(money(status.limitMinor)) \(category.displayName) budget this month.")
            } else {
                text = String(localized: "You're \(money(-left)) over your \(money(status.limitMinor)) \(category.displayName) budget this month.")
            }
            return
        }
        guard let summary = BudgetSummary(budgets.statuses) else {
            remainingMinor = 0
            text = String(localized: "You haven't set any budgets yet. Add them in DayLedger, under Insights.")
            return
        }
        remainingMinor = summary.remainingMinor
        var sentence: String
        if summary.remainingMinor >= 0 {
            sentence = String(localized: "You have \(money(summary.remainingMinor)) left of your \(money(summary.limitMinor)) budgets this month.")
        } else {
            sentence = String(localized: "You're \(money(-summary.remainingMinor)) over your \(money(summary.limitMinor)) budgets this month.")
        }
        if summary.overCount > 0 && summary.remainingMinor >= 0 {
            sentence += " " + (summary.overCount == 1
                ? String(localized: "One category is over its budget.")
                : String(localized: "\(summary.overCount) categories are over their budgets."))
        }
        text = sentence
    }
}
