import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

// The category widget: each one follows the spending category picked when the widget is edited
// (touch and hold, Edit Widget). A separate kind from the spending widget, so widgets people
// already placed keep working unchanged.

/// The categories the widget can follow: everything that counts as spending.
/// Raw values match `SpendCategory`, so a choice maps straight across.
enum WidgetCategoryOption: String, AppEnum {
    case groceries, eatingOut, coffee, transport, shopping, bills, subscriptions, car, home, entertainment, health, travel, cash, other

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Category" }

    static var caseDisplayRepresentations: [WidgetCategoryOption: DisplayRepresentation] {
        [
            .groceries: DisplayRepresentation(title: "Groceries", image: .init(systemName: "cart")),
            .eatingOut: DisplayRepresentation(title: "Eating out", image: .init(systemName: "fork.knife")),
            .coffee: DisplayRepresentation(title: "Coffee", image: .init(systemName: "cup.and.saucer")),
            .transport: DisplayRepresentation(title: "Transport", image: .init(systemName: "tram")),
            .shopping: DisplayRepresentation(title: "Shopping", image: .init(systemName: "bag")),
            .bills: DisplayRepresentation(title: "Bills", image: .init(systemName: "doc.text")),
            .subscriptions: DisplayRepresentation(title: "Subscriptions", image: .init(systemName: "repeat")),
            .car: DisplayRepresentation(title: "Car", image: .init(systemName: "car")),
            .home: DisplayRepresentation(title: "Home", image: .init(systemName: "house")),
            .entertainment: DisplayRepresentation(title: "Entertainment", image: .init(systemName: "ticket")),
            .health: DisplayRepresentation(title: "Health & fitness", image: .init(systemName: "heart")),
            .travel: DisplayRepresentation(title: "Travel", image: .init(systemName: "airplane")),
            .cash: DisplayRepresentation(title: "Cash", image: .init(systemName: "banknote")),
            .other: DisplayRepresentation(title: "Other", image: .init(systemName: "creditcard")),
        ]
    }

    var spendCategory: SpendCategory { SpendCategory(rawValue: rawValue) ?? .other }
}

/// The widget's one setting: which category it follows.
struct CategoryWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Category spending" }
    static var description: IntentDescription { IntentDescription("Choose the category this widget shows.") }

    @Parameter(title: "Category", default: .groceries)
    var category: WidgetCategoryOption

    init() {}

    init(category: WidgetCategoryOption) {
        self.category = category
    }
}

struct CategoryEntry: TimelineEntry {
    let date: Date
    let state: CategoryWidgetState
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
        let snapshot = context.isPreview ? .largePlaceholder : store?.load()
        return CategoryEntry(date: now, state: CategoryWidgetState(snapshot: snapshot, category: configuration.category.spendCategory, at: now))
    }

    func timeline(for configuration: CategoryWidgetIntent, in context: Context) async -> Timeline<CategoryEntry> {
        let now = Date()
        let calendar = Calendar.current
        let snapshot = store?.load()
        let category = configuration.category.spendCategory
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        // Two entries: now, and midnight, when today's figure (and on the 1st the month's) restarts.
        let entries = [
            CategoryEntry(date: now, state: CategoryWidgetState(snapshot: snapshot, category: category, at: now)),
            CategoryEntry(date: midnight, state: CategoryWidgetState(snapshot: snapshot, category: category, at: midnight)),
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
        .description("One category's spending today and this month, and its budget. Edit the widget to choose the category.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - Wording

/// The widget's words, kept apart from the views so each size says the same thing.
private struct CategoryWording {
    let figures: CategoryFigures
    let currency: String

    private func money(_ minor: Int) -> String {
        MoneyFormatting.string(minorUnits: minor, currencyCode: currency)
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
                let wording = CategoryWording(figures: figures, currency: currency)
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
