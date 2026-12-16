import Charts
import SharedModels
import SwiftUI

/// "See all" for the This month card: every figure about the month as a whole. The total and how
/// it compares, payday, spending by day, the last six months, the biggest purchases, money in and
/// out, and payments. Links the year so far and the spending calendar.
struct ThisMonthDetailView: View {
    let model: InsightsViewModel
    /// For the spending calendar, which reads any month's payments itself.
    let repository: TransactionRepository

    private var text: InsightsText { InsightsText(model: model) }
    private var charts: InsightsCharts { InsightsCharts(model: model) }

    var body: some View {
        List {
            Section {
                summary
                NavigationLink {
                    YearSoFarView(year: model.yearSoFar())
                } label: {
                    Label("Year so far", systemImage: "calendar")
                }
                .accessibilityIdentifier("yearSoFar")
                NavigationLink {
                    SpendingCalendarView(repository: repository, month: model.month.start)
                } label: {
                    Label("Spending calendar", systemImage: "calendar.day.timeline.left")
                }
                .accessibilityIdentifier("spendingCalendar")
            }

            if model.isCurrentMonth, let payday = model.sincePayday {
                Section {
                    LabeledContent("Spent since payday") {
                        Text(MoneyFormatting.string(minorUnits: payday.spentMinor)).monospacedDigit()
                    }
                    .accessibilityIdentifier("sincePayday")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(text.paydayText(payday))
                        if let next = model.nextPayday {
                            Text("Next pay most likely around \(next.formatted(.dateTime.weekday(.wide).day().month(.wide))).")
                                .accessibilityIdentifier("nextPayday")
                        }
                    }
                }
            }

            ByAccountSection(repository: repository, month: model.month)

            if model.hasTransactions {
                Section {
                    charts.dailyChart
                } header: {
                    Text("Spending by day")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let day = model.mostExpensiveDay {
                            Text(text.mostExpensiveDayText(day))
                                .accessibilityIdentifier("mostExpensiveDay")
                        }
                        if let noSpend = model.noSpendDays, noSpend.count > 0 {
                            Text(text.noSpendText(noSpend))
                                .accessibilityIdentifier("noSpendDays")
                        }
                        if model.longestNoSpendRun > 1 {
                            Text("Longest run without spending: \(model.longestNoSpendRun) days.")
                                .accessibilityIdentifier("longestNoSpendRun")
                        }
                    }
                }
            } else if let noSpend = model.noSpendDays, noSpend.count > 0 {
                // A month with no spending at all still has its no-spend days.
                Section {
                    Text(text.noSpendText(noSpend))
                        .accessibilityIdentifier("noSpendDays")
                } header: {
                    Text("Spending by day")
                }
            }

