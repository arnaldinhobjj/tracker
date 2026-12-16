import SharedModels
import SwiftUI

/// The Until payday page: what's counted (balances, income and bills due before payday, each
/// listed), what usual everyday spending would leave at that pace, and in plain words how it was
/// worked out and what it leaves out.
struct PaydayForecastView: View {
    let forecast: PaydayForecast

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                    Text(verbatim: money(forecast.knownMinor))
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(forecast.knownMinor < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                    Text("Left after the bills and income due before payday")
                        .font(.footnote)
                        .foregroundStyle(Design.Palette.textSecondary)
                    Text(verbatim: PaydayForecastText.paceLine(forecast))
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
                if forecast.pendingNotInBalanceMinor > 0 {
                    LabeledContent {
                        Text(verbatim: money(-forecast.pendingNotInBalanceMinor)).monospacedDigit()
                    } label: {
                        Text("Pending payments")
                        Text("Not in your bank's balance yet")
                    }
                }
                if !forecast.income.isEmpty {
                    LabeledContent {
                        Text(verbatim: "+" + money(forecast.incomeMinor)).monospacedDigit()
                    } label: {
                        Text("Money coming in before payday")
                        Text(verbatim: PaydayForecastText.paymentsCount(forecast.income.count))
                    }
                }
                LabeledContent {
                    Text(verbatim: money(-forecast.paymentsMinor)).monospacedDigit()
                } label: {
                    Text("Regular payments before payday")
                    Text(verbatim: PaydayForecastText.paymentsCount(forecast.payments.count))
                }
                LabeledContent {
                    Text(verbatim: money(forecast.knownMinor)).monospacedDigit().fontWeight(.semibold)
                } label: {
                    Text("Left after bills")
                }
            } header: {
                Text("Counted")
            }

            Section {
                LabeledContent {
                    Text(verbatim: money(forecast.perDayMinor)).monospacedDigit()
                } label: {
                    Text("Usual everyday spending a day")
                    Text("Groceries, coffee, travel and so on; bills left out")
                }
                LabeledContent {
                    Text(verbatim: money(-forecast.toSpendLikelyMinor)).monospacedDigit()
                } label: {
                    Text(verbatim: forecast.days == 1 ? String(localized: "For the 1 day to payday")
                                                      : String(localized: "For the \(forecast.days) days to payday"))
                    if forecast.spentTodayMinor > 0 {
                        Text(verbatim: String(localized: "Less the \(money(forecast.spentTodayMinor)) already spent today"))
                    }
                }
                LabeledContent {
                    Text(verbatim: PaydayForecastText.roughMoney(forecast.likelyMinor, forecast.currency))
                        .monospacedDigit().fontWeight(.semibold)
                        .foregroundStyle(forecast.likelyMinor < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                } label: {
                    Text("About this left on payday")
                }
            } header: {
                Text("At your usual pace")
            }

            if !forecast.income.isEmpty {
                Section("Coming in before payday") {
                    ForEach(forecast.income) { income in
                        LabeledContent {
                            Text(verbatim: "+" + money(income.amountMinor)).monospacedDigit()
                        } label: {
                            Text(verbatim: MerchantRenames.shown(income.merchant))
                            Text(verbatim: income.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        }
                    }
                }
            }

            if !forecast.payments.isEmpty {
                Section("Due before payday") {
                    ForEach(forecast.payments) { payment in
                        LabeledContent {
                            Text(verbatim: money(payment.amountMinor)).monospacedDigit()
                        } label: {
                            Label {
                                Text(verbatim: MerchantRenames.shown(payment.merchant))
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
            String(localized: "The figure at the top is counted, not guessed: your balances now, plus money that comes in regularly before then (not your pay itself), minus each regular payment due before then. Each one is listed on this page."),
            String(localized: "The only thing DayLedger can't know is everyday spending you haven't made yet, so it shows your usual pace instead and what that would leave."),
        ]
        switch forecast.basis {
        case .stretches(let count):
            paragraphs.append(String(localized: "Your usual pace comes from your last \(forecast.historyDays) days, bills left out: DayLedger added up every \(forecast.days)-day stretch (\(count) of them) and took the one in the middle, \(PaydayForecastText.roughMoney(forecast.spendLikelyMinor, currency)), so one big shop or one quiet week doesn't throw it off. That's about \(money(forecast.perDayMinor)) a day."))
        case .dailyAverage:
            paragraphs.append(String(localized: "DayLedger has \(forecast.historyDays) days of your spending so far, so your usual pace is your average day, bills left out: about \(money(forecast.perDayMinor)). It gets more reliable as your history grows."))
        }
        paragraphs.append(String(localized: "Nothing is counted twice. What you've spent today is already in your balance, so it comes off the usual spending still to come. A regular payment or income that has already gone through, even as pending, isn't expected again. Pending payments come off your balance only when your bank's balance doesn't include them yet."))
        paragraphs.append(String(localized: "One-off money coming in, transfers between your own accounts and one-off bills DayLedger can't see coming aren't counted. Figures are rounded to the nearest \(PaydayForecastText.roughMoney(PaydayForecastText.roundingMinor, currency))."))
        return paragraphs
    }
}
