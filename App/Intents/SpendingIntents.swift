import AppIntents
import Foundation
import Observation
import SharedModels
import WidgetKit

/// "How much have I spent today?" Answered from the snapshot the app keeps for its widgets (in
/// the App Group), so it works without opening the app and never touches the network.
struct SpentTodayIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent today" }
    static var description: IntentDescription { IntentDescription("Tells you how much you've spent today, from DayLedger's latest bank update.") }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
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
        let snapshot = IntentSnapshot.load()
        let answer = BudgetLeftAnswer(snapshot: snapshot, category: category?.spendCategory, now: Date())
        return .result(value: Double(answer.remainingMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "What's coming up?": regular payments expected in the next seven days, from the snapshot.
struct UpcomingPaymentsIntent: AppIntent {
    static var title: LocalizedStringResource { "Payments coming up" }
    static var description: IntentDescription {
        IntentDescription("Tells you which regular payments DayLedger expects in the next 7 days.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = UpcomingPaymentsAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "How much have I spent this month?", from the snapshot.
struct SpentThisMonthIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent this month" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much you've spent so far this month, from DayLedger's latest bank update.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = MonthSpendingAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "What was my biggest purchase this month?", from the snapshot.
struct BiggestPurchaseIntent: AppIntent {
    static var title: LocalizedStringResource { "Biggest purchase this month" }
    static var description: IntentDescription {
        IntentDescription("Tells you this month's largest single purchase, from DayLedger's latest bank update.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = BiggestPurchaseAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.amountMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "How much have I spent this week?", from the snapshot.
struct SpentThisWeekIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent this week" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much you've spent so far this week, from DayLedger's latest bank update.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = WeekSpendingAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "What do my regular payments cost?", from the snapshot.
struct RegularPaymentsCostIntent: AppIntent {
    static var title: LocalizedStringResource { "Regular payments cost" }
    static var description: IntentDescription {
        IntentDescription("Tells you about what your subscriptions and other regular payments cost a month, from DayLedger's latest bank update.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = RegularPaymentsAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.monthlyMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "How much did I spend yesterday?", from the snapshot.
struct SpentYesterdayIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent yesterday" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much you spent yesterday, from DayLedger's latest bank update.")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = YesterdaySpendingAnswer(snapshot: snapshot, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// "How much have I spent on groceries this month?", from the snapshot.
struct SpentOnCategoryIntent: AppIntent {
    static var title: LocalizedStringResource { "Spent on a category this month" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much you've spent on one category so far this month, from DayLedger's latest bank update.")
    }

    @Parameter(title: "Category")
    var category: BudgetCategoryOption

    static var parameterSummary: some ParameterSummary {
        Summary("Spent on \(\.$category) this month")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let snapshot = IntentSnapshot.load()
        let answer = CategoryMonthAnswer(snapshot: snapshot, category: category.spendCategory, now: Date())
        return .result(value: Double(answer.totalMinor) / 100, dialog: "\(answer.text)")
    }
}

/// The categories a budget can be set for, for Siri and Shortcuts: the built-in spending
/// categories and the user's own (`BudgetCalculator.budgetableCategories`). An entity rather than
/// a fixed list, so categories the user makes, renames or deletes show up here too.
struct BudgetCategoryOption: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Budget category" }
    static let defaultQuery = BudgetCategoryQuery()

    /// The category's raw value (as before, when this was a fixed list).
    let id: String
    let name: String
    let symbolName: String

    init(_ category: SpendCategory) {
        id = category.rawValue
        name = category.displayName
        symbolName = category.symbolName
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbolName))
    }

    var spendCategory: SpendCategory { SpendCategory(rawValue: id) ?? .other }

    /// Every category that can be chosen now.
    static var all: [BudgetCategoryOption] {
        IntentSnapshot.loadCategories()
        return BudgetCalculator.budgetableCategories.map(BudgetCategoryOption.init)
    }
}

struct BudgetCategoryQuery: EntityStringQuery {
    func entities(for identifiers: [BudgetCategoryOption.ID]) async throws -> [BudgetCategoryOption] {
        let all = BudgetCategoryOption.all
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [BudgetCategoryOption] {
        CategoryOptions.matching(string, in: BudgetCategoryOption.all, name: \.name)
    }

    func suggestedEntities() async throws -> [BudgetCategoryOption] {
        BudgetCategoryOption.all
    }
}

/// What the intents read: the user's categories first (so a budget or total in one of them isn't
/// read as Other), then the snapshot the app keeps for its widgets.
enum IntentSnapshot {
    static func loadCategories() {
        let groupID = AppConfiguration.fromBundle().appGroupID
        CustomCategories.loadIfNeeded(from: groupID.isEmpty ? nil : UserDefaults(suiteName: groupID))
    }

    static func load() -> WidgetSnapshot? {
        loadCategories()
        return WidgetSnapshotStore(appGroupID: AppConfiguration.fromBundle().appGroupID)?.load()
    }
}

/// Keeps Siri, Shortcuts and the category widget in step with the user's categories: when the
/// list changes (here or from another device), Siri learns the new names and widgets redraw.
@MainActor
enum CategoryListChanges {
    private static var observer: NSObjectProtocol?

    static func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: CustomCategories.didChangeNotification, object: nil,
                                                          queue: .main) { _ in
            MainActor.assumeIsolated {
                DayLedgerShortcuts.updateAppShortcutParameters()
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.categoryWidgetKind)
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
            }
        }
        // Names may have changed since the phrases were last indexed.
        DayLedgerShortcuts.updateAppShortcutParameters()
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

/// An app can have at most 10 App Shortcuts (the build fails with more). "Biggest purchase this
/// month" gave its place to "Add a payment"; its intent is still offered as a Shortcuts action.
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
            intent: UpcomingPaymentsIntent(),
            phrases: [
                "What payments are coming up in \(.applicationName)",
                "What's coming up in \(.applicationName)",
                "\(.applicationName) payments this week",
            ],
            shortTitle: "Coming up",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: SpentOnCategoryIntent(),
            phrases: [
                "How much have I spent on \(\.$category) this month in \(.applicationName)",
                "\(.applicationName) \(\.$category) this month",
            ],
            shortTitle: "Spent on a category",
            systemImageName: "square.grid.2x2"
        )
        AppShortcut(
            intent: SpentYesterdayIntent(),
            phrases: [
                "How much did I spend yesterday in \(.applicationName)",
                "\(.applicationName) spent yesterday",
            ],
            shortTitle: "Spent yesterday",
            systemImageName: "clock.arrow.circlepath"
        )
        AppShortcut(
            intent: RegularPaymentsCostIntent(),
            phrases: [
                "What do my regular payments cost in \(.applicationName)",
                "\(.applicationName) subscriptions cost",
            ],
            shortTitle: "Regular payments",
            systemImageName: "repeat"
        )
        AppShortcut(
            intent: SpentThisWeekIntent(),
            phrases: [
                "How much have I spent this week in \(.applicationName)",
                "\(.applicationName) spent this week",
            ],
            shortTitle: "Spent this week",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: SpentThisMonthIntent(),
            phrases: [
                "How much have I spent this month in \(.applicationName)",
                "\(.applicationName) spent this month",
            ],
            shortTitle: "Spent this month",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: AddPaymentIntent(),
            phrases: [
                "Add a cash payment in \(.applicationName)",
                "Add a payment in \(.applicationName)",
                "Add a \(\.$category) payment in \(.applicationName)",
                "\(.applicationName) add payment",
            ],
            shortTitle: "Add a payment",
            systemImageName: "plus.circle"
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

/// The sentence Siri says about regular payments coming up.
struct UpcomingPaymentsAnswer: Equatable {
    /// What they add up to (zero with none, or nothing to answer from).
    let totalMinor: Int
    let text: String

    static let days = 7

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see the regular payments coming up.")
            return
        }
        guard let upcoming = snapshot.upcoming else {
            totalMinor = 0
            text = String(localized: "Open DayLedger to bring your regular payments up to date.")
            return
        }
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: Self.days + 1, to: today) ?? today
        // The snapshot can be a few days old: leave out what's already gone by.
        let due = upcoming.filter { $0.date >= today && $0.date < end }.sorted { $0.date < $1.date }
        totalMinor = due.reduce(0) { $0 + $1.amountMinor }
        let currency = snapshot.currency
        let items = due.map { payment in
            let amount = MoneyFormatting.string(minorUnits: payment.amountMinor, currencyCode: currency)
            return String(localized: "\(MerchantRenames.shown(payment.merchant)) (\(amount)) \(Self.dayText(payment.date, now: now, calendar: calendar))")
        }
        switch items.count {
        case 0:
            text = String(localized: "No regular payments are expected in the next 7 days.")
        case 1:
            text = String(localized: "One regular payment is expected in the next 7 days: \(items[0]).")
        default:
            let total = MoneyFormatting.string(minorUnits: totalMinor, currencyCode: currency)
            text = String(localized: "\(items.count) regular payments are expected in the next 7 days, about \(total) in total: \(items.formatted(.list(type: .and))).")
        }
    }

    /// "today", "tomorrow" or "on Friday".
    static func dayText(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "tomorrow")
        }
        var style = Date.FormatStyle.dateTime.weekday(.wide)
        style.timeZone = calendar.timeZone
        return String(localized: "on \(date.formatted(style))")
    }
}

/// The sentence Siri says about this month's spending.
struct MonthSpendingAnswer: Equatable {
    let totalMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        guard let month = snapshot.monthTotal, calendar.isDate(month.month, equalTo: now, toGranularity: .month) else {
            totalMinor = 0
            text = String(localized: "Open DayLedger to bring this month's spending up to date.")
            return
        }
        totalMinor = month.spentMinor
        let amount = MoneyFormatting.string(minorUnits: max(0, month.spentMinor), currencyCode: snapshot.currency)
        var style = Date.FormatStyle.dateTime.month(.wide)
        style.timeZone = calendar.timeZone
        let name = month.month.formatted(style)
        var sentence = month.spentMinor > 0
            ? String(localized: "You've spent \(amount) so far in \(name).")
            : String(localized: "You haven't spent anything yet in \(name).")
        if month.spentMinor > 0, let raw = month.topCategory, let category = SpendCategory(rawValue: raw),
           let topMinor = month.topCategoryMinor, topMinor > 0 {
            let topAmount = MoneyFormatting.string(minorUnits: topMinor, currencyCode: snapshot.currency)
            sentence += " " + String(localized: "Most on \(category.displayName) (\(topAmount)).")
        }
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}

/// The sentence Siri says about yesterday's spending.
struct YesterdaySpendingAnswer: Equatable {
    let totalMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now) else {
            totalMinor = 0
            text = String(localized: "Open DayLedger to bring yesterday's spending up to date.")
            return
        }
        guard let yesterday = days.yesterdayMinor else {
            totalMinor = 0
            text = String(localized: "DayLedger doesn't have yesterday's transactions.")
            return
        }
        totalMinor = max(0, yesterday)
        var sentence = yesterday > 0
            ? String(localized: "You spent \(MoneyFormatting.string(minorUnits: yesterday, currencyCode: snapshot.currency)) yesterday.")
            : String(localized: "You didn't spend anything yesterday.")
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}

/// The sentence Siri says about one category this month.
struct CategoryMonthAnswer: Equatable {
    let totalMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, category: SpendCategory, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        guard let month = snapshot.monthTotal, calendar.isDate(month.month, equalTo: now, toGranularity: .month),
              let byCategory = month.byCategory else {
            totalMinor = 0
            text = String(localized: "Open DayLedger to bring this month's spending up to date.")
            return
        }
        let spent = max(0, byCategory[category.rawValue] ?? 0)
        totalMinor = spent
        var sentence = spent > 0
            ? String(localized: "You've spent \(MoneyFormatting.string(minorUnits: spent, currencyCode: snapshot.currency)) on \(category.displayName) so far this month.")
            : String(localized: "You haven't spent anything on \(category.displayName) this month.")
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}

/// The sentence Siri says about this month's largest single purchase.
struct BiggestPurchaseAnswer: Equatable {
    let amountMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            amountMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        guard let month = snapshot.monthTotal, calendar.isDate(month.month, equalTo: now, toGranularity: .month),
              month.biggestPurchaseMinor != nil || month.spentMinor <= 0 else {
            // A snapshot from an earlier version has the total but not the biggest purchase.
            amountMinor = 0
            text = String(localized: "Open DayLedger to bring this month's spending up to date.")
            return
        }
        var style = Date.FormatStyle.dateTime.month(.wide)
        style.timeZone = calendar.timeZone
        let name = month.month.formatted(style)
        var sentence: String
        if let biggest = month.biggestPurchase, biggest.amountMinor > 0 {
            amountMinor = biggest.amountMinor
            let amount = MoneyFormatting.string(minorUnits: biggest.amountMinor, currencyCode: snapshot.currency)
            if let date = biggest.date {
                var dayStyle = Date.FormatStyle.dateTime.day().month(.wide)
                dayStyle.timeZone = calendar.timeZone
                sentence = String(localized: "Your biggest purchase in \(name) was \(amount) at \(MerchantRenames.shown(biggest.merchant)), on \(date.formatted(dayStyle)).")
            } else {
                sentence = String(localized: "Your biggest purchase in \(name) was \(amount) at \(MerchantRenames.shown(biggest.merchant)).")
            }
        } else {
            amountMinor = 0
            sentence = String(localized: "You haven't spent anything yet in \(name).")
        }
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}

/// The sentence Siri says about this week's spending so far.
struct WeekSpendingAnswer: Equatable {
    let totalMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            totalMinor = 0
            text = String(localized: "Connect a bank in DayLedger to see what you've spent.")
            return
        }
        // Worked out today, by a version that includes the week.
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now), let week = days.thisWeekMinor else {
            totalMinor = 0
            text = String(localized: "Open DayLedger to bring this week's spending up to date.")
            return
        }
        totalMinor = max(0, week)
        var sentence = week > 0
            ? String(localized: "You've spent \(MoneyFormatting.string(minorUnits: week, currencyCode: snapshot.currency)) so far this week.")
            : String(localized: "You haven't spent anything yet this week.")
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}

