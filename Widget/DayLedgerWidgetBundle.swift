import SharedModels
import SwiftUI
import WidgetKit

@main
struct DayLedgerWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpendWidget()
        StreakWidget()
        CategorySpendWidget()
        PaydayWidget()
        GoalWidget()
        // Controls (Control Centre, the Lock Screen, the Action button) exist from iOS 18.
        if #available(iOS 18.0, *) {
            SpendControl()
            AddPaymentControl()
        }
    }
}

struct SpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.widgetKind, provider: SpendProvider()) { entry in
            SpendWidgetView(entry: entry)
        }
        .configurationDisplayName("Today's spending")
        .description("Your total spend today and the latest transactions. The large size adds your budgets and upcoming payments.")
        // Same kind as before, so widgets people already placed keep working.
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

#Preview(as: .systemMedium) {
    SpendWidget()
} timeline: {
    SpendEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .systemLarge) {
    SpendWidget()
} timeline: {
    SpendEntry(date: .now, snapshot: .largePlaceholder)
}

#Preview(as: .accessoryRectangular) {
    SpendWidget()
} timeline: {
    SpendEntry(date: .now, snapshot: .placeholder)
}
