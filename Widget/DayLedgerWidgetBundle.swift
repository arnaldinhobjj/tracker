import AppIntents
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
        NextBillWidget()
        BalancesWidget()
        // Controls (Control Centre, the Lock Screen, the Action button) exist from iOS 18.
        if #available(iOS 18.0, *) {
            SpendControl()
            AddPaymentControl()
        }
    }
}

struct SpendWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshotStore.widgetKind, intent: HideAmountsWidgetIntent.self,
                               provider: HidingAmountsProvider(base: SpendProvider())) { entry in
            SpendWidgetView(entry: entry.base)
                .environment(\.widgetHidesAmounts, entry.hidesAmounts)
        }
        .configurationDisplayName("Today's spending")
        .description("Your total spend today and the latest transactions. The large size adds your budgets and upcoming payments. Edit the widget to hide amounts.")
        // Same kind as before, so widgets people already placed keep working.
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

#Preview(as: .systemMedium) {
    SpendWidget()
} timeline: {
    HidingAmountsEntry(base: SpendEntry(date: .now, snapshot: .placeholder), hidesAmounts: false)
}

#Preview(as: .systemLarge) {
    SpendWidget()
} timeline: {
    HidingAmountsEntry(base: SpendEntry(date: .now, snapshot: .largePlaceholder), hidesAmounts: false)
}

#Preview(as: .accessoryRectangular) {
    SpendWidget()
} timeline: {
    HidingAmountsEntry(base: SpendEntry(date: .now, snapshot: .placeholder), hidesAmounts: false)
}
