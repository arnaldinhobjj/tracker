import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

// The category widget: each one follows the spending category picked when the widget is edited
// (touch and hold, Edit Widget). A separate kind from the spending widget, so widgets people
// already placed keep working unchanged.

/// The categories the widget can follow: everything that counts as spending, the user's own
/// categories included (`BudgetCalculator.budgetableCategories`). Ids are `SpendCategory` raw
/// values, so a choice maps straight across; the built-in ones keep the ids they had as a fixed list.
struct WidgetCategoryOption: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Category" }
    static let defaultQuery = WidgetCategoryQuery()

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

    /// A category deleted since the widget was set up reads as Other, like its payments.
    var spendCategory: SpendCategory { SpendCategory(rawValue: id) ?? .other }

    static var all: [WidgetCategoryOption] {
        WidgetCategories.load()
        return BudgetCalculator.budgetableCategories.map(WidgetCategoryOption.init)
    }
}

struct WidgetCategoryQuery: EntityStringQuery {
    func entities(for identifiers: [WidgetCategoryOption.ID]) async throws -> [WidgetCategoryOption] {
        let all = WidgetCategoryOption.all
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [WidgetCategoryOption] {
        CategoryOptions.matching(string, in: WidgetCategoryOption.all, name: \.name)
    }

    func suggestedEntities() async throws -> [WidgetCategoryOption] {
        WidgetCategoryOption.all
    }

    /// A new widget follows Groceries until it is edited.
    func defaultResult() async -> WidgetCategoryOption? {
        WidgetCategoryOption(.groceries)
    }
}

/// The user's categories, read from the App Group where the app keeps them, so a widget that
/// follows one of them (or a budget in one) shows its name rather than Other.
enum WidgetCategories {
    static func load() {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        CustomCategories.loadIfNeeded(from: groupID.isEmpty ? nil : UserDefaults(suiteName: groupID))
    }
}

/// The widget's one setting: which category it follows.
struct CategoryWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Category spending" }
    static var description: IntentDescription { IntentDescription("Choose the category this widget shows.") }

    @Parameter(title: "Category")
    var category: WidgetCategoryOption?

    /// Amounts show as "••••" (percentages and names still show).
    @Parameter(title: "Hide amounts", default: false)
    var hidesAmounts: Bool

    init() {}

    init(category: WidgetCategoryOption) {
        self.category = category
    }

    /// The category to show: Groceries until one is chosen.
    var spendCategory: SpendCategory { category?.spendCategory ?? .groceries }
}

struct CategoryEntry: TimelineEntry {
    let date: Date
    let state: CategoryWidgetState
    /// The widget's Hide amounts option.
    var hidesAmounts = false
}

/// What the category widget has to show.
enum CategoryWidgetState: Equatable {
    /// No snapshot yet, or no bank connected.
    case notConnected
    case figures(CategoryFigures, currency: String)

    init(snapshot: WidgetSnapshot?, category: SpendCategory, at date: Date) {
        guard let snapshot, snapshot.hasBankConnection else {
            self = .notConnected
            return
        }
        self = .figures(snapshot.categoryFigures(for: category, at: date), currency: snapshot.currency)
    }
}

/// Reads the snapshot the app wrote to the App Group, like `SpendProvider`. No networking.
struct CategoryProvider: AppIntentTimelineProvider {
    private var store: WidgetSnapshotStore? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return WidgetSnapshotStore(appGroupID: groupID)
    }

    func placeholder(in context: Context) -> CategoryEntry {
        CategoryEntry(date: Date(), state: CategoryWidgetState(snapshot: .largePlaceholder, category: .groceries, at: Date()))
    }

    func snapshot(for configuration: CategoryWidgetIntent, in context: Context) async -> CategoryEntry {
        let now = Date()
        WidgetCategories.load()
        let snapshot = context.isPreview ? .largePlaceholder : store?.load()
        return CategoryEntry(date: now, state: CategoryWidgetState(snapshot: snapshot, category: configuration.spendCategory, at: now),
                             hidesAmounts: configuration.hidesAmounts)
    }

    func timeline(for configuration: CategoryWidgetIntent, in context: Context) async -> Timeline<CategoryEntry> {
        let now = Date()
        let calendar = Calendar.current
        WidgetCategories.load()
        let snapshot = store?.load()
        let category = configuration.spendCategory
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        // Two entries: now, and midnight, when today's figure (and on the 1st the month's) restarts.
        let entries = [
            CategoryEntry(date: now, state: CategoryWidgetState(snapshot: snapshot, category: category, at: now),
                          hidesAmounts: configuration.hidesAmounts),
            CategoryEntry(date: midnight, state: CategoryWidgetState(snapshot: snapshot, category: category, at: midnight),
                          hidesAmounts: configuration.hidesAmounts),
        ]
        return Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60)))
    }
}

