import SharedModels
import SwiftUI

/// Subscriptions and other payments that repeat, with what they cost a month.
struct RecurringPaymentsView: View {
    let payments: [RecurringPayment]
    let monthlyTotalMinor: Int

    var body: some View {
        List {
            Section {
                LabeledContent("Per month, about", value: MoneyFormatting.string(minorUnits: monthlyTotalMinor))
                LabeledContent("Per year, about", value: MoneyFormatting.string(minorUnits: monthlyTotalMinor * 12))
            } footer: {
                Text("Worked out on this iPhone from payments to the same merchant, of about the same amount, at a regular interval. Weekly and yearly payments are converted to a monthly cost.")
            }

            Section("Next payment first") {
                ForEach(payments) { payment in
                    RecurringPaymentRow(payment: payment)
                }
            }
        }
        .navigationTitle("Regular payments")
    }
}

struct RecurringPaymentRow: View {
    let payment: RecurringPayment

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: payment.category.symbolName)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(payment.merchant)
                Text("\(cadenceText) · next \(payment.nextExpected.formatted(.dateTime.day().month()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormatting.string(minorUnits: payment.amountMinor))
                    .monospacedDigit()
                if let rise = payment.priceRiseMinor {
                    PriceRiseLabel(riseMinor: rise)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recurringPayment")
    }

    private var cadenceText: String {
        switch payment.cadence {
        case .weekly: return String(localized: "Weekly")
        case .monthly: return String(localized: "Monthly")
        case .yearly: return String(localized: "Yearly")
        }
    }
}

/// "Up £1.00" on a regular payment whose latest price went up.
struct PriceRiseLabel: View {
    let riseMinor: Int

    var body: some View {
        Label("Up \(MoneyFormatting.string(minorUnits: riseMinor))", systemImage: "arrow.up.right")
            .font(.caption)
            .foregroundStyle(.orange)
            .accessibilityLabel(Text("Price went up by \(MoneyFormatting.string(minorUnits: riseMinor))"))
            .accessibilityIdentifier("priceRise")
    }
}
