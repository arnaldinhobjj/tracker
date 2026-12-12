import SharedModels
import SwiftUI

/// The Habits card: the dearest day of the week, the part of the day most goes in, and a weekend
/// day against a weekday. The full breakdowns are on its "See all" page.
struct HabitsCard: View {
    let habits: HabitsCardSummary
    let seeAll: () -> Void

    var body: some View {
        InsightsCardContainer(card: .habits, title: String(localized: "Habits"), seeAll: seeAll) {
            if let day = habits.busiestWeekday {
                CardFigureRow(title: String(localized: "Dearest day of the week"),
                              value: Calendar.current.weekdaySymbols[(day.weekday - 1) % 7],
                              detail: String(localized: "\(MoneyFormatting.string(minorUnits: day.averageMinor)) on average"))
                    .accessibilityIdentifier("habitWeekday")
            }
            if let part = habits.busiestPart {
                CardFigureRow(title: String(localized: "Most spent in the"),
                              value: part.part.title,
                              detail: MoneyFormatting.string(minorUnits: part.amountMinor))
                    .accessibilityIdentifier("habitTimeOfDay")
            }
            if let weekend = habits.weekend {
                CardFigureRow(title: String(localized: "A weekend day"),
                              value: MoneyFormatting.string(minorUnits: weekend.weekendPerDayMinor),
                              detail: String(localized: "\(MoneyFormatting.string(minorUnits: weekend.weekdayPerDayMinor)) on a weekday"))
                    .accessibilityIdentifier("habitWeekend")
            }
        }
    }
}