struct CategorySpendWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshotStore.categoryWidgetKind, intent: CategoryWidgetIntent.self,
                               provider: CategoryProvider()) { entry in
            CategoryWidgetView(entry: entry)
        }
        .configurationDisplayName("Category spending")
        .description("One category's spending today and this month, and its budget. Edit the widget to choose the category or hide amounts.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - Wording

/// The widget's words, kept apart from the views so each size says the same thing.
private struct CategoryWording {
    let figures: CategoryFigures
    let currency: String
    var hidesAmounts = false

    private func money(_ minor: Int) -> String {
        WidgetAmounts.money(minorUnits: minor, currencyCode: currency, hidden: hidesAmounts)
    }

    var name: String { figures.category.displayName }
    var symbol: String { figures.category.symbolName }
    var today: String { money(figures.todayMinor) }
    var month: String { money(figures.monthMinor) }

    /// "£12.40 left", "£3.10 over" or "No budget set".
    var budgetLine: String {
        guard let budget = figures.budget else { return String(localized: "No budget set") }
        if budget.remainingMinor < 0 { return String(localized: "\(money(-budget.remainingMinor)) over") }
        return String(localized: "\(money(budget.remainingMinor)) left")
    }

    /// "£82 of £100", read by VoiceOver for the ring.
    var budgetValue: String? {
        figures.budget.map { String(localized: "\(money($0.spentMinor)) of \(money($0.limitMinor))") }
    }

    var progress: Double { figures.budget?.fraction ?? 0 }

    var tone: Design.Tone {
        switch figures.budget?.level {
        case .over: .negative
        case .nearLimit: .warning
        case .onTrack: .positive
        case nil: .neutral
        }
    }
}

// MARK: - Views

struct CategoryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CategoryEntry

    var body: some View {
        Group {
            switch entry.state {
            case .figures(let figures, let currency):
                let wording = CategoryWording(figures: figures, currency: currency, hidesAmounts: entry.hidesAmounts)
                switch family {
                case .systemMedium: CategoryMediumView(wording: wording)
                case .accessoryRectangular: CategoryRectangularView(wording: wording)
                default: CategorySmallView(wording: wording)
                }
            case .notConnected:
                if family == .accessoryRectangular {
                    Text("DayLedger: open to connect")
                } else {
                    VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                        Image(systemName: "building.columns")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text("Open DayLedger to connect your bank")
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .widgetURL(WidgetLink.today)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

private struct CategoryHeader: View {
    let wording: CategoryWording

    var body: some View {
        Label(wording.name, systemImage: wording.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private struct CategorySmallView: View {
    let wording: CategoryWording

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            CategoryHeader(wording: wording)
            Text(wording.month)
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .privacySensitive()
            Text("this month")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("\(wording.today) today")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .privacySensitive()
            Text(wording.budgetLine)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(wording.tone.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CategoryMediumView: View {
    let wording: CategoryWording

    var body: some View {
        HStack(spacing: Design.Spacing.lg) {
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                CategoryHeader(wording: wording)
                Text(wording.month)
                    .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .privacySensitive()
                Text("this month")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(wording.today) today")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: Design.Spacing.sm) {
                if let value = wording.budgetValue {
                    ProgressRing(verbatim: wording.name, progress: wording.progress, tone: wording.tone,
                                 diameter: 72, lineWidth: 9, valueDescription: Text(value)) {
                        Image(systemName: wording.symbol)
                            .font(.title3)
                            .foregroundStyle(wording.tone.color)
                    }
                } else {
                    Image(systemName: wording.symbol)
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
                Text(wording.budgetLine)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(wording.tone.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct CategoryRectangularView: View {
    let wording: CategoryWording

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(wording.name, systemImage: wording.symbol)
                .font(.caption2)
                .widgetAccentable()
            Text("\(wording.month) this month")
                .font(.headline.monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .privacySensitive()
            Text(wording.budgetLine)
                .font(.caption2)
                .lineLimit(1)
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .systemSmall) {
    CategorySpendWidget()
} timeline: {
    CategoryEntry(date: .now, state: CategoryWidgetState(snapshot: .largePlaceholder, category: .eatingOut, at: .now))
}

#Preview(as: .systemMedium) {
    CategorySpendWidget()
} timeline: {
    CategoryEntry(date: .now, state: CategoryWidgetState(snapshot: .largePlaceholder, category: .groceries, at: .now))
}

// MARK: - Hide amounts

/// The one setting of the spending, payday and next bill widgets (the category widget has it beside
/// its category): amounts show as "••••".
struct HideAmountsWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Widget options" }
    static var description: IntentDescription { IntentDescription("Choose whether the widget shows amounts.") }

    @Parameter(title: "Hide amounts", default: false)
    var hidesAmounts: Bool

    init() {}
}

private struct WidgetHidesAmountsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The widget's Hide amounts option, for its views.
    var widgetHidesAmounts: Bool {
        get { self[WidgetHidesAmountsKey.self] }
        set { self[WidgetHidesAmountsKey.self] = newValue }
    }
}

/// An entry of a widget that had no settings, with its Hide amounts option.
struct HidingAmountsEntry<Base: TimelineEntry>: TimelineEntry {
    let base: Base
    let hidesAmounts: Bool
    var date: Date { base.date }
    var relevance: TimelineEntryRelevance? { base.relevance }
}

/// Carries a base provider's entry or timeline out of its completion handler. The base providers'
/// entries are plain value snapshots, handed over once and never shared, so this is safe even where
/// the generic entry type isn't marked Sendable.
private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

/// Gives a widget that had no settings the Hide amounts option: its own provider still reads the
/// App Group as before, and each entry carries the option. The widget's kind stays the same, so
/// widgets people already placed keep working.
struct HidingAmountsProvider<Base: TimelineProvider>: AppIntentTimelineProvider {
    let base: Base

    func placeholder(in context: Context) -> HidingAmountsEntry<Base.Entry> {
        HidingAmountsEntry(base: base.placeholder(in: context), hidesAmounts: false)
    }

    func snapshot(for configuration: HideAmountsWidgetIntent, in context: Context) async -> HidingAmountsEntry<Base.Entry> {
        let entry = await withCheckedContinuation { (continuation: CheckedContinuation<UncheckedSendableBox<Base.Entry>, Never>) in
            base.getSnapshot(in: context) { continuation.resume(returning: UncheckedSendableBox(value: $0)) }
        }.value
        return HidingAmountsEntry(base: entry, hidesAmounts: configuration.hidesAmounts)
    }

    func timeline(for configuration: HideAmountsWidgetIntent, in context: Context) async -> Timeline<HidingAmountsEntry<Base.Entry>> {
        let timeline = await withCheckedContinuation { (continuation: CheckedContinuation<UncheckedSendableBox<Timeline<Base.Entry>>, Never>) in
            base.getTimeline(in: context) { continuation.resume(returning: UncheckedSendableBox(value: $0)) }
        }.value
        let hides = configuration.hidesAmounts
        return Timeline(entries: timeline.entries.map { HidingAmountsEntry(base: $0, hidesAmounts: hides) }, policy: timeline.policy)
    }
}
