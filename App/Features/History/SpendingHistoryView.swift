import Charts
import Observation
import SharedModels
import SwiftUI

/// How much you spend with one merchant (opened from a transaction) or in one category (opened
/// from Insights): this month, the last 12 months, a month-by-month chart and the latest
/// transactions, plus the top merchants for a category.
@MainActor
@Observable
final class SpendingHistoryModel {
    enum Scope: Hashable {
        case merchant(String)
        case category(SpendCategory)
    }

    struct Month: Identifiable, Equatable {
        var start: Date
        var amountMinor: Int
        var id: Date { start }
    }

    struct MerchantTotal: Identifiable, Equatable {
        var merchant: String
        var amountMinor: Int
        var id: String { merchant }
    }

    let scope: Scope
    /// Oldest first, ending with this month.
    private(set) var months: [Month] = []
    private(set) var thisMonthMinor = 0
    private(set) var last12MonthsMinor = 0
    /// Average of the finished months since the first payment (nil before a month has finished).
    private(set) var monthlyAverageMinor: Int?
    /// Payments counted in spending over the last 12 months.
    private(set) var paymentCount = 0
    private(set) var recent: [BankTransaction] = []
    /// For a category: where the money went over the 12 months, biggest first.
    private(set) var topMerchants: [MerchantTotal] = []
    /// Average and largest payment over the 12 months.
    private(set) var paymentStats: PaymentStats?
    /// For a category: its share of all spending over the 12 months.
    private(set) var shareOfAllSpending: Double?
    /// For a merchant: the first payment DayLedger has.
    private(set) var firstPayment: Date?
    /// For a merchant: average days between payments over the 12 months.
    private(set) var daysBetweenPayments: Int?
    /// For a merchant: this calendar year so far, and last year to the same day.
    private(set) var yearSoFar: YearSoFar?
    /// For a category: the same days of the same month last year (nil when DayLedger's history
    /// doesn't cover that month).
    private(set) var sameMonthLastYearMinor: Int?
    /// For a merchant: the weekday most payments fall on (1 is Sunday), when there's a clear one.
    private(set) var usualWeekday: Int?
    /// The smallest single payment in the 12 months, when it's less than the largest.
    private(set) var smallestPayment: BankTransaction?
    /// For a category: the merchant paid most often in the 12 months (at least twice).
    private(set) var mostFrequentMerchant: MerchantSpend?
    /// For a category: the largest single purchase in the 12 months.
    private(set) var biggestPurchase: BankTransaction?
    /// For a category: how many different merchants were paid in the 12 months.
    private(set) var merchantCount: Int?
    /// A merchant's share of its category over the 12 months (the category of its latest payment).
    private(set) var categoryShare: CategoryShare?
    /// For a category: how many of the 12 months (those DayLedger knows about) had spending in it.
    private(set) var monthsWithSpending: MonthsWithSpending?
    /// For a merchant: the most days between two payments in the 12 months.
    private(set) var longestGapDays: Int?
    /// For a category: purchases in it this month.
    private(set) var purchasesThisMonth: Int?
    /// For a merchant: its first payment DayLedger has against the latest, when they differ.
    private(set) var firstAndLatest: FirstAndLatestPayment?
    /// For a merchant: days since its latest payment.
    private(set) var daysSinceLastPayment: Int?
    /// For a merchant: the part of the day most payments fall in, when there's a clear one.
    private(set) var usualTimeOfDay: TimeOfDaySpend.Part?
    /// Net spending per purchase this month.
    private(set) var averagePurchaseThisMonthMinor: Int?
    /// Refunds over the 12 months (nil without any).
    private(set) var refunds: Refunds?
    /// For a merchant: its share of all spending this month, as a whole percentage.
    private(set) var shareOfThisMonthPercent: Int?

    /// For a category: its top merchant's share of the 12 months, as a whole percentage.
    var topMerchantSharePercent: Int? {
        guard case .category = scope, topMerchants.count > 1, let top = topMerchants.first else { return nil }
        return SpendingInsights.sharePercent(top.amountMinor, of: last12MonthsMinor)
    }

    struct CategoryShare: Equatable {
        var category: SpendCategory
        var percent: Int
    }

    /// The month of the 12 with the most spending (needs two months with spending to compare).
    var highestMonth: Month? {
        SpendingInsights.highestMonth(months.map { MonthlySpend(month: $0.start, amountMinor: $0.amountMinor) })
            .map { Month(start: $0.month, amountMinor: $0.amountMinor) }
    }

