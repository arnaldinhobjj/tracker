import SharedModels
import SwiftUI

/// The Until payday page: the forecast, each figure it comes from, the regular payments due
/// before payday, and in plain words how it was worked out and what it leaves out.
struct PaydayForecastView: View {
    let forecast: PaydayForecast

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                    Text(verbatim: PaydayForecastText.leftRange(forecast))
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                    Text(verbatim: PaydayForecastText.outlookLine(forecast))
                        .font(.subheadline)
                        .foregroundStyle(PaydayForecastText.outlookColor(forecast))
                }
                .padding(.vertical, Design.Spacing.xs)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("paydayForecastSummary")
            } header: {
                Text(verbatim: PaydayForecastText.paydayLine(forecast))
            }

            Section {
                LabeledContent {
                    Text(verbatim: money(forecast.startMinor)).monospacedDigit()
                } label: {
                    Text("Balances now")
                    Text(verbatim: balancesDetail)
                }
                LabeledContent {
                    Text(verbatim: money(-forecast.paymentsMinor)).monospacedDigit()
                } label: {
                    Text("Regular payments before payday")
                    Text(verbatim: PaydayForecastText.paymentsCount(forecast.payments.count))
                }
                LabeledContent {
                    Text(verbatim: spendRangeSigned).monospacedDigit()
                } label: {
                    Text("Everyday spending")
                    Text(verbatim: String(localized: "Usually about \(PaydayForecastText.roughMoney(forecast.spendLikelyMinor, forecast.currency))"))
                }
                LabeledContent {
                    Text(verbatim: PaydayForecastText.leftRange(forecast)).monospacedDigit().fontWeight(.semibold)
                } label: {
                    Text("Left on payday")
                }
            } header: {
                Text("The sum")
            }

            if !forecast.payments.isEmpty {
                Section("Due before payday") {
                    ForEach(forecast.payments) { payment in
                        LabeledContent {
                            Text(verbatim: money(payment.amountMinor)).monospacedDigit()
                        } label: {
                            Label {
                                Text(verbatim: payment.merchant)
                                Text(verbatim: payment.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            } icon: {
                                Image(systemName: payment.category.symbolName)
                            }
                        }
                    }
                }
            }

            Section {
                ForEach(Array(explanation.enumerated()), id: \.offset) { index, paragraph in
                    Text(verbatim: paragraph)
                        .font(.callout)
                        .accessibilityIdentifier("paydayForecastExplanation.\(index)")
                }
            } header: {
                Text("How it's worked out")
            } footer: {
                Text("A guide, not a promise. Worked out on this iPhone from your balances and transactions; nothing is sent anywhere.")
            }
        }
        .navigationTitle("Until payday")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func money(_ minor: Int) -> String { PaydayForecastText.money(minor, forecast.currency) }

    /// "−£300 to −£490": everyday spending is money going out.
    private var spendRangeSigned: String {
        PaydayForecastText.range(low: -forecast.spendLowMinor, high: -forecast.spendHighMinor, currency: forecast.currency)
    }

    private var balancesDetail: String {
        guard let updated = forecast.balancesUpdatedAt else { return String(localized: "Accounts minus what's owed on cards") }
        let when = Calendar.current.isDateInToday(updated)
            ? updated.formatted(date: .omitted, time: .shortened)
            : updated.formatted(.dateTime.day().month(.abbreviated))
        return String(localized: "Accounts minus what's owed on cards, updated \(when)")
    }

    /// The method in plain words, one paragraph each.
    private var explanation: [String] {
        let date = forecast.payday.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let currency = forecast.currency
        var paragraphs = [
            String(localized: "Pay is expected on \(date): your last pay plus the usual gap between your recent paydays."),
            String(localized: "DayLedger starts from your balances now, takes off each regular payment due before then, and takes off what your everyday spending usually comes to over \(forecast.days) days."),
        ]
        switch forecast.basis {
        case .stretches(let count):
            paragraphs.append(String(localized: "For everyday spending it added up every \(forecast.days)-day stretch in your last \(forecast.historyDays) days (\(count) stretches), leaving out regular payments so they aren't counted twice. The range runs from the cheapest fifth of those stretches to the dearest fifth: \(PaydayForecastText.spendRange(forecast)), with \(PaydayForecastText.roughMoney(forecast.spendLikelyMinor, currency)) in the middle."))
        case .dailyAverage:
            let perDay = forecast.days > 0 ? forecast.spendLikelyMinor / forecast.days : 0
            paragraphs.append(String(localized: "DayLedger has \(forecast.historyDays) days of your spending so far, so it used your average day (\(money(perDay)), leaving out regular payments) and how much your days vary: \(PaydayForecastText.spendRange(forecast)) over \(forecast.days) days. The range gets more reliable as your history grows."))
        }
        paragraphs.append(String(localized: "Other money coming in before payday, transfers between your own accounts and one-off bills DayLedger can't see coming aren't counted. Figures are rounded to the nearest \(PaydayForecastText.roughMoney(PaydayForecastText.roundingMinor, currency))."))
        return paragraphs
    }
}
