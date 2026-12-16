import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

/// Lock Screen "Next bill": the next regular payment due and when, from the snapshot the app writes
/// (the payments due within the week, as the large spending widget lists them). Edit the widget to
/// hide the amount.
struct NextBillWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshotStore.nextBillWidgetKind, intent: HideAmountsWidgetIntent.self,
                               provider: HidingAmountsProvider(base: SpendProvider())) { entry in
            NextBillWidgetView(entry: entry.base)
                .environment(\.widgetHidesAmounts, entry.hidesAmounts)
        }
        .configurationDisplayName("Next bill")
        .description("The next regular payment due and when. Edit the widget to hide the amount.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct NextBillWidgetView: View {
    let entry: SpendEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        content
            .widgetURL(WidgetLink.today)
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder
    private var content: some View {
        let bill = entry.snapshot?.nextBill(at: entry.date)
        if family == .accessoryInline {
            if let bill, let snapshot = entry.snapshot {
                Label {
                    Text(verbatim: "\(bill.merchant) \(when(bill.date)) \(amount(bill, snapshot))")
                } icon: {
                    Image(systemName: "calendar")
                }
                .privacySensitive()
            } else {
                Label("No bills due this week", systemImage: "calendar")
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("Next bill")
                    .font(.caption2)
                    .widgetAccentable()
                if let bill, let snapshot = entry.snapshot {
                    Text(bill.merchant)
                        .font(.headline)
                        .lineLimit(1)
                    Text(verbatim: "\(when(bill.date)) · \(amount(bill, snapshot))")
                        .font(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .privacySensitive()
                } else {
                    Text("No bills due this week")
                        .font(.caption)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func amount(_ bill: WidgetSnapshot.UpcomingPayment, _ snapshot: WidgetSnapshot) -> String {
        WidgetAmounts.money(minorUnits: bill.amountMinor, currencyCode: snapshot.currency, hidden: hidesAmounts)
    }

    /// "Today", "Tomorrow" or "Fri 18".
    private func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: entry.date) { return String(localized: "Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: entry.date), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "Tomorrow")
        }
        return date.formatted(.dateTime.weekday(.abbreviated).day())
    }
}

#Preview(as: .accessoryRectangular) {
    NextBillWidget()
} timeline: {
    HidingAmountsEntry(base: SpendEntry(date: .now, snapshot: .largePlaceholder), hidesAmounts: false)
}
