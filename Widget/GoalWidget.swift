import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

// The savings goal widget: one goal, picked when the widget is edited (touch and hold, Edit Widget),
// with its ring, what's saved of the target and what's left. Small on the Home Screen, circular and
// rectangular on the Lock Screen. A tap opens the goal's page. It reads the goals the app writes to the App Group
// (`GoalWidgetStore`); sample data never gets there.

/// A goal Edit Widget can offer. Done goals aren't offered.
struct WidgetGoalOption: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Savings goal" }
    static let defaultQuery = WidgetGoalQuery()

    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ goal: GoalWidgetSnapshot.Goal) {
        self.init(id: goal.id, name: goal.name)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "target"))
    }
}

struct WidgetGoalQuery: EntityStringQuery {
    /// Any stored goal, done ones included: a widget already showing a goal that has since been
    /// marked done keeps its choice.
    func entities(for identifiers: [WidgetGoalOption.ID]) async throws -> [WidgetGoalOption] {
        let goals = GoalWidgetData.load()?.goals ?? []
        return identifiers.compactMap { id in goals.first { $0.id == id }.map(WidgetGoalOption.init) }
    }

    func entities(matching string: String) async throws -> [WidgetGoalOption] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await suggestedEntities()
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.localizedStandardContains(query) }
    }

    /// The goals being saved for, in the app's order.
    func suggestedEntities() async throws -> [WidgetGoalOption] {
        (GoalWidgetData.load()?.choosable ?? []).map(WidgetGoalOption.init)
    }

    /// A new widget shows the first goal being saved for until it is edited.
    func defaultResult() async -> WidgetGoalOption? {
        GoalWidgetData.load()?.goal(for: nil).map(WidgetGoalOption.init)
    }
}

enum GoalWidgetData {
    static func store() -> GoalWidgetStore? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return GoalWidgetStore(appGroupID: groupID)
    }

    static func load() -> GoalWidgetSnapshot? {
        store()?.load()
    }
}

/// The widget's settings: which goal it shows, and how much its add button puts aside.
struct GoalWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Savings goal" }
    static var description: IntentDescription { IntentDescription("Choose the goal this widget shows.") }

    @Parameter(title: "Goal")
    var goal: WidgetGoalOption?

    @Parameter(title: "Amount to add (£)", default: 10, inclusiveRange: (1, 1_000))
    var addAmount: Int

    init() {}

    init(goal: WidgetGoalOption) {
        self.goal = goal
    }
}

struct GoalEntry: TimelineEntry {
    let date: Date
    let state: GoalWidgetState
    /// What the add button puts aside, in pence.
    var addAmountMinor: Int = GoalWidgetAddAmount.minorUnits(pounds: GoalWidgetAddAmount.defaultPounds)
}

/// What the goal widget has to show.
enum GoalWidgetState: Equatable {
    /// No goals yet (or the app hasn't written any).
    case noGoals
    /// The chosen goal was deleted.
    case missing
    case goal(GoalWidgetSnapshot.Goal)

    init(snapshot: GoalWidgetSnapshot?, chosenID: String?) {
        guard let snapshot, !snapshot.goals.isEmpty else {
            self = .noGoals
            return
        }
        if let goal = snapshot.goal(for: chosenID) {
            self = .goal(goal)
        } else {
            self = chosenID == nil ? .noGoals : .missing
        }
    }
}

/// Reads the goals the app wrote to the App Group. No networking. Goals only change in the app,
/// which reloads the widget, so there is a single entry.
struct GoalProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GoalEntry {
        GoalEntry(date: Date(), state: .goal(GoalWidgetSnapshot.placeholder.goals[0]))
    }

    func snapshot(for configuration: GoalWidgetIntent, in context: Context) async -> GoalEntry {
        let stored = GoalWidgetData.load()
        // The widget gallery shows a sample goal until there is a real one.
        let snapshot = context.isPreview && (stored?.choosable.isEmpty ?? true) ? .placeholder : stored
        return GoalEntry(date: Date(), state: GoalWidgetState(snapshot: snapshot, chosenID: configuration.goal?.id),
                         addAmountMinor: GoalWidgetAddAmount.minorUnits(pounds: configuration.addAmount))
    }

    func timeline(for configuration: GoalWidgetIntent, in context: Context) async -> Timeline<GoalEntry> {
        let entry = GoalEntry(date: Date(),
                              state: GoalWidgetState(snapshot: GoalWidgetData.load(), chosenID: configuration.goal?.id),
                              addAmountMinor: GoalWidgetAddAmount.minorUnits(pounds: configuration.addAmount))
        return Timeline(entries: [entry], policy: .never)
    }
}

