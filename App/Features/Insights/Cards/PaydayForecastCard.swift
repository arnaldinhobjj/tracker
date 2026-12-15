import SharedModels
import SwiftUI

/// The Until payday card: what will most likely be left when pay next comes in, as a range, with
/// the three figures it comes from. "How it's worked out" opens the full explanation. Shown only
/// while there are balances and a payday DayLedger can expect; worked out on this iPhone.
struct PaydayForecastCard: View {
    let forecast: PaydayForecast
    let showDetails: () -> Void

    /// The forecast for the Insights tab, or nil when there's nothing to go on (no balances, no
    /// payday DayLedger can expect, or too little history). Today and the widget show the same one.
    @MainActor
    static func forecast(model: InsightsViewModel, environment: AppEnvironment) -> PaydayForecast? {
        PaydayForecastService.current?.forecast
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
                          value: PaydayForecastText.money(forecast.startMinor - forecast.pendingNotInBalanceMinor, forecast.currency),
                          detail: forecast.pendingNotInBalanceMinor > 0 ? String(localized: "After pending payments") : nil)
            if !forecast.income.isEmpty {
                CardFigureRow(title: String(localized: "Money coming in"),
                              value: "+" + PaydayForecastText.money(forecast.incomeMinor, forecast.currency),
                              detail: PaydayForecastText.paymentsCount(forecast.income.count))
            }
            if !forecast.payments.isEmpty {
                CardFigureRow(title: String(localized: "Regular payments"),
                              value: PaydayForecastText.money(-forecast.paymentsMinor, forecast.currency),
                              detail: PaydayForecastText.paymentsCount(forecast.payments.count))
            }
            CardFigureRow(title: String(localized: "Everyday spending"),
                          value: PaydayForecastText.spendRange(forecast),
                          detail: PaydayForecastText.spendDetail(forecast))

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

/// Today's line for the forecast: the range left on payday and when pay is due. A tap opens the
/// page that explains it.
struct PaydayForecastTodayRow: View {
    let forecast: PaydayForecast

    var body: some View {
        NavigationLink {
            PaydayForecastView(forecast: forecast)
        } label: {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Until payday", systemImage: "calendar.badge.clock")
                        .foregroundStyle(Design.Palette.textPrimary)
                    Spacer(minLength: Design.Spacing.sm)
                    Text(verbatim: PaydayForecastText.leftRange(forecast))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                        .foregroundStyle(forecast.outlook == .comfortable
                                         ? Design.Palette.textPrimary : PaydayForecastText.outlookColor(forecast))
                }
                Text(verbatim: PaydayForecastText.paydayLine(forecast))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Left on payday"))
        .accessibilityValue(Text(verbatim: "\(PaydayForecastText.leftRange(forecast)). \(PaydayForecastText.paydayLine(forecast)). \(PaydayForecastText.outlookLine(forecast))"))
        .accessibilityIdentifier("todayPaydayForecast")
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

    /// Everyday spending still to come before payday.
    static func spendRange(_ forecast: PaydayForecast) -> String {
        range(low: forecast.toSpendLowMinor, high: forecast.toSpendHighMinor, currency: forecast.currency)
    }

    /// What a usual stretch of that many days costs, before today's spending is taken off.
    static func usualSpendRange(_ forecast: PaydayForecast) -> String {
        range(low: forecast.spendLowMinor, high: forecast.spendHighMinor, currency: forecast.currency)
    }

    /// "Usual for 13 days" or, once something was spent today, "Usual for 13 days, less today's £12".
    static func spendDetail(_ forecast: PaydayForecast) -> String {
        guard forecast.spentTodayMinor > 0 else { return daysLine(forecast.days) }
        let today = money(forecast.spentTodayMinor, forecast.currency)
        return forecast.days == 1 ? String(localized: "Usual for 1 day, less today's \(today)")
                                  : String(localized: "Usual for \(forecast.days) days, less today's \(today)")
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
