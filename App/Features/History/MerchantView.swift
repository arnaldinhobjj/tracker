import Charts
import Observation
import SharedModels
import SwiftUI

/// How much you spend with one merchant: this month, the last 12 months, a month by month chart
/// and the latest transactions. Opened from a transaction.
@MainActor
@Observable
final class MerchantModel {
    struct Month: Identifiable, Equatable {
        var start: Date
        var amountMinor: Int
        var id: Date { start }
    }

    let merchant: String
    /// Oldest first, ending with this month.
    private(set) var months: [Month] = []
    private(set) var thisMonthMinor = 0
    private(set) var last12MonthsMinor = 0
    /// Average of the finished months since the first payment (nil before a month has finished).
    private(set) var monthlyAverageMinor: Int?
    /// Payments counted in spending over the last 12 months.
    private(set) var paymentCount = 0
    private(set) var recent: [BankTransaction] = []

    static let monthCount = 12
    static let recentCount = 20

    private let repository: TransactionRepository
    private let calendar: Calendar
    private let now: () -> Date

    init(merchant: String, repository: TransactionRepository, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.merchant = merchant
        self.repository = repository
        self.calendar = calendar
        self.now = now
        reload()
    }

    func reload() {
        let current = SpendingInsights.month(containing: now(), calendar: calendar)
        var intervals = [current]
        while intervals.count < Self.monthCount {
            intervals.insert(SpendingInsights.previousMonth(before: intervals[0], calendar: calendar), at: 0)
        }
        let transactions = repository.transactions(merchant: merchant, since: intervals[0].start)
        // Signed, so a refund in a later month takes off the earlier purchase in the totals.
        let net = intervals.map { interval in
            SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= interval.start && $0.timestamp < interval.end })
        }
        months = zip(intervals, net).map { Month(start: $0.start, amountMinor: max(0, $1)) }
        thisMonthMinor = max(0, net.last ?? 0)
        last12MonthsMinor = max(0, net.reduce(0, +))
        paymentCount = transactions.filter(SpendingCalculator.isSpend).count

        // Months before the first payment aren't "spent nothing" with this merchant.
        if let first = transactions.map(\.timestamp).min() {
            let firstMonth = SpendingInsights.month(containing: first, calendar: calendar).start
            let finished = zip(intervals, net).dropLast().filter { $0.0.start >= firstMonth }.map(\.1)
            monthlyAverageMinor = finished.isEmpty ? nil : max(0, finished.reduce(0, +)) / finished.count
        } else {
            monthlyAverageMinor = nil
        }
        recent = Array(transactions.prefix(Self.recentCount))
    }
}

struct MerchantView: View {
    @State var model: MerchantModel

    var body: some View {
        List {
            Section {
                LabeledContent("This month") {
                    Text(MoneyFormatting.string(minorUnits: model.thisMonthMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("merchantThisMonth")
                LabeledContent("Last 12 months") {
                    Text(MoneyFormatting.string(minorUnits: model.last12MonthsMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("merchantLast12Months")
                if let average = model.monthlyAverageMinor {
                    LabeledContent("Monthly average") {
                        Text(MoneyFormatting.string(minorUnits: average)).monospacedDigit()
                    }
                }
                LabeledContent("Payments in 12 months") {
                    Text(model.paymentCount, format: .number)
                }
            }

            if model.last12MonthsMinor > 0 {
                Section("By month") {
                    Chart(model.months) { month in
                        BarMark(x: .value("Month", month.start, unit: .month),
                                y: .value("Spent", Double(month.amountMinor) / 100))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month, count: 3)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated))
                        }
                    }
                    .frame(height: 160)
                    .accessibilityLabel("Spending with \(model.merchant) by month")
                }
            }

            Section("Recent") {
                if model.recent.isEmpty {
                    Text("No transactions in the last 12 months.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.recent) { transaction in
                        TransactionRow(transaction: transaction)
                            .accessibilityIdentifier("merchantTransaction")
                    }
                }
            }
        }
        .navigationTitle(model.merchant)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.reload() }
    }
}
