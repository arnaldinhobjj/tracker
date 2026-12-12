import Charts
import SharedModels
import SwiftUI

/// "See all" for the Habits card: spending by time of day, weekends against weekdays, and the
/// average for each day of the week.
struct HabitsDetailView: View {
    let model: InsightsViewModel

    private var charts: InsightsCharts { InsightsCharts(model: model) }

    var body: some View {
        List {
            if model.timeOfDay.contains(where: { $0.paymentCount > 0 }) {
                Section {
                    ForEach(model.timeOfDay) { spend in
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: spend.amountMinor)).monospacedDigit()
                        } label: {
                            Text(spend.part.title)
                            Text(spend.paymentCount == 1 ? String(localized: "1 payment")
                                                         : String(localized: "\(spend.paymentCount) payments"))
                        }
                        .accessibilityIdentifier("timeOfDay")
                    }
                } header: {
                    Text("By time of day")
                } footer: {
                    Text("Payments your bank gave a time for. Morning is 5am to noon, afternoon to 5pm, evening to 10pm.")
                }
            }

            if let split = model.weekendSplit, split.weekendDays > 0, split.weekdayDays > 0,
               split.weekendMinor + split.weekdayMinor > 0 {
                Section {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: split.weekdayMinor)).monospacedDigit()
                    } label: {
                        Text("Weekdays")
                        Text("About \(MoneyFormatting.string(minorUnits: split.weekdayPerDayMinor ?? 0)) a day")
                    }
                    .accessibilityIdentifier("weekdaySpend")
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: split.weekendMinor)).monospacedDigit()
                    } label: {
                        Text("Weekends")
                        Text("About \(MoneyFormatting.string(minorUnits: split.weekendPerDayMinor ?? 0)) a day")
                    }
                    .accessibilityIdentifier("weekendSpend")
                } header: {
                    Text("Weekends and weekdays")
                } footer: {
                    Text(model.isCurrentMonth ? LocalizedStringKey("Up to yesterday.") : LocalizedStringKey("The whole month."))
                }
            }

            if model.weekdayAverages.contains(where: { $0.averageMinor > 0 }) {
                Section {
                    charts.weekdayChart
                } header: {
                    Text("By day of the week")
                } footer: {
                    Text("Average over the last \(InsightsViewModel.weekdayWeeks) full weeks.")
                }
            }
        }
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
    }
}
