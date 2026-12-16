import Charts
import SharedModels
import SwiftUI

/// Works out the last 12 months of money in and out: fetched here (the store lives on the main
/// actor), added up off the main thread. Not tied to the month the Insights picker shows.
@MainActor
@Observable
final class CashFlowModel {
    private(set) var flow = CashFlow.empty
    private let repository: TransactionRepository
    private let now: () -> Date
    private let calendar: Calendar

    init(repository: TransactionRepository, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.repository = repository
        self.now = now
        self.calendar = calendar
    }

    /// Changes whenever a transaction is added, edited or removed: the card reloads on it.
    var dataVersion: String {
        "\(repository.countOlder(than: .distantFuture))-\(repository.latestUpdate()?.timeIntervalSince1970 ?? 0)"
    }

    func reload() async {
        let current = now()
        let calendar = calendar
        let start = CashFlowCalculator.windowStart(now: current, calendar: calendar)
        let end = calendar.dateInterval(of: .month, for: current)?.end ?? current
        let transactions = repository.transactions(from: start, to: end)
        let earliest = repository.earliestTransactionDate()
        flow = await Task.detached(priority: .userInitiated) {
            CashFlowCalculator.cashFlow(transactions: transactions, earliest: earliest, now: current, calendar: calendar)
        }.value
    }
}

/// The Cash flow card: what came in, what went out and what was left over the last 12 months,
/// as bars, with the monthly average. "See all" opens every month. Transfers between your own
/// accounts are left out (as everywhere in DayLedger), and refunds are taken off spending.
struct CashFlowCard: View {
    @State private var model: CashFlowModel

    init(repository: TransactionRepository) {
        _model = State(initialValue: CashFlowModel(repository: repository))
    }

    var body: some View {
        Group {
            if model.flow.hasActivity {
                card(model.flow)
            }
        }
        .task(id: model.dataVersion) { await model.reload() }
    }

    private func card(_ flow: CashFlow) -> some View {
        DesignCard {
            SectionHeader(verbatim: String(localized: "Cash flow"), subtitle: CashFlowText.periodLine(flow)) {
                NavigationLink {
                    CashFlowView(flow: flow)
                } label: {
                    Text("See all")
                }
                // Borderless, so a tap elsewhere on the row doesn't open the page.
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("See all: Cash flow"))
                .accessibilityIdentifier("seeAll.cashFlow")
            }

            CashFlowChart(flow: flow, height: 140)

            if let left = flow.averageLeftMinor {
                CardFigureRow(title: CashFlowText.leftTitle(left, perMonth: true),
                              value: CashFlowText.money(abs(left)),
                              detail: CashFlowText.averageDetail(flow))
                    .accessibilityIdentifier("cashFlowAverage")
            }
            if let last = flow.lastFinishedMonth {
                CardFigureRow(title: CashFlowText.monthName(last.month),
                              value: CashFlowText.signedMoney(last.leftMinor),
                              detail: CashFlowText.inOutLine(last))
            }
            if let current = flow.currentMonth {
                CardFigureRow(title: String(localized: "This month so far"),
                              value: CashFlowText.signedMoney(current.leftMinor),
                              detail: CashFlowText.inOutLine(current))
                    .accessibilityIdentifier("cashFlowThisMonth")
            }
        }
        // VoiceOver can move between cards as containers, each named after its heading.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Cash flow"))
        .accessibilityIdentifier("cashFlowCard")
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// Every month of the last 12: money in, money out and what was left, with the averages.
struct CashFlowView: View {
    let flow: CashFlow