    /// The finished month of the 12 with the least spending (needs two months with spending, and
    /// different amounts).
    var lowestMonth: Month? {
        SpendingInsights.lowestMonth(months.map { MonthlySpend(month: $0.start, amountMinor: $0.amountMinor) },
                                     excluding: months.last?.start)
            .map { Month(start: $0.month, amountMinor: $0.amountMinor) }
    }

    /// This month against the monthly average (positive when more); nil without an average or
    /// within £1 of it.
    var thisMonthAgainstAverageMinor: Int? {
        guard let average = monthlyAverageMinor else { return nil }
        let difference = thisMonthMinor - average
        return abs(difference) < 100 ? nil : difference
    }

    static let monthCount = 12
    static let recentCount = 20
    static let topMerchantCount = 5

    private let repository: TransactionRepository
    private let calendar: Calendar
    private let now: () -> Date

    init(scope: Scope, repository: TransactionRepository, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.scope = scope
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
        let transactions: [BankTransaction]
        // Months before this are "unknown", not "spent nothing".
        let firstKnown: Date?
        switch scope {
        case .merchant(let merchant):
            transactions = repository.transactions(merchant: merchant, since: intervals[0].start)
            firstKnown = transactions.map(\.timestamp).min()
            let allTime = repository.transactions(merchant: merchant, since: .distantPast)
            firstPayment = allTime.filter(SpendingCalculator.isSpend).map(\.timestamp).min()
            firstAndLatest = SpendingInsights.firstAndLatestPayment(allTime)
            daysSinceLastPayment = allTime.filter(SpendingCalculator.isSpend).map(\.timestamp).max()
                .map { SpendingInsights.daysSince($0, now: now(), calendar: calendar) }
            purchasesThisMonth = SpendingInsights.purchaseCount(transactions.filter { $0.timestamp >= current.start && $0.timestamp < current.end })
            usualTimeOfDay = SpendingInsights.usualTimeOfDay(transactions, calendar: calendar)
            let thisYearStart = calendar.dateInterval(of: .year, for: now())?.start ?? current.start
            let lastYearStart = calendar.date(byAdding: .year, value: -1, to: thisYearStart) ?? thisYearStart
            yearSoFar = SpendingInsights.yearSoFar(thisYear: allTime.filter { $0.timestamp >= thisYearStart },
                                                   lastYear: allTime.filter { $0.timestamp >= lastYearStart && $0.timestamp < thisYearStart },
                                                   hasDataFromLastYear: repository.earliestTransactionDate().map { $0 < thisYearStart } ?? false,
                                                   now: now(), calendar: calendar)
            sameMonthLastYearMinor = nil
        case .category(let category):
            let all = repository.transactions(from: intervals[0].start, to: current.end)
            transactions = all.filter { $0.category == category }
            firstKnown = repository.earliestTransactionDate()
            yearSoFar = nil
            firstAndLatest = nil
            daysSinceLastPayment = transactions.filter(SpendingCalculator.isSpend).map(\.timestamp).max()
                .map { SpendingInsights.daysSince($0, now: now(), calendar: calendar) }
            purchasesThisMonth = SpendingInsights.purchaseCount(transactions.filter { $0.timestamp >= current.start && $0.timestamp < current.end })
            usualTimeOfDay = nil
            let daysSoFar = (calendar.dateComponents([.day], from: current.start, to: calendar.startOfDay(for: now())).day ?? 0) + 1
            if let start = calendar.date(byAdding: .year, value: -1, to: current.start) {
                let lastYear = SpendingInsights.month(containing: start, calendar: calendar)
                sameMonthLastYearMinor = SpendingInsights.sameMonthLastYearMinor(
                    repository.transactions(from: lastYear.start, to: lastYear.end).filter { $0.category == category },
                    month: current, firstDays: daysSoFar, earliest: firstKnown, calendar: calendar)
            } else {
                sameMonthLastYearMinor = nil
            }
            let allNet = SpendingCalculator.netSpendMinor(all)
            let categoryNet = SpendingCalculator.netSpendMinor(transactions)
            shareOfAllSpending = allNet > 0 && categoryNet > 0 ? Double(categoryNet) / Double(allNet) : nil
        }
        // Signed, so a refund in a later month takes off the earlier purchase in the totals.
        let net = intervals.map { interval in
            SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= interval.start && $0.timestamp < interval.end })
        }
        months = zip(intervals, net).map { Month(start: $0.start, amountMinor: max(0, $1)) }
        thisMonthMinor = max(0, net.last ?? 0)
        last12MonthsMinor = max(0, net.reduce(0, +))
        paymentCount = transactions.filter(SpendingCalculator.isSpend).count
        if case .merchant = scope,
           let category = transactions.filter(SpendingCalculator.isSpend).max(by: { $0.timestamp < $1.timestamp })?.category {
            let categoryNet = SpendingCalculator.netSpendMinor(repository.transactions(from: intervals[0].start, to: current.end)
                .filter { $0.category == category })
            categoryShare = SpendingInsights.sharePercent(last12MonthsMinor, of: categoryNet).map { CategoryShare(category: category, percent: $0) }
        } else {
            categoryShare = nil
        }
        if case .merchant = scope {
            shareOfThisMonthPercent = SpendingInsights.sharePercent(
                thisMonthMinor, of: SpendingCalculator.netSpendMinor(repository.transactions(from: current.start, to: current.end)))
        } else {
            shareOfThisMonthPercent = nil
        }
        paymentStats = SpendingCalculator.paymentStats(transactions)
        smallestPayment = SpendingInsights.smallestPurchase(transactions)
        averagePurchaseThisMonthMinor = SpendingInsights.averagePurchaseMinor(transactions.filter {
            $0.timestamp >= current.start && $0.timestamp < current.end
        })
        let pageRefunds = SpendingInsights.refunds(transactions)
        refunds = pageRefunds.count > 0 ? pageRefunds : nil
        if case .merchant = scope {
            daysBetweenPayments = SpendingInsights.averageDaysBetweenPayments(transactions)
            usualWeekday = SpendingInsights.usualWeekday(transactions, calendar: calendar)
            biggestPurchase = nil
        } else {
            daysBetweenPayments = nil
            usualWeekday = SpendingInsights.usualWeekday(transactions, calendar: calendar)
            biggestPurchase = SpendingInsights.biggestPurchases(transactions, limit: 1).first
        }

        if !transactions.isEmpty, let first = firstKnown {
            let firstMonth = SpendingInsights.month(containing: first, calendar: calendar).start
            let finished = zip(intervals, net).dropLast().filter { $0.0.start >= firstMonth }.map(\.1)
            monthlyAverageMinor = finished.isEmpty ? nil : max(0, finished.reduce(0, +)) / finished.count
        } else {
            monthlyAverageMinor = nil
        }
        recent = Array(transactions.prefix(Self.recentCount))
        if case .category = scope {
            monthsWithSpending = SpendingInsights.monthsWithSpending(months.map { (start: $0.start, amountMinor: $0.amountMinor) },
                                                                     firstKnown: firstKnown, calendar: calendar)
            longestGapDays = nil
        } else {
            monthsWithSpending = nil
            longestGapDays = SpendingInsights.longestGapDays(transactions, calendar: calendar)
        }

        if case .category = scope {
            merchantCount = SpendingInsights.merchantCount(transactions)
            mostFrequentMerchant = SpendingInsights.mostFrequentMerchant(transactions)
            var totals: [String: Int] = [:]
            for transaction in transactions {
                totals[transaction.merchant, default: 0] += SpendingCalculator.netSpendMinor([transaction])
            }
            topMerchants = totals.filter { $0.value > 0 }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(Self.topMerchantCount)
                .map { MerchantTotal(merchant: $0.key, amountMinor: $0.value) }
        } else {
            merchantCount = nil
            mostFrequentMerchant = nil
            topMerchants = []
        }
    }

    /// "Saturday" for weekday 7, in the user's language.
    func weekdayName(_ weekday: Int) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }

    /// The month-by-month chart, read by VoiceOver's Audio Graph, with the monthly average.
    var audioGraph: ChartAudioGraph {
        ChartAudioGraph(
            title: String(localized: "Spending on \(title) by month"),
            categoryTitle: String(localized: "Month"),
            valueTitle: String(localized: "Spent"),
            points: months.map { .init(label: $0.start.formatted(.dateTime.month(.wide).year()), amountMinor: $0.amountMinor) },
            note: monthlyAverageMinor.map {
                String(localized: "Monthly average: \(MoneyFormatting.string(minorUnits: $0)).")
            })
    }

    var title: String {
        switch scope {
        case .merchant(let merchant): MerchantRenames.shown(merchant)
        case .category(let category): category.displayName
        }
    }
}