struct GoalWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: GoalWidgetStore.widgetKind, intent: GoalWidgetIntent.self, provider: GoalProvider()) { entry in
            GoalWidgetView(entry: entry)
        }
        .configurationDisplayName("Savings goal")
        .description("One savings goal: how much is saved and what's left, with a button to add money.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Wording

/// The widget's words, kept apart from the views so each size says the same thing.
private struct GoalWording {
    let goal: GoalWidgetSnapshot.Goal

    private func money(_ minor: Int) -> String { MoneyFormatting.string(minorUnits: minor) }

    /// "£820.00 of £1,200.00".
    var progress: String { String(localized: "\(money(goal.savedMinor)) of \(money(goal.targetMinor))") }

    /// "£380.00 to go", or that it's reached.
    var left: String {
        if goal.isDone { return String(localized: "Done") }
        if goal.isReached { return String(localized: "Goal reached") }
        return String(localized: "\(money(goal.remainingMinor)) to go")
    }

    /// "68%".
    var percent: String { String(localized: "\(goal.percent)%") }

    var tone: Design.Tone { goal.isReached ? .positive : .accent }

    /// What VoiceOver reads for the whole widget.
    var accessibility: String { String(localized: "Savings goal \(goal.name): \(progress), \(left)") }

    /// What VoiceOver reads while the system hides the amounts (a locked iPhone): no figures.
    var redactedAccessibility: String { String(localized: "Savings goal \(goal.name)") }

    /// The label for VoiceOver, without amounts when `reasons` hide private content.
    func accessibility(_ reasons: RedactionReasons) -> String {
        reasons.contains(.privacy) ? redactedAccessibility : accessibility
    }
}

// MARK: - Views

struct GoalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GoalEntry

    var body: some View {
        Group {
            switch entry.state {
            case .goal(let goal):
                let wording = GoalWording(goal: goal)
                switch family {
                case .accessoryCircular: GoalCircularView(goal: goal, wording: wording)
                case .accessoryRectangular: GoalRectangularView(goal: goal, wording: wording)
                default: GoalSmallView(goal: goal, wording: wording, addAmountMinor: entry.addAmountMinor)
                }
            case .noGoals:
                GoalMessageView(family: family, message: String(localized: "Add a savings goal in DayLedger"),
                                short: String(localized: "Add a goal"))
            case .missing:
                GoalMessageView(family: family, message: String(localized: "This goal was deleted. Touch and hold to choose another."),
                                short: String(localized: "Goal deleted"))
            }
        }
        .widgetURL(link)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    /// The goal's page in the app; Today when there is no goal to open.
    private var link: URL {
        if case .goal(let goal) = entry.state { return GoalWidgetLink.url(goalID: goal.id) }
        return WidgetLink.today
    }
}

private struct GoalSmallView: View {
    let goal: GoalWidgetSnapshot.Goal
    let wording: GoalWording
    let addAmountMinor: Int
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            Text(verbatim: goal.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Design.Palette.textSecondary)
                .lineLimit(1)
            HStack(alignment: .center, spacing: Design.Spacing.xs) {
                ProgressRing(verbatim: goal.name, progress: goal.fraction, tone: wording.tone, diameter: 56, lineWidth: 7) {
                    if goal.isReached {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Design.Palette.positive)
                    } else {
                        Text(verbatim: wording.percent)
                            .font(.system(.caption2, design: .rounded).weight(.semibold).monospacedDigit())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                }
                .accessibilityHidden(true)
                Spacer(minLength: 0)
                if !goal.isDone {
                    AddToGoalButton(goal: goal, amountMinor: addAmountMinor)
                }
            }
            Spacer(minLength: 0)
            Text(verbatim: wording.progress)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .privacySensitive()
            Text(verbatim: wording.left)
                .font(.caption2)
                .foregroundStyle(goal.isReached ? Design.Palette.positive : Design.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The figures read as one label; the add button stays its own element.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: wording.accessibility(redactionReasons)))
    }
}

/// "+£10": puts the widget's amount aside for the goal without opening the app.
private struct AddToGoalButton: View {
    let goal: GoalWidgetSnapshot.Goal
    let amountMinor: Int

    /// Whole pounds ("£10"): the amount is always a whole number of pounds.
    private var amount: String {
        (amountMinor / 100).formatted(.currency(code: "GBP").precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
    }

    var body: some View {
        Button(intent: AddMoneyToGoalWidgetIntent(goalID: goal.id, amountMinor: amountMinor)) {
            Text(verbatim: "+\(amount)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(Design.Palette.accent)
        .accessibilityLabel(Text("Add \(amount) to \(goal.name)"))
    }
}

private struct GoalCircularView: View {
    let goal: GoalWidgetSnapshot.Goal
    let wording: GoalWording
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        Gauge(value: goal.fraction) {
            Image(systemName: "target")
        } currentValueLabel: {
            if goal.isReached {
                Image(systemName: "checkmark")
            } else {
                Text(verbatim: wording.percent)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: wording.accessibility(redactionReasons)))
    }
}

private struct GoalRectangularView: View {
    let goal: GoalWidgetSnapshot.Goal
    let wording: GoalWording
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
        HStack(spacing: Design.Spacing.sm) {
            Gauge(value: goal.fraction) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: goal.isReached ? "checkmark" : "target")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: goal.name)
                    .font(.headline)
                    .lineLimit(1)
                    .widgetAccentable()
                Text(verbatim: wording.progress)
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
                Text(verbatim: wording.left)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: wording.accessibility(redactionReasons)))
    }
}

/// Shown when there is no goal to show.
private struct GoalMessageView: View {
    let family: WidgetFamily
    let message: String
    let short: String

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "target")
                    .font(.title3)
                    .widgetAccentable()
            }
            .accessibilityLabel(Text(verbatim: short))
        case .accessoryRectangular:
            Label(short, systemImage: "target")
                .font(.headline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                Image(systemName: "target")
                    .font(.title3)
                    .foregroundStyle(Design.Palette.accent)
                Spacer(minLength: 0)
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

#Preview(as: .systemSmall) {
    GoalWidget()
} timeline: {
    GoalEntry(date: .now, state: .goal(GoalWidgetSnapshot.placeholder.goals[0]))
    GoalEntry(date: .now, state: .noGoals)
}

#Preview(as: .accessoryRectangular) {
    GoalWidget()
} timeline: {
    GoalEntry(date: .now, state: .goal(GoalWidgetSnapshot.placeholder.goals[0]))
}
