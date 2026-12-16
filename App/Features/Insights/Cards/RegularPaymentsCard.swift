import SharedModels
import SwiftUI

/// The Regular payments card: what repeating payments come to a month and the first few of them.
/// "See all" opens the full list, with reminders and yearly costs.
struct RegularPaymentsCard: View {
    let model: InsightsViewModel
    let seeAll: () -> Void

    var body: some View {
        let preview = InsightsCards.preview(model.recurring)
        InsightsCardContainer(card: .regularPayments, title: String(localized: "Regular payments"), seeAll: seeAll) {
            if let share = model.recurringShareOfSpending {
                DiscreetText(String(localized: "About \(MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor)) a month, about \(share.formatted(.percent.precision(.fractionLength(0)))) of a usual month's spending. Found from payments that repeat."))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityIdentifier("recurringShare")
            } else {
                DiscreetText(String(localized: "About \(MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor)) a month, found from payments that repeat."))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            ForEach(preview.shown) { payment in
                RecurringPaymentRow(payment: payment, isNew: model.isNew(payment))
            }
            if preview.hiddenCount > 0 {
                CardMoreLine(text: preview.hiddenCount == 1 ? String(localized: "1 more regular payment")
                                                            : String(localized: "\(preview.hiddenCount) more regular payments"))
                    .accessibilityIdentifier("otherRecurringPayments")
            }
        }
    }
}
