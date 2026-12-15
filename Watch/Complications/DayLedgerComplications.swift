import SwiftUI
import WidgetKit

/// Watch face complications: today's total, what's left to spend today, and the streak. They read
/// the glance the watch app saved from the iPhone; they never reach the network.
@main
struct DayLedgerComplications: WidgetBundle {
    var body: some Widget {
        SpentTodayComplication()
        LeftTodayComplication()
        StreakComplication()
    }
}

// MARK: - Timeline

struct GlanceEntry: TimelineEntry {
    let date: Date
    /// Nil until the iPhone has sent something.
    let glance: WatchGlance?
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: Date(), glance: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        let now = Date()
        let glance = context.isPreview ? .placeholder : WatchGlanceStore.shared?.load()
        completion(GlanceEntry(date: now, glance: glance?.displayed(at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let glance = WatchGlanceStore.shared?.load()
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        // Now, and midnight, when today starts empty and the streak moves on. The watch app
        // reloads the timelines whenever the iPhone sends new figures.
        let entries = [
            GlanceEntry(date: now, glance: glance?.displayed(at: now)),
            GlanceEntry(date: midnight, glance: glance?.displayed(at: midnight)),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

private var families: [WidgetFamily] { [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner] }

// MARK: - Widgets

struct SpentTodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayLedgerWatchSpentToday", provider: GlanceProvider()) { entry in
            SpentTodayView(glance: entry.glance)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Spent today")
        .description("What you've spent today.")
        .supportedFamilies(families)
    }
}

struct LeftTodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayLedgerWatchLeftToday", provider: GlanceProvider()) { entry in
            LeftTodayView(glance: entry.glance)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Left to spend today")
        .description("What your budgets leave for today.")
        .supportedFamilies(families)
    }
}

struct StreakComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayLedgerWatchStreak", provider: GlanceProvider()) { entry in
            StreakView(glance: entry.glance)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Budget streak")
        .description("Days in a row within your daily allowance.")
        .supportedFamilies(families)
    }
}

// MARK: - Views

/// One complication's content in each family: a symbol, a short value and a longer line.
private struct ComplicationLayout: View {
    @Environment(\.widgetFamily) private var family
    let symbol: String
    let title: String
    let value: String
    let line: String
    var tint: Color = .accentColor

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.caption2).foregroundStyle(tint)
                    Text(value)
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .padding(4)
            }
        case .accessoryCorner:
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .widgetLabel(value)
        case .accessoryInline:
            Label(line, systemImage: symbol)
        default:
            VStack(alignment: .leading, spacing: 1) {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .foregroundStyle(tint)
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(line)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SpentTodayView: View {
    let glance: WatchGlance?

    var body: some View {
        if let glance {
            ComplicationLayout(symbol: "sterlingsign.circle", title: String(localized: "Today"), value: glance.spentText,
                               line: String(localized: "\(glance.spentText) spent today"))
        } else {
            ComplicationLayout(symbol: "sterlingsign.circle", title: String(localized: "Today"), value: "–",
                               line: String(localized: "Open DayLedger on iPhone"))
        }
    }
}

struct LeftTodayView: View {
    let glance: WatchGlance?

    var body: some View {
        if let glance, let short = glance.leftShortText, let line = glance.leftText {
            ComplicationLayout(symbol: glance.isOverToday ? "exclamationmark.circle" : "checkmark.circle",
                               title: String(localized: "Left today"), value: short, line: line,
                               tint: glance.isOverToday ? .red : .green)
        } else {
            ComplicationLayout(symbol: "checkmark.circle", title: String(localized: "Left today"), value: "–",
                               line: glance == nil ? String(localized: "Open DayLedger on iPhone")
                                                   : String(localized: "Set budgets on iPhone"))
        }
    }
}

struct StreakView: View {
    let glance: WatchGlance?

    var body: some View {
        if let glance, let streak = glance.streak, let line = glance.streakText {
            ComplicationLayout(symbol: streak.isTodaySafe ? "flame.fill" : "flame", title: String(localized: "Streak"),
                               value: "\(streak.currentDays)", line: line,
                               tint: streak.isTodaySafe ? .orange : .secondary)
        } else {
            ComplicationLayout(symbol: "flame", title: String(localized: "Streak"), value: "–",
                               line: glance == nil ? String(localized: "Open DayLedger on iPhone")
                                                   : String(localized: "Set budgets on iPhone"))
        }
    }
}