            if model.trend.contains(where: { $0.amountMinor != 0 }) {
                Section {
                    charts.trendChart
                } header: {
                    Text("Last 6 months")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let average = model.trendAverageMinor {
                            Text("Average \(MoneyFormatting.string(minorUnits: average)) a month.")
                        }
                        if let range = model.trendRange {
                            Text(text.trendRangeText(range))
                                .accessibilityIdentifier("trendRange")
                        }
                        if model.risingMonths >= 2 {
                            Text("Up \(model.risingMonths) months in a row.")
                                .accessibilityIdentifier("risingMonths")
                        }
                    }
                }
            }

            if !model.biggestPurchases.isEmpty {
                Section {
                    ForEach(model.biggestPurchases) { transaction in
                        TransactionRow(transaction: transaction)
                            .accessibilityIdentifier("biggestPurchase")
                    }
                } header: {
                    Text("Biggest purchases")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if model.smallPurchases.count > 0 {
                            Text(text.smallPurchasesText)
                                .accessibilityIdentifier("smallPurchases")
                        }
                        if model.largePurchases.count > 0 {
                            Text(text.largePurchasesText)
                                .accessibilityIdentifier("largePurchases")
                        }
                    }
                }
            }

            if model.moneyInAndOut.inMinor > 0 {
                Section {
                    LabeledContent("Money in") {
                        Text(MoneyFormatting.string(minorUnits: model.moneyInAndOut.inMinor)).monospacedDigit()
                    }
                    .accessibilityIdentifier("moneyIn")
                    LabeledContent("Spent") {
                        Text(MoneyFormatting.string(minorUnits: model.moneyInAndOut.outMinor)).monospacedDigit()
                    }
                    LabeledContent(model.moneyInAndOut.differenceMinor >= 0 ? LocalizedStringKey("Left over")
                                                                           : LocalizedStringKey("Spent more than came in")) {
                        Text(MoneyFormatting.string(minorUnits: abs(model.moneyInAndOut.differenceMinor))).monospacedDigit()
                    }
                    .accessibilityIdentifier("moneyLeftOver")
                    if let rate = model.moneyInAndOut.savingsRate, rate > 0 {
                        LabeledContent("Kept") {
                            Text(rate.formatted(.percent.precision(.fractionLength(0))))
                        }
                        .accessibilityIdentifier("savingsRate")
                    }
                } header: {
                    Text("Money in and out")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let change = model.incomeChangeMinor {
                            Text(text.incomeChangeText(change))
                                .accessibilityIdentifier("incomeChange")
                        }
                        Text("Money in is income into your connected accounts (not refunds or transfers between them).")
                    }
                }
            }

            if model.paymentStats != nil || model.refunds.count > 0 {
                Section {
                    if let stats = model.paymentStats {
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: stats.averageMinor)).monospacedDigit()
                        } label: {
                            Text("Average payment")
                            if let previous = model.previousPaymentStats {
                                Text(model.isCurrentMonth
                                     ? String(localized: "\(MoneyFormatting.string(minorUnits: previous.averageMinor)) over the same days of last month")
                                     : String(localized: "\(MoneyFormatting.string(minorUnits: previous.averageMinor)) the month before"))
                            }
                        }
                        .accessibilityIdentifier("monthAveragePayment")
                    }
                    if model.refunds.count > 0 {
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: model.refunds.totalMinor)).monospacedDigit()
                        } label: {
                            Text("Refunds")
                            Text(model.refunds.count == 1 ? String(localized: "1 refund, already taken off spending")
                                                          : String(localized: "\(model.refunds.count) refunds, already taken off spending"))
                            if model.refunds.count > 1, let biggest = model.biggestRefund {
                                Text("Biggest: \(MerchantRenames.shown(biggest.merchant)) (\(MoneyFormatting.string(minorUnits: biggest.amountMinor)))")
                                    .accessibilityIdentifier("biggestRefund")
                            }
                        }
                        .accessibilityIdentifier("monthRefunds")
                    }
                } header: {
                    Text("Payments")
                }
            }
        }
        .navigationTitle(model.month.start.formatted(.dateTime.month(.wide).year()))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.isCurrentMonth ? LocalizedStringKey("Spent this month") : LocalizedStringKey("Spent"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(MoneyFormatting.string(minorUnits: model.totalMinor))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(model.isCurrentMonth ? Text("Spent this month") : Text("Spent"))
                .accessibilityValue(MoneyFormatting.string(minorUnits: model.totalMinor))
                .accessibilityIdentifier("monthTotal")
            if let comparison = text.comparison {
                Text(comparison)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let lastYear = text.lastYearComparison {
                Text(lastYear)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthVsLastYear")
            }
            if let projected = model.projectedTotalMinor {
                Text("On track for about \(MoneyFormatting.string(minorUnits: projected)) this month")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthProjection")
            }
            if let usual = model.projectedAgainstAverageMinor {
                Text(usual > 0
                     ? String(localized: "\(MoneyFormatting.string(minorUnits: usual)) more than a usual month")
                     : String(localized: "\(MoneyFormatting.string(minorUnits: -usual)) less than a usual month"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("projectionAgainstUsual")
            }
            if let perDay = model.averagePerDayMinor, perDay > 0 {
                Text("About \(MoneyFormatting.string(minorUnits: perDay)) a day")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthPerDay")
            }
            if model.isCurrentMonth, let week = model.sevenDays, let change = SpendingInsights.changeMinor(current: week.thisMinor,
                                                                                                          previous: week.previousMinor) {
                Text(change > 0
                     ? String(localized: "Last 7 days: \(MoneyFormatting.string(minorUnits: week.thisMinor)), \(MoneyFormatting.string(minorUnits: change)) more than the 7 before")
                     : String(localized: "Last 7 days: \(MoneyFormatting.string(minorUnits: week.thisMinor)), \(MoneyFormatting.string(minorUnits: -change)) less than the 7 before"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("sevenDays")
            }
            if model.purchaseCount > 0 {
                Text(text.purchaseCountText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthPurchases")
            }
            if model.merchantCount > 1 {
                Text(text.merchantCountText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthMerchants")
            }
            if let spending = model.spendingDays, spending.days > 0 {
                Text("Spent on \(spending.days) of \(spending.of) days")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthSpendingDays")
            }
            if let average = model.averagePerSpendingDayMinor {
                Text("\(MoneyFormatting.string(minorUnits: average)) a day on days you spent")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthAveragePerSpendingDay")
            }
            if let busiest = model.busiestDay {
                Text("Most purchases: \(busiest.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) (\(busiest.count))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthBusiestDay")
            }
            if let outside = model.outsideRegularMinor, outside > 0, outside < model.totalMinor {
                Text("\(MoneyFormatting.string(minorUnits: outside)) outside regular payments")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthOutsideRegular")
            }
            if model.pendingMinor > 0 {
                Text("Includes \(MoneyFormatting.string(minorUnits: model.pendingMinor)) still pending")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthPending")
            }
            if model.cash.count > 0 {
                Text(model.cash.count == 1
                     ? String(localized: "\(MoneyFormatting.string(minorUnits: model.cash.totalMinor)) taken out in cash")
                     : String(localized: "\(MoneyFormatting.string(minorUnits: model.cash.totalMinor)) taken out in cash, \(model.cash.count) withdrawals"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthCash")
            }
        }
        .padding(.vertical, 6)
    }
}

/// "By account": what each account spent this month, largest first, and the accounts left out of
/// spending. Shown when payments came from more than one account.
private struct ByAccountSection: View {
    let repository: TransactionRepository
    let month: DateInterval

    var body: some View {
        let scope = repository.accountScope()
        let rows = scope.spendingByAccount(repository.transactions(from: month.start, to: month.end))
        if rows.count > 1 {
            Section {
                ForEach(rows) { row in
                    LabeledContent {
                        if row.isLeftOut {
                            Text("Left out of spending")
                        } else {
                            Text(MoneyFormatting.string(minorUnits: row.spentMinor)).monospacedDigit()
                        }
                    } label: {
                        Text(Self.name(for: row.accountID))
                    }
                    .accessibilityIdentifier("byAccountRow")
                }
            } header: {
                Text("By account")
            } footer: {
                Text("Choose which accounts count in spending in Settings → Bank accounts.")
            }
        }
    }

    /// The bank's name for the account ("Monzo · Current account"), from the Balances card.
    @MainActor
    static func name(for accountID: String) -> String {
        switch accountID {
        case ManualPayment.accountID: return String(localized: "Added by hand")
        case CSVImport.accountID: return String(localized: "Imported")
        default:
            if let balance = AccountBalanceService.current?.summary.balances.first(where: { $0.accountID == accountID }) {
                return "\(balance.providerName) · \(balance.name)"
            }
            return String(localized: "Bank account")
        }
    }
}
