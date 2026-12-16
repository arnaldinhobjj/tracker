import SharedModels
import SwiftUI

/// The Until payday card: first what is counted (the balances, plus income and minus bills due
/// before payday), then what usual everyday spending would leave at that pace. "How it's worked out" opens the full explanation. Shown only
/// while there are balances and a payday DayLedger can expect; worked out on this iPhone.
struct PaydayForecastCard: View {
    let forecast: PaydayForecast
    let showDetails: () -> Void
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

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
                Text(verbatim: PaydayForecastText.money(forecast.knownMinor, forecast.currency))
                    .discreetAmount()
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(forecast.knownMinor < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                Text("Left after the bills and income due before payday")
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Left after bills"))
            .accessibilityValue(Text(verbatim: DiscreetAmounts.spokenAmount(
                PaydayForecastText.money(forecast.knownMinor, forecast.currency), hidden: hidesAmounts)))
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

            DiscreetText(PaydayForecastText.paceLine(forecast))
                .font(.subheadline)
                .foregroundStyle(PaydayForecastText.outlookColor(forecast))
                .accessibilityIdentifier("paydayForecastPace")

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

/// Today's line for the forecast: what's left after the bills due, the usual pace and when pay is due. A tap opens the
/// page that explains it.
struct PaydayForecastTodayRow: View {
    let forecast: PaydayForecast
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        NavigationLink {
            PaydayForecastView(forecast: forecast)
        } label: {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Until payday", systemImage: "calendar.badge.clock")
                        .foregroundStyle(Design.Palette.textPrimary)
                    Spacer(minLength: Design.Spacing.sm)
                    Text(verbatim: PaydayForecastText.money(forecast.knownMinor, forecast.currency))
                        .discreetAmount()
                        .monospacedDigit()
                        .fontWeight(.semibold)
                        .foregroundStyle(forecast.knownMinor < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                }
                // The amounts go in already masked while hidden, so no currency format can slip by.
                DiscreetText(String(localized: "After bills due. About \(DiscreetAmounts.amount(PaydayForecastText.money(forecast.perDayMinor, forecast.currency), hidden: hidesAmounts)) a day leaves about \(DiscreetAmounts.amount(PaydayForecastText.roughMoney(forecast.likelyMinor, forecast.currency), hidden: hidesAmounts))."))
                    .font(.footnote)
                    .foregroundStyle(PaydayForecastText.outlookColor(forecast))
                Text(verbatim: PaydayForecastText.paydayLine(forecast))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Until payday"))
        .accessibilityValue(Text(verbatim: DiscreetAmounts.spokenLine("\(PaydayForecastText.money(forecast.knownMinor, forecast.currency)) after bills due. \(PaydayForecastText.paceLine(forecast)) \(PaydayForecastText.paydayLine(forecast))", hidden: hidesAmounts)))
        .accessibilityIdentifier("todayPaydayForecast")
    }
}

/// The wording the card and its page share.
enum PaydayForecastText {
    /// Estimates are rounded to this (£10): pence would suggest a precision they haven't got.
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

    /// "Pay expected Thu 25 Dec, in 13 days".
    static func paydayLine(_ forecast: PaydayForecast) -> String {
        let date = forecast.payday.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return forecast.days == 1
            ? String(localized: "Pay expected \(date), tomorrow")
            : String(localized: "Pay expected \(date), in \(forecast.days) days")
    }

    static func paymentsCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 due before payday") : String(localized: "\(count) due before payday")
    }

    /// "You usually spend about £40 a day. At that pace, about £600 is left on payday."
    static func paceLine(_ forecast: PaydayForecast) -> String {
        let perDay = money(forecast.perDayMinor, forecast.currency)
        let left = forecast.likelyMinor
        return left >= 0
            ? String(localized: "You usually spend about \(perDay) a day on everyday things. At that pace, about \(roughMoney(left, forecast.currency)) is left on payday.")
            : String(localized: "You usually spend about \(perDay) a day on everyday things. At that pace, you'd be about \(roughMoney(-left, forecast.currency)) short before payday.")
    }

    /// Red when usual spending would run out before payday.
    static func outlookColor(_ forecast: PaydayForecast) -> Color {
        forecast.likelyMinor < 0 ? Design.Palette.negative : Design.Palette.textSecondary
    }
}
