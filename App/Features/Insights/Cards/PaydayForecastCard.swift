import SharedModels
import SwiftUI

/// The Until payday card: what will most likely be left when pay next comes in, as a range, with
/// the three figures it comes from. "How it's worked out" opens the full explanation. Shown only
/// while there are balances and a payday DayLedger can expect; worked out on this iPhone.
struct PaydayForecastCard: View {
    let forecast: PaydayForecast
    let showDetails: () -> Void

    /// The forecast for the Insights tab, or nil when there's nothing to go on (no balances, no
    /// payday DayLedger can expect, or too little history).
    @MainActor
    static func forecast(model: InsightsViewModel, environment: AppEnvironment, now: Date = Date(),
                         calendar: Calendar = .current) -> PaydayForecast? {
        guard let balances = AccountBalanceService.current?.summary, !balances.isEmpty,
              let payday = model.nextPayday else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -PaydayForecast.historyDays, to: today) else { return nil }
        let repository = environment.transactionRepository
        // Yearly bills are found in a longer history than the regular list's, so add the ones
        // renewing soon, as the bills calendar does; otherwise one due before payday is missed.
        let payments = BillsCalendar.payments(model.recurring, adding: model.yearlyRenewalsSoon)
        return PaydayForecast.make(balances: balances, payments: payments, nextPayday: payday,
                                   transactions: repository.transactions(from: start, to: today),
                                   firstDay: repository.earliestTransactionDate(), now: now, calendar: calendar)
    }

    var body: some View {
        DesignCard {
            SectionHeader(verbatim: String(localized: "Until payday"), subtitle: PaydayForecastText.paydayLine(forecast))

            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: PaydayForecastText.leftRange(forecast))
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(verbatim: PaydayForecastText.outlookLine(forecast))
                    .font(.footnote)
                    .foregroundStyle(PaydayForecastText.outlookColor(forecast))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Left on payday"))
            .accessibilityValue(Text(verbatim: "\(PaydayForecastText.leftRange(forecast)). \(PaydayForecastText.outlookLine(forecast))"))
            .accessibilityIdentifier("paydayForecastRange")

            CardFigureRow(title: String(localized: "Balances now"),
                          value: PaydayForecastText.money(forecast.startMinor, forecast.currency))
            if !forecast.payments.isEmpty {
                CardFigureRow(title: String(localized: "Regular payments"),
                              value: PaydayForecastText.money(-forecast.paymentsMinor, forecast.currency),
                              detail: PaydayForecastText.paymentsCount(forecast.payments.count))
            }
            CardFigureRow(title: String(localized: "Everyday spending"),
                          value: PaydayForecastText.spendRange(forecast),
                          detail: PaydayForecastText.daysLine(forecast.days))

            Button(action: showDetails) {
                Text("How it's worked out")
                    .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            // Borderless, so a tap elsewhere on the row doesn't press it.
            .buttonStyle(.borderless)
            .accessibilityIdentifier("paydayForecastHow")
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// The wording the card and its page share.
enum PaydayForecastText {
    /// Range ends are rounded to this (£10): pence would suggest a precision the forecast hasn't got.
    static let roundingMinor = 1_000

    static func rounded(_ minor: Int) -> Int {
        Int((Double(minor) / Double(roundingMinor)).rounded()) * roundingMinor
    }

    /// "£1,234.56".
    static func money(_ minor: Int, _ currency: String) -> String {
        MoneyFormatting.string(minorUnits: minor, currencyCode: currency)
    }

    /// "£420", rounded to £10.
    static func roughMoney(_ minor: Int, _ currency: String) -> String {
        let value = Decimal(rounded(minor)) / 100
        return value.formatted(.currency(code: currency).precision(.fractionLength(0)).locale(Locale(identifier: "en_GB")))
    }

    /// "£420 to £610", or one figure when both ends round the same.
    static func range(low: Int, high: Int, currency: String) -> String {
        let low = roughMoney(low, currency)
        let high = roughMoney(high, currency)
        return low == high ? low : String(localized: "\(low) to \(high)")
    }

    static func leftRange(_ forecast: PaydayForecast) -> String {
        range(low: forecast.lowMinor, high: forecast.highMinor, currency: forecast.currency)
    }

    static func spendRange(_ forecast: PaydayForecast) -> String {
        range(low: forecast.spendLowMinor, high: forecast.spendHighMinor, currency: forecast.currency)
    }

    /// "Pay expected Thu 25 Dec, in 13 days".
    static func paydayLine(_ forecast: PaydayForecast) -> String {
        let date = forecast.payday.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return forecast.days == 1
            ? String(localized: "Pay expected \(date), tomorrow")
            : String(localized: "Pay expected \(date), in \(forecast.days) days")
    }

    /// "Usual for 13 days".
    static func daysLine(_ days: Int) -> String {
        days == 1 ? String(localized: "Usual for 1 day") : String(localized: "Usual for \(days) days")
    }

    static func paymentsCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 due before payday") : String(localized: "\(count) due before payday")
    }

    /// What the range means in a sentence.
    static func outlookLine(_ forecast: PaydayForecast) -> String {
        let likely = roughMoney(forecast.likelyMinor, forecast.currency)
        switch forecast.outlook {
        case .comfortable:
            return String(localized: "Most likely about \(likely) left when pay comes in.")
        case .tight:
            return String(localized: "Most likely about \(likely) left, but a dearer stretch could take you below zero.")
        case .short:
            return String(localized: "At your usual spending you'd be about \(roughMoney(-forecast.likelyMinor, forecast.currency)) short before pay comes in.")
        }
    }

    static func outlookColor(_ forecast: PaydayForecast) -> Color {
        switch forecast.outlook {
        case .comfortable: Design.Palette.textSecondary
        case .tight: Design.Palette.warning
        case .short: Design.Palette.negative
        }
    }
}