/// The sentence Siri says about what the regular payments cost.
struct RegularPaymentsAnswer: Equatable {
    let monthlyMinor: Int
    let text: String

    init(snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) {
        guard let snapshot, snapshot.hasBankConnection else {
            monthlyMinor = 0
            text = String(localized: "Connect a bank in DayLedger to find your regular payments.")
            return
        }
        guard let month = snapshot.monthTotal, calendar.isDate(month.month, equalTo: now, toGranularity: .month),
              let regular = month.regularPayments else {
            monthlyMinor = 0
            text = String(localized: "Open DayLedger to bring your regular payments up to date.")
            return
        }
        guard regular.count > 0 else {
            monthlyMinor = 0
            text = String(localized: "DayLedger hasn't found any regular payments yet.")
            return
        }
        monthlyMinor = regular.monthlyMinor
        let amount = MoneyFormatting.string(minorUnits: regular.monthlyMinor, currencyCode: snapshot.currency)
        var sentence = regular.count == 1
            ? String(localized: "Your one regular payment costs about \(amount) a month.")
            : String(localized: "Your \(regular.count) regular payments cost about \(amount) a month.")
        if snapshot.needsReconnect {
            sentence += " " + String(localized: "Your bank connection needs renewing in DayLedger.")
        }
        text = sentence
    }
}
