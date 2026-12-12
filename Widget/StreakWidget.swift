import SharedModels
import SwiftUI
import WidgetKit

/// The under-budget streak: how many days in a row spending stayed within the daily allowance,
/// and whether today is still safe. Small on the Home Screen, and all three Lock Screen sizes.
struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.streakWidgetKind, provider: StreakProvider()) { entry in
            StreakWidgetView(entry: entry)
        }
        .configurationDisplayName("Budget streak")
        .description("Days in a row under budget, and whether today is still safe.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct StreakEntry: TimelineEntry {
    let date: Date
    let state: StreakWidgetState
}

/// What the widget has to show.
enum StreakWidgetState: Equatable {
    /// No snapshot yet, or no bank connected.
    case notConnected
    /// A bank is connected but there are no budgets, so there is no allowance to stay within.
    case noBudgets
    case streak(WidgetSnapshot.Streak, currency: String)

    init(snapshot: WidgetSnapshot?, at date: Date) {
        guard let snapshot, snapshot.hasBankConnection else {
            self = .notConnected
            return
        }
        if let streak = snapshot.displayedStreak(at: date) {
            self = .streak(streak, currency: snapshot.currency)
        } else {
            self = .noBudgets
        }
    }
}

/// Reads the snapshot the app wrote to the App Group, like `SpendProvider`. No networking.
struct StreakProvider: TimelineProvider {
    private var store: WidgetSnapshotStore? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return WidgetSnapshotStore(appGroupID: groupID)
    }

    func placeholder(in context: Context) -> StreakEntry {
        StreakEntry(date: Date(), state: StreakWidgetState(snapshot: .streakPlaceholder, at: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (StreakEntry) -> Void) {
        let now = Date()
        let snapshot = context.isPreview ? .streakPlaceholder : store?.load()
        completion(StreakEntry(date: now, state: StreakWidgetState(snapshot: snapshot, at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StreakEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let snapshot = store?.load()
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        // Two entries: now, and midnight, when today joins the run (or ends it) and a new day starts.
        let entries = [
            StreakEntry(date: now, state: StreakWidgetState(snapshot: snapshot, at: now)),
            StreakEntry(date: midnight, state: StreakWidgetState(snapshot: snapshot, at: midnight)),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

// MARK: - Wording

/// The widget's words, kept apart from the views so each size says the same thing.
private struct StreakWording {
    let streak: WidgetSnapshot.Streak
    let currency: String

    var days: Int { streak.currentDays }

    /// Under the big number: "day under budget" / "days under budget". The plural forms come
    /// from the String Catalog ("days under budget (%lld)"), which leaves the number out.
    var unit: String { String(localized: "days under budget (\(days))") }

    /// "5 days under budget". The plural forms come from the String Catalog
    /// ("%lld days under budget").
    var headline: String { String(localized: "\(days) days under budget") }

    /// How far this run is towards the best one, for the ring.
    var progress: Double { streak.progressTowardsBest }

    /// Good news while today is safe, bad news once it is over.
    var tone: Design.Tone { streak.isTodaySafe ? .positive : .negative }

    /// "£18.40 left today", "Today is safe so far" or "Over today's allowance".
    var status: String {
        guard streak.isTodaySafe else { return "Over today's allowance" }
        guard let left = streak.todayLeftMinor else { return "Today is safe so far" }
        return "\(MoneyFormatting.string(minorUnits: left, currencyCode: currency)) left today"
    }

    /// One line for the inline Lock Screen widget.
    var inline: String {
        streak.isTodaySafe ? "\(days)-day streak, today is safe" : "Over budget today"
    }

    var statusSymbol: String { streak.isTodaySafe ? "checkmark.circle.fill" : "exclamationmark.circle.fill" }
    var flameSymbol: String { streak.isTodaySafe ? "flame.fill" : "flame" }
}

// MARK: - Views

// Spacing, colours and the ring come from the design kit (App/Design), which project.yml
// compiles into the widget as well as the app.

struct StreakWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StreakEntry

    var body: some View {
        Group {
            switch entry.state {
            case .streak(let streak, let currency):
                let wording = StreakWording(streak: streak, currency: currency)
                switch family {
                case .accessoryRectangular: StreakRectangularView(wording: wording)
                case .accessoryInline: StreakInlineView(wording: wording)
                case .accessoryCircular: StreakCircularView(wording: wording)
                default: StreakSmallView(wording: wording)
                }
            case .noBudgets:
                StreakMessageView(family: family, symbol: "flame",
                                  message: "Set a budget in DayLedger to start a streak",
                                  short: "Set a budget to start")
            case .notConnected:
                StreakMessageView(family: family, symbol: "building.columns",
                                  message: "Open DayLedger to connect your bank",
                                  short: "DayLedger: open to connect")
            }
        }
        .widgetURL(WidgetLink.today)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

private struct StreakSmallView: View {
    let wording: StreakWording

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            HStack(alignment: .top, spacing: Design.Spacing.sm) {
                // The ring fills as the run gets closer to the best one.
                ProgressRing("Progress towards your best streak", progress: wording.progress, tone: wording.tone,
                             diameter: 52, lineWidth: 6) {
                    Text("\(wording.days)")
                        .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                HStack(spacing: Design.Spacing.xs) {
                    Image(systemName: wording.flameSymbol)
                        .foregroundStyle(Design.Palette.accent)
                        .accessibilityHidden(true)
                    Text("Streak")
                        .foregroundStyle(Design.Palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.caption.weight(.semibold))
            }

            Text(wording.unit)
                .font(.caption)
                .foregroundStyle(Design.Palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 0)

            // The tick or warning sign says it as well as the colour does.
            HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.xs) {
                Image(systemName: wording.statusSymbol)
                    .foregroundStyle(wording.tone.color)
                    .accessibilityHidden(true)
                Text(wording.status)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .privacySensitive()
            }
            .font(.caption2.weight(.medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Budget streak: \(wording.headline). \(wording.status)"))
    }
}

private struct StreakRectangularView: View {
    let wording: StreakWording

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(wording.headline, systemImage: wording.flameSymbol)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Text(wording.status)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive()
            if wording.streak.bestDays > wording.days {
                Text("Best: \(wording.streak.bestDays)")
                    .font(.caption2)
                    // The Lock Screen draws in its own tint, so the system style is kept here.
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StreakInlineView: View {
    let wording: StreakWording

    var body: some View {
        Label(wording.inline, systemImage: wording.flameSymbol)
    }
}

private struct StreakCircularView: View {
    let wording: StreakWording

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: wording.flameSymbol)
                    .font(.caption2)
                    .widgetAccentable()
                Text("\(wording.days)")
                    .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
        }
        // The bare number isn't meaningful on its own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Budget streak: \(wording.headline). \(wording.inline)"))
    }
}

/// Shown when there is no streak to show: no bank yet, or no budgets.
private struct StreakMessageView: View {
    let family: WidgetFamily
    let symbol: String
    let message: String
    let short: String

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(short)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: symbol)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(message))
        default:
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                Image(systemName: symbol)
                    .foregroundStyle(Design.Palette.accent)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

#Preview(as: .systemSmall) {
    StreakWidget()
} timeline: {
    StreakEntry(date: .now, state: StreakWidgetState(snapshot: .streakPlaceholder, at: .now))
    StreakEntry(date: .now, state: .noBudgets)
}

#Preview(as: .accessoryRectangular) {
    StreakWidget()
} timeline: {
    StreakEntry(date: .now, state: StreakWidgetState(snapshot: .streakPlaceholder, at: .now))
}
