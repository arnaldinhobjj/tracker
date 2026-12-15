import SharedModels
import SwiftUI
import WidgetKit

/// Until payday: what will most likely be left when pay comes in, as the app worked it out, and
/// how many days are left. The amounts are hidden while the iPhone is locked.
struct PaydayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PaydayWidgetStore.widgetKind, provider: PaydayProvider()) { entry in
            PaydayWidgetView(entry: entry)
        }
        .configurationDisplayName("Until payday")
        .description("What's likely to be left when pay comes in, and how many days to go.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PaydayEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has a forecast (no balances, or no payday it can expect).
    let snapshot: PaydayWidgetSnapshot?
}

/// Reads the forecast the app wrote to the App Group. No networking.
struct PaydayProvider: TimelineProvider {
    private var store: PaydayWidgetStore? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return PaydayWidgetStore(appGroupID: groupID)
    }

    func placeholder(in context: Context) -> PaydayEntry {
        PaydayEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (PaydayEntry) -> Void) {
        completion(PaydayEntry(date: Date(), snapshot: context.isPreview ? .placeholder : store?.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PaydayEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let snapshot = store?.load()
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)
        // A new entry each midnight, so the days left count down even without the app.
        let entries = [PaydayEntry(date: now, snapshot: snapshot), PaydayEntry(date: midnight, snapshot: snapshot)]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct PaydayWidgetView: View {
    let entry: PaydayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(WidgetLink.today)
            .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = entry.snapshot, let days = snapshot.daysLeft(at: entry.date) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Until payday", systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: range(snapshot))
                    .font(family == .systemSmall ? .title3.weight(.bold) : .title2.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(color(snapshot.outlook))
                    .privacySensitive()
                Text("likely left on payday")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: daysLine(days, payday: snapshot.payday))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if family == .systemMedium, snapshot.outlook != .comfortable {
                    Text(snapshot.outlook == .short ? "Usual spending would run out before then." : "A dearer stretch could take you below zero.")
                        .font(.caption2)
                        .foregroundStyle(color(snapshot.outlook))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("Until payday", systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Open DayLedger to see what's likely left on payday.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// "£420 to £610", rounded to £10 like the app.
    private func range(_ snapshot: PaydayWidgetSnapshot) -> String {
        let low = rough(snapshot.lowMinor, snapshot.currency)
        let high = rough(snapshot.highMinor, snapshot.currency)
        return low == high ? low : "\(low)–\(high)"
    }

    private func rough(_ minor: Int, _ currency: String) -> String {
        let rounded = Int((Double(minor) / 1_000).rounded()) * 1_000
        return (Decimal(rounded) / 100).formatted(.currency(code: currency).precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
    }

    private func daysLine(_ days: Int, payday: Date) -> String {
        let date = payday.formatted(.dateTime.weekday(.abbreviated).day())
        return days == 1 ? String(localized: "Pay \(date), tomorrow") : String(localized: "Pay \(date), in \(days) days")
    }

    private func color(_ outlook: PaydayWidgetSnapshot.Outlook) -> Color {
        switch outlook {
        case .comfortable: .primary
        case .tight: .orange
        case .short: .red
        }
    }
}

#Preview(as: .systemSmall) {
    PaydayWidget()
} timeline: {
    PaydayEntry(date: .now, snapshot: .placeholder)
    PaydayEntry(date: .now, snapshot: nil)
}
