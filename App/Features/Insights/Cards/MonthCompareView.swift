import SharedModels
import SwiftUI

/// "Compare two months", from the Categories page: pick two months and see each category side by
/// side with the difference, biggest change first. Counted as everywhere else in Insights.
struct MonthCompareView: View {
    let repository: TransactionRepository

    @State private var months: [Date] = []
    @State private var first: Date?
    @State private var second: Date?
    @State private var rows: [MonthCompareRow] = []

    var body: some View {
        List {
            Section {
                Picker("From", selection: $first) {
                    ForEach(months, id: \.self) { Text(Self.monthName($0)).tag(Optional($0)) }
                }
                .accessibilityIdentifier("compareFirstMonth")
                Picker("To", selection: $second) {
                    ForEach(months, id: \.self) { Text(Self.monthName($0)).tag(Optional($0)) }
                }
                .accessibilityIdentifier("compareSecondMonth")
            } footer: {
                if second.map({ SpendingInsights.month(containing: $0).contains(Date()) }) == true
                    || first.map({ SpendingInsights.month(containing: $0).contains(Date()) }) == true {
                    Text("This month isn't over yet, so it has fewer days of spending.")
                }
            }

            if let first, let second {
                if rows.isEmpty {
                    Text("No spending in either month.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("compareEmpty")
                } else {
                    Section {
                        ForEach(rows) { row in
                            MonthCompareRowView(row: row, first: first, second: second)
                        }
                    } header: {
                        Text("By category")
                    }
                    Section {
                        let totals = MonthCompare.totals(rows)
                        MonthCompareRowView(totalFirstMinor: totals.firstMinor, totalSecondMinor: totals.secondMinor,
                                            first: first, second: second)
                    }
                }
            }
        }
        .navigationTitle("Compare months")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard months.isEmpty else { return }
            months = MonthCompare.months(earliest: repository.earliestTransactionDate(), now: Date())
            second = months.first
            first = months.count > 1 ? months[1] : months.first
            reload()
        }
        .onChange(of: first) { reload() }
        .onChange(of: second) { reload() }
    }

    private func reload() {
        guard let first, let second else { return }
        rows = MonthCompare.rows(first: transactions(in: first), second: transactions(in: second))
    }

    private func transactions(in month: Date) -> [BankTransaction] {
        let interval = SpendingInsights.month(containing: month)
        return repository.transactions(from: interval.start, to: interval.end)
    }

    static func monthName(_ month: Date) -> String {
        month.formatted(.dateTime.month(.wide).year())
    }

    static func monthShort(_ month: Date) -> String {
        month.formatted(.dateTime.month(.abbreviated))
    }
}

/// One category (or, with no row, the total): both months' amounts and the difference.
private struct MonthCompareRowView: View {
    let title: String
    let symbolName: String?
    let firstMinor: Int
    let secondMinor: Int
    let first: Date
    let second: Date

    init(row: MonthCompareRow, first: Date, second: Date) {
        title = row.category.displayName
        symbolName = row.category.symbolName
        firstMinor = row.firstMinor
        secondMinor = row.secondMinor
        self.first = first
        self.second = second
    }

    init(totalFirstMinor: Int, totalSecondMinor: Int, first: Date, second: Date) {
        title = String(localized: "Total")
        symbolName = nil
        firstMinor = totalFirstMinor
        secondMinor = totalSecondMinor
        self.first = first
        self.second = second
    }

    private var change: Int { secondMinor - firstMinor }

    private var changeText: String {
        if change == 0 { return String(localized: "No change") }
        let amount = MoneyFormatting.string(minorUnits: abs(change))
        return change > 0 ? String(localized: "\(amount) more") : String(localized: "\(amount) less")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            AdaptiveFigureStack {
                if let symbolName {
                    Label(title, systemImage: symbolName)
                } else {
                    Text(title).font(.headline)
                }
            } trailing: {
                Text(changeText)
                    .monospacedDigit()
                    .foregroundStyle(change > 0 ? Design.Palette.negative : (change < 0 ? Design.Palette.positive : Design.Palette.textSecondary))
            }
            Text("\(MonthCompareView.monthShort(first)) \(MoneyFormatting.string(minorUnits: firstMinor)) · \(MonthCompareView.monthShort(second)) \(MoneyFormatting.string(minorUnits: secondMinor))")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Design.Palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(String(localized: "\(MonthCompareView.monthName(first)) \(MoneyFormatting.string(minorUnits: firstMinor)), \(MonthCompareView.monthName(second)) \(MoneyFormatting.string(minorUnits: secondMinor)), \(changeText)"))
        .accessibilityIdentifier("compareRow")
    }
}