struct SpendingHistoryView: View {
    @State var model: SpendingHistoryModel

    var body: some View {
        List {
            Section {
                LabeledContent("This month") {
                    Text(MoneyFormatting.string(minorUnits: model.thisMonthMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("merchantThisMonth")
                if let lastYear = model.sameMonthLastYearMinor {
                    LabeledContent("Same days last year") {
                        Text(MoneyFormatting.string(minorUnits: max(0, lastYear))).monospacedDigit()
                    }
                    .accessibilityIdentifier("categorySameMonthLastYear")
                }
                if let year = model.yearSoFar {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: max(0, year.totalMinor))).monospacedDigit()
                    } label: {
                        Text("This year")
                        if let lastYear = year.lastYearSameStretchMinor {
                            Text("\(MoneyFormatting.string(minorUnits: max(0, lastYear))) last year by now")
                        }
                    }
                    .accessibilityIdentifier("merchantYearSoFar")
                }
                LabeledContent("Last 12 months") {
                    Text(MoneyFormatting.string(minorUnits: model.last12MonthsMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("merchantLast12Months")
                if let average = model.monthlyAverageMinor {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: average)).monospacedDigit()
                    } label: {
                        Text("Monthly average")
                        if let difference = model.thisMonthAgainstAverageMinor {
                            Text(difference > 0
                                 ? String(localized: "This month is \(MoneyFormatting.string(minorUnits: difference)) above it")
                                 : String(localized: "This month is \(MoneyFormatting.string(minorUnits: -difference)) below it"))
                        }
                    }
                    .accessibilityIdentifier("monthlyAverage")
                }
                LabeledContent("Payments in 12 months") {
                    Text(model.paymentCount, format: .number)
                }
                if let days = model.daysBetweenPayments {
                    LabeledContent("Paid about every", value: days == 1 ? String(localized: "day") : String(localized: "\(days) days"))
                        .accessibilityIdentifier("merchantFrequency")
                }
                if let gap = model.longestGapDays, gap > 1 {
                    LabeledContent("Longest gap", value: String(localized: "\(gap) days"))
                        .accessibilityIdentifier("merchantLongestGap")
                }
                if let active = model.monthsWithSpending {
                    LabeledContent("Months with spending", value: String(localized: "\(active.count) of \(active.of)"))
                        .accessibilityIdentifier("categoryActiveMonths")
                }
                if let highest = model.highestMonth {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: highest.amountMinor)).monospacedDigit()
                    } label: {
                        Text("Highest month")
                        Text(highest.start.formatted(.dateTime.month(.wide).year()))
                    }
                    .accessibilityIdentifier("highestMonth")
                }
                if let lowest = model.lowestMonth {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: lowest.amountMinor)).monospacedDigit()
                    } label: {
                        Text("Lowest month")
                        Text(lowest.start.formatted(.dateTime.month(.wide).year()))
                    }
                    .accessibilityIdentifier("lowestMonth")
                }
                if let count = model.merchantCount, count > 0 {
                    LabeledContent("Merchants in 12 months") {
                        Text(count, format: .number)
                    }
                    .accessibilityIdentifier("categoryMerchantCount")
                }
                if let frequent = model.mostFrequentMerchant {
                    LabeledContent("Paid most often") {
                        Text(String(localized: "\(MerchantRenames.shown(frequent.merchant)), \(frequent.paymentCount) times"))
                    }
                    .accessibilityIdentifier("categoryMostFrequentMerchant")
                }
                if let weekday = model.usualWeekday {
                    LabeledContent("Usually on", value: model.weekdayName(weekday))
                        .accessibilityIdentifier("merchantUsualWeekday")
                }
                if let days = model.daysSinceLastPayment {
                    LabeledContent("Last paid", value: days == 0 ? String(localized: "today")
                                   : days == 1 ? String(localized: "yesterday") : String(localized: "\(days) days ago"))
                        .accessibilityIdentifier("merchantLastPaid")
                }
                if let refunds = model.refunds {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: refunds.totalMinor)).monospacedDigit()
                    } label: {
                        Text("Refunds in 12 months")
                        Text(refunds.count == 1 ? String(localized: "1 refund") : String(localized: "\(refunds.count) refunds"))
                    }
                    .accessibilityIdentifier("merchantRefunds")
                }
                if let share = model.shareOfThisMonthPercent {
                    LabeledContent("Share of this month's spending") {
                        Text((Double(share) / 100).formatted(.percent.precision(.fractionLength(0))))
                    }
                    .accessibilityIdentifier("merchantMonthShare")
                }
                if let biggest = model.biggestPurchase {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: biggest.amountMinor)).monospacedDigit()
                    } label: {
                        Text("Biggest purchase")
                        Text("\(biggest.merchant), \(biggest.timestamp.formatted(.dateTime.day().month(.abbreviated).year()))")
                    }
                    .accessibilityIdentifier("categoryBiggestPurchase")
                }
                if let first = model.firstPayment {
                    LabeledContent("Paying since", value: first.formatted(.dateTime.month(.wide).year()))
                        .accessibilityIdentifier("merchantPayingSince")
                }
                if let change = model.firstAndLatest {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: change.latestMinor)).monospacedDigit()
                    } label: {
                        Text("Latest payment")
                        Text("First was \(MoneyFormatting.string(minorUnits: change.firstMinor)) in \(change.firstDate.formatted(.dateTime.month(.wide).year()))")
                    }
                    .accessibilityIdentifier("merchantFirstAndLatest")
                }
                if let count = model.purchasesThisMonth, count > 0 {
                    LabeledContent("Purchases this month") {
                        Text(count, format: .number)
                    }
                    .accessibilityIdentifier("categoryPurchasesThisMonth")
                }
                if let average = model.averagePurchaseThisMonthMinor {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: average)).monospacedDigit()
                    } label: {
                        Text("Average purchase this month")
                        if let stats = model.paymentStats {
                            Text("\(MoneyFormatting.string(minorUnits: stats.averageMinor)) over 12 months")
                        }
                    }
                    .accessibilityIdentifier("categoryAveragePurchase")
                }
                if let part = model.usualTimeOfDay {
                    LabeledContent("Usually paid", value: part.title)
                        .accessibilityIdentifier("merchantUsualTimeOfDay")
                }
                if let share = model.topMerchantSharePercent, let top = model.topMerchants.first {
                    LabeledContent("Share at \(top.merchant)") {
                        Text((Double(share) / 100).formatted(.percent.precision(.fractionLength(0))))
                    }
                    .accessibilityIdentifier("categoryTopMerchantShare")
                }
                if let stats = model.paymentStats {
                    LabeledContent("Average payment") {
                        Text(MoneyFormatting.string(minorUnits: stats.averageMinor)).monospacedDigit()
                    }
                    .accessibilityIdentifier("averagePayment")
                    LabeledContent("Largest payment") {
                        Text(MoneyFormatting.string(minorUnits: stats.largestMinor)).monospacedDigit()
                    }
                    .accessibilityIdentifier("largestPayment")
                }
                if let smallest = model.smallestPayment {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: smallest.amountMinor)).monospacedDigit()
                    } label: {
                        Text("Smallest payment")
                        Text(smallest.timestamp.formatted(.dateTime.day().month(.abbreviated).year()))
                    }
                    .accessibilityIdentifier("smallestPayment")
                }
                if let share = model.shareOfAllSpending {
                    LabeledContent("Share of all spending") {
                        Text(share.formatted(.percent.precision(.fractionLength(0))))
                    }
                    .accessibilityIdentifier("categoryShare")
                }
                if let share = model.categoryShare {
                    LabeledContent("Share of \(share.category.displayName)") {
                        Text((Double(share.percent) / 100).formatted(.percent.precision(.fractionLength(0))))
                    }
                    .accessibilityIdentifier("merchantCategoryShare")
                }
            }

            if model.last12MonthsMinor > 0 {
                Section("By month") {
                    Chart(model.months) { month in
                        BarMark(x: .value("Month", month.start, unit: .month),
                                y: .value("Spent", Double(month.amountMinor) / 100))
                            .accessibilityLabel(Text(month.start.formatted(.dateTime.month(.wide).year())))
                            .accessibilityValue(Text(MoneyFormatting.string(minorUnits: month.amountMinor)))
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month, count: 3)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated))
                        }
                    }
                    .chartHeight(160)
                    .accessibilityLabel("Spending on \(model.title) by month")
                    .accessibilityChartDescriptor(model.audioGraph)
                    .accessibilityIdentifier("historyMonthsChart")
                }
            }

            if !model.topMerchants.isEmpty {
                Section("Top merchants") {
                    ForEach(model.topMerchants) { total in
                        LabeledContent(total.merchant) {
                            Text(MoneyFormatting.string(minorUnits: total.amountMinor)).monospacedDigit()
                        }
                        .accessibilityIdentifier("topMerchant")
                    }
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
        .navigationTitle(model.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.reload() }
    }
}