    var body: some View {
        List {
            Section {
                CashFlowChart(flow: flow, height: 200)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            } footer: {
                Text("Money in is income such as pay and benefits. Money out is spending, with refunds taken off. Transfers between your own accounts and payments left out of spending aren't counted.")
            }

            if let averageIn = flow.averageInMinor, let averageOut = flow.averageOutMinor, let left = flow.averageLeftMinor {
                Section {
                    LabeledContent("Money in") {
                        Text(verbatim: CashFlowText.money(averageIn)).monospacedDigit()
                    }
                    LabeledContent("Money out") {
                        Text(verbatim: CashFlowText.money(averageOut)).monospacedDigit()
                    }
                    LabeledContent {
                        Text(verbatim: CashFlowText.money(abs(left))).monospacedDigit()
                            .foregroundStyle(left < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                    } label: {
                        Text(verbatim: CashFlowText.leftTitle(left, perMonth: false))
                    }
                    .accessibilityIdentifier("cashFlowAverageLeft")
                } header: {
                    Text("Average month")
                } footer: {
                    Text(verbatim: CashFlowText.averageDetail(flow))
                }
            }

            Section("By month") {
                ForEach(flow.months.reversed()) { month in
                    VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                        AdaptiveFigureStack {
                            Text(verbatim: month.isUnderWay ? String(localized: "\(CashFlowText.monthName(month.month)) so far")
                                                            : CashFlowText.monthName(month.month))
                                .foregroundStyle(Design.Palette.textPrimary)
                        } trailing: {
                            Text(verbatim: CashFlowText.signedMoney(month.leftMinor))
                                .monospacedDigit()
                                .foregroundStyle(month.leftMinor < 0 ? Design.Palette.negative : Design.Palette.textPrimary)
                        }
                        Text(verbatim: CashFlowText.inOutLine(month))
                            .font(.footnote)
                            .foregroundStyle(Design.Palette.textSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: CashFlowText.monthName(month.month)))
                    .accessibilityValue(Text(verbatim: "\(CashFlowText.leftTitle(month.leftMinor, perMonth: false)) \(CashFlowText.money(abs(month.leftMinor))). \(CashFlowText.inOutLine(month))"))
                    .accessibilityIdentifier("cashFlowMonth")
                }
            }
        }
        .navigationTitle("Cash flow")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Money in and money out side by side for each month, with what was left as a line of dots.
struct CashFlowChart: View {
    let flow: CashFlow
    let height: CGFloat

    private struct Bar: Identifiable {
        let month: Date
        let kind: String
        let minor: Int
        var id: String { "\(month.timeIntervalSince1970)-\(kind)" }
    }

    private var bars: [Bar] {
        flow.months.flatMap { month in
            [Bar(month: month.month, kind: String(localized: "Money in"), minor: month.inMinor),
             Bar(month: month.month, kind: String(localized: "Money out"), minor: max(0, month.outMinor))]
        }
    }

    var body: some View {
        Chart {
            ForEach(bars) { bar in
                BarMark(
                    x: .value("Month", bar.month, unit: .month),
                    y: .value("Amount", Double(bar.minor) / 100)
                )
                .foregroundStyle(by: .value("Kind", bar.kind))
                .position(by: .value("Kind", bar.kind))
                .accessibilityLabel(Text(verbatim: "\(CashFlowText.monthName(bar.month)), \(bar.kind)"))
                .accessibilityValue(Text(verbatim: CashFlowText.money(bar.minor)))
            }
            if let average = flow.averageOutMinor {
                RuleMark(y: .value("Average out", Double(average) / 100))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Average money out"))
                    .accessibilityValue(Text(verbatim: CashFlowText.money(average)))
            }
        }
        .chartForegroundStyleScale([
            String(localized: "Money in"): Design.Palette.positive,
            String(localized: "Money out"): Design.Palette.accent,
        ])
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: flow.months.count > 6 ? 2 : 1)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(verbatim: CashFlowText.money(Int(pounds * 100)))
                    }
                }
            }
        }
        .chartHeight(height)
        .padding(.vertical, 8)
        .accessibilityChartDescriptor(audioGraph)
        .accessibilityIdentifier("cashFlowChart")
    }

    /// What was left each month, read by VoiceOver's Audio Graph, with the averages.
    private var audioGraph: ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Left each month over the last 12 months"),
            categoryTitle: String(localized: "Month"),
            valueTitle: String(localized: "Left"),
            points: flow.months.map { .init(label: CashFlowText.monthName($0.month), amountMinor: $0.leftMinor) },
            note: flow.averageInMinor.flatMap { averageIn in
                flow.averageOutMinor.map { averageOut in
                    String(localized: "On average \(CashFlowText.money(averageIn)) came in and \(CashFlowText.money(averageOut)) went out a month.")
                }
            })
    }
}

/// The wording the card and its page share.
enum CashFlowText {
    static func money(_ minor: Int) -> String {
        MoneyFormatting.string(minorUnits: minor)
    }

    /// "+£120.00" or "−£45.00".
    static func signedMoney(_ minor: Int) -> String {
        minor < 0 ? "−" + money(-minor) : "+" + money(minor)
    }

    /// "March 2026".
    static func monthName(_ month: Date) -> String {
        month.formatted(.dateTime.month(.wide).year())
    }

    /// "Left over a month, on average" or "Short a month, on average".
    static func leftTitle(_ minor: Int, perMonth: Bool) -> String {
        if perMonth {
            return minor < 0 ? String(localized: "Short a month, on average") : String(localized: "Left a month, on average")
        }
        return minor < 0 ? String(localized: "Short") : String(localized: "Left over")
    }

    /// "In £2,100.00 · Out £1,850.00".
    static func inOutLine(_ month: CashFlowMonth) -> String {
        String(localized: "In \(money(month.inMinor)) · Out \(money(month.outMinor))")
    }

    /// "Over 11 finished months, 2 of them short".
    static func averageDetail(_ flow: CashFlow) -> String {
        let count = flow.finishedMonths.count
        let months = count == 1 ? String(localized: "Over 1 finished month") : String(localized: "Over \(count) finished months")
        switch flow.monthsShort {
        case 0: return months
        case 1: return String(localized: "\(months), 1 of them short")
        default: return String(localized: "\(months), \(flow.monthsShort) of them short")
        }
    }

    /// "Last 12 months", or fewer while DayLedger's history is short.
    static func periodLine(_ flow: CashFlow) -> String {
        flow.months.count >= CashFlowCalculator.months ? String(localized: "Last 12 months")
                                                       : String(localized: "Since \(monthName(flow.months.first?.month ?? Date()))")
    }
}
