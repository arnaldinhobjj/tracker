import SharedModels
import SwiftUI
import WidgetKit

/// Until payday: what's left after the bills (and income) due before payday, the usual pace of
/// everyday spending, and how many days are left. The amounts are hidden while the iPhone is locked.
struct PaydayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PaydayWidgetStore.widgetKind, intent: HideAmountsWidgetIntent.self,
                               provider: HidingAmountsProvider(base: PaydayProvider())) { entry in
            PaydayWidgetView(entry: entry.base)
                .environment(\.widgetHidesAmounts, entry.hidesAmounts)
        }
        .configurationDisplayName("Until payday")
        .description("What's left after the bills due before payday, and how many days to go. Edit the widget to hide amounts.")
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
    @Environment(\.widgetHidesAmounts) private var hidesAmounts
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
                Text(verbatim: money(snapshot.knownMinor, snapshot.currency))
                    .font(family == .systemSmall ? .title3.weight(.bold) : .title2.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(snapshot.knownMinor < 0 ? Color.red : Color.primary)
                    .privacySensitive()
                Text("after bills due")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if family == .systemMedium {
                    Text(verbatim: paceLine(snapshot))
                        .font(.caption)
                        .foregroundStyle(snapshot.likelyMinor < 0 ? Color.red : Color.secondary)
                        .lineLimit(2)
                        .privacySensitive()
                }
                Text(verbatim: daysLine(days, payday: snapshot.payday))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("Until payday", systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Open DayLedger to see what's left after bills until payday.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func money(_ minor: Int, _ currency: String) -> String {
        WidgetAmounts.money(minorUnits: minor, currencyCode: currency, hidden: hidesAmounts)
    }

    /// "About £40 a day leaves about £550", the estimate rounded to £10 like the app.
    private func paceLine(_ snapshot: PaydayWidgetSnapshot) -> String {
        let perDay = money(snapshot.perDayMinor, snapshot.currency)
        let rounded = Int((Double(abs(snapshot.likelyMinor)) / 1_000).rounded()) * 1_000
        let left = (Decimal(rounded) / 100).formatted(.currency(code: snapshot.currency).precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
        return snapshot.likelyMinor >= 0
            ? String(localized: "About \(perDay) a day leaves about \(left)")
            : String(localized: "About \(perDay) a day runs about \(left) short")
    }

    private func daysLine(_ days: Int, payday: Date) -> String {
        let date = payday.formatted(.dateTime.weekday(.abbreviated).day())
        return days == 1 ? String(localized: "Pay \(date), tomorrow") : String(localized: "Pay \(date), in \(days) days")
    }
}

#Preview(as: .systemSmall) {
    PaydayWidget()
} timeline: {
    HidingAmountsEntry(base: PaydayEntry(date: .now, snapshot: .placeholder), hidesAmounts: false)
    HidingAmountsEntry(base: PaydayEntry(date: .now, snapshot: nil), hidesAmounts: false)
}
