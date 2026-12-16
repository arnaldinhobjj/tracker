import Charts
import SharedModels
import SwiftUI

/// The Balances card: what the connected accounts hold, minus what is owed on cards, how that
/// moved over the last 90 days, and the first few accounts. Shown only while a bank that reports
/// balances is connected. The figures stay on this iPhone.
struct BalancesCard: View {
    let service: AccountBalanceService

    /// Accounts listed on the card; the rest are counted in a line under them.
    static let shownAccounts = 4
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        let summary = service.summary
        DesignCard {
            SectionHeader(verbatim: String(localized: "Balances"), subtitle: subtitle(summary))

            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(money(summary.totalMinor, summary.currency))
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(changeLine(summary))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
                    .accessibilityIdentifier("balancesChange")
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Total balance"))
            .accessibilityValue(Text(verbatim: DiscreetAmounts.spoken(String(localized: "\(money(summary.totalMinor, summary.currency)). \(changeLine(summary))"))))
            .accessibilityIdentifier("balancesTotal")

            if summary.trend.count >= 2 {
                trendChart(summary)
            }

            ForEach(summary.balances.prefix(Self.shownAccounts)) { balance in
                CardFigureRow(title: balance.name, value: money(balance.netMinor, balance.currency), detail: detail(balance))
                    .accessibilityIdentifier("balanceRow")
            }
            let hidden = summary.balances.count - Self.shownAccounts
            if hidden > 0 {
                CardMoreLine(text: hidden == 1 ? String(localized: "1 more account")
                                               : String(localized: "\(hidden) more accounts"))
            }
            if summary.otherCurrencyCount > 0 {
                CardMoreLine(text: summary.otherCurrencyCount == 1
                    ? String(localized: "1 account in another currency isn't in the total.")
                    : String(localized: "\(summary.otherCurrencyCount) accounts in other currencies aren't in the total."))
            }
        }
        // VoiceOver can move between cards as containers, each named after its heading.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Balances"))
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        // A bank disconnected since the last sync leaves the card straight away.
        .onAppear { service.reload() }
    }

    private func trendChart(_ summary: BalancesSummary) -> some View {
        Chart(summary.trend) { point in
            LineMark(x: .value("Day", point.day, unit: .day), y: .value("Total", Double(point.totalMinor) / 100))
                .interpolationMethod(.monotone)
                .foregroundStyle(Design.Palette.accent)
                .accessibilityLabel(Text(point.day.formatted(.dateTime.day().month(.abbreviated))))
                .accessibilityValue(Text(verbatim: DiscreetAmounts.spokenAmount(money(point.totalMinor, summary.currency), hidden: hidesAmounts)))
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    // No scale while amounts are hidden: it would give the balance away.
                    if !hidesAmounts, let pounds = value.as(Double.self) {
                        Text(money(Int(pounds * 100), summary.currency))
                    }
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartHeight(120)
        .accessibilityChartDescriptor(audioGraph(summary))
        .accessibilityIdentifier("balancesChart")
    }

    /// The balance over the last 90 days, read by VoiceOver's Audio Graph, with the change.
    private func audioGraph(_ summary: BalancesSummary) -> ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Total balance over time"),
            categoryTitle: String(localized: "Day"),
            valueTitle: String(localized: "Total balance"),
            points: summary.trend.map {
                .init(label: $0.day.formatted(.dateTime.day().month(.wide)), amountMinor: $0.totalMinor)
            },
            currencyCode: summary.currency,
            isContinuous: true,
            note: changeLine(summary))
    }

    /// "Accounts minus cards, updated 10:42".
    private func subtitle(_ summary: BalancesSummary) -> String {
        guard let updated = summary.updatedAt else { return String(localized: "Accounts minus what's owed on cards") }
        let when = Calendar.current.isDateInToday(updated)
            ? updated.formatted(date: .omitted, time: .shortened)
            : updated.formatted(.dateTime.day().month(.abbreviated))
        return String(localized: "Accounts minus what's owed on cards, updated \(when)")
    }

    /// "Up £120.00 over 90 days", or what to expect while the history is short.
    private func changeLine(_ summary: BalancesSummary) -> String {
        guard let change = summary.changeMinor, let first = summary.trend.first else {
            return String(localized: "The trend builds up as DayLedger checks your balances each day.")
        }
        let days = max(1, Calendar.current.dateComponents([.day], from: first.day, to: Calendar.current.startOfDay(for: Date())).day ?? 1)
        let amount = money(abs(change), summary.currency)
        if change == 0 { return String(localized: "No change over \(days) days") }
        return change > 0 ? String(localized: "Up \(amount) over \(days) days")
                          : String(localized: "Down \(amount) over \(days) days")
    }

    private func detail(_ balance: AccountBalance) -> String {
        switch balance.kind {
        case .account: balance.providerName
        case .card: String(localized: "\(balance.providerName), card")
        }
    }

    /// An amount, or "••••" while amounts are hidden.
    private func money(_ minor: Int, _ currency: String) -> String {
        DiscreetAmounts.money(minorUnits: minor, currencyCode: currency, hidden: hidesAmounts)
    }
}
