import Charts
import SharedModels
import SwiftUI

/// Insights tab: a month of spending at a glance, and monthly budgets per category.
struct InsightsView: View {
    @State var model: InsightsViewModel
    let assistant: SpendingAssistant
    let environment: AppEnvironment
    @State private var isEditingBudgets = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    monthPicker
                    summary
                    NavigationLink {
                        YearSoFarView(year: model.yearSoFar())
                    } label: {
                        Label("Year so far", systemImage: "calendar")
                    }
                    .accessibilityIdentifier("yearSoFar")
                }

                if model.isCurrentMonth, let payday = model.sincePayday {
                    Section {
                        LabeledContent("Spent since payday") {
                            Text(MoneyFormatting.string(minorUnits: payday.spentMinor)).monospacedDigit()
                        }
                        .accessibilityIdentifier("sincePayday")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(paydayText(payday))
                            if let next = model.nextPayday {
                                Text("Next pay most likely around \(next.formatted(.dateTime.weekday(.wide).day().month(.wide))).")
                                    .accessibilityIdentifier("nextPayday")
                            }
                        }
                    }
                }

                SpendingAISection(assistant: assistant, environment: environment)

                if model.hasTransactions {
                    Section {
                        dailyChart
                    } header: {
                        Text("Spending by day")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let day = model.mostExpensiveDay {
                                Text(mostExpensiveDayText(day))
                                    .accessibilityIdentifier("mostExpensiveDay")
                            }
                            if let noSpend = model.noSpendDays, noSpend.count > 0 {
                                Text(noSpendText(noSpend))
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
                        Text(noSpendText(noSpend))
                            .accessibilityIdentifier("noSpendDays")
                    } header: {
                        Text("Spending by day")
                    }
                }

                if model.trend.contains(where: { $0.amountMinor != 0 }) {
                    Section {
                        trendChart
                    } header: {
                        Text("Last 6 months")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let average = model.trendAverageMinor {
                                Text("Average \(MoneyFormatting.string(minorUnits: average)) a month.")
                            }
                            if let range = model.trendRange {
                                Text(trendRangeText(range))
                                    .accessibilityIdentifier("trendRange")
                            }
                            if model.risingMonths >= 2 {
                                Text("Up \(model.risingMonths) months in a row.")
                                    .accessibilityIdentifier("risingMonths")
                            }
                        }
                    }
                }

                Section {
                    if model.budgets.isEmpty {
                        Text("Set a monthly limit for a category to see how you're doing against it.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.budgets) { status in
                            BudgetRow(status: status, dailyAllowanceMinor: model.dailyAllowanceMinor(for: status),
                                      paceDifferenceMinor: model.paceDifferenceMinor(for: status))
                        }
                    }
                    Button(model.budgets.isEmpty ? LocalizedStringKey("Set budgets") : LocalizedStringKey("Edit budgets")) { isEditingBudgets = true }
                        .accessibilityIdentifier("editBudgets")
                } header: {
                    Text("Budgets")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let projected = model.projectedAgainstBudgetsMinor, abs(projected) >= 100 {
                            Text(projected > 0
                                 ? String(localized: "At this pace, budgeted categories end the month about \(MoneyFormatting.string(minorUnits: projected)) over their budgets.")
                                 : String(localized: "At this pace, budgeted categories end the month about \(MoneyFormatting.string(minorUnits: -projected)) under their budgets."))
                                .accessibilityIdentifier("budgetsProjection")
                        }
                        if !model.overAgain.isEmpty {
                            Text("Over budget last month too: \(model.overAgain.map(\.displayName).formatted(.list(type: .and))).")
                                .accessibilityIdentifier("overAgain")
                        }
                        let unused = model.unusedBudgets
                        if !unused.isEmpty {
                            Text("Nothing spent yet: \(unused.map(\.category.displayName).formatted(.list(type: .and))).")
                                .accessibilityIdentifier("unusedBudgets")
                        }
                        if model.isCurrentMonth, let closest = model.closestToLimit, closest.level == .nearLimit {
                            Text("Closest to its limit: \(closest.category.displayName) (\(closest.fraction.formatted(.percent.precision(.fractionLength(0)))) used).")
                                .accessibilityIdentifier("closestToLimit")
                        }
                        if model.isCurrentMonth, let most = model.mostLeft {
                            Text("Most left: \(most.category.displayName) (\(MoneyFormatting.string(minorUnits: most.remainingMinor))).")
                                .accessibilityIdentifier("mostLeft")
                        }
                        if let share = model.budgetedSharePercent, share < 100 {
                            Text("Your budgets cover \((Double(share) / 100).formatted(.percent.precision(.fractionLength(0)))) of this month's spending.")
                                .accessibilityIdentifier("budgetedShare")
                        }
                        if let most = model.mostOver {
                            Text("Most over: \(most.category.displayName) (\(MoneyFormatting.string(minorUnits: -most.remainingMinor)) over).")
                                .accessibilityIdentifier("mostOver")
                        }
                        if model.totalOverMinor > 0 {
                            Text("\(MoneyFormatting.string(minorUnits: model.totalOverMinor)) over across the budgets you've gone over.")
                                .accessibilityIdentifier("budgetsTotalOver")
                        }
                        if model.budgets.count > 1 {
                            Text("\(model.budgetsUnder) of \(model.budgets.count) budgets still under their limit.")
                                .accessibilityIdentifier("budgetsUnder")
                        }
                        if !model.budgets.isEmpty && model.unbudgetedMinor > 0 {
                            Text("\(MoneyFormatting.string(minorUnits: model.unbudgetedMinor)) went to categories without a budget.")
                                .accessibilityIdentifier("unbudgetedSpend")
                            if let largest = model.largestUnbudgeted {
                                Text("The most in \(largest.category.displayName) (\(MoneyFormatting.string(minorUnits: largest.amountMinor))).")
                                    .accessibilityIdentifier("largestUnbudgeted")
                            }
                        }
                    }
                }

                if !model.recurring.isEmpty {
                    Section {
                        ForEach(model.recurring.prefix(3)) { payment in
                            RecurringPaymentRow(payment: payment, isNew: model.isNew(payment))
                        }
                        NavigationLink {
                            RecurringPaymentsView(model: model, reminders: environment.renewalReminders)
                        } label: {
                            Text("All regular payments (\(model.recurring.count))")
                        }
                        .accessibilityIdentifier("allRecurringPayments")
                    } header: {
                        Text("Regular payments")
                    } footer: {
                        if let share = model.recurringShareOfSpending {
                            Text("About \(MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor)) a month, about \(share.formatted(.percent.precision(.fractionLength(0)))) of a usual month's spending. Found from payments that repeat.")
                                .accessibilityIdentifier("recurringShare")
                        } else {
                            Text("About \(MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor)) a month, found from payments that repeat.")
                        }
                    }
                }

                Section {
                    if model.byCategory.isEmpty {
                        Text(model.isCurrentMonth ? LocalizedStringKey("No spending yet this month.") : LocalizedStringKey("No spending this month."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.byCategory) { spend in
                            NavigationLink {
                                SpendingHistoryView(model: SpendingHistoryModel(scope: .category(spend.category),
                                                                                repository: environment.transactionRepository))
                            } label: {
                                CategorySpendRow(spend: spend, totalMinor: categoryTotal, changeText: categoryChangeText(spend))
                            }
                            .accessibilityIdentifier("categorySpend")
                        }
                    }
                } header: {
                    Text("By category")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let top = model.topCategoryShare {
                            Text("\(top.category.displayName) was \((Double(top.percent) / 100).formatted(.percent.precision(.fractionLength(0)))) of the month's spending.")
                                .accessibilityIdentifier("topCategoryShare")
                        }
                        if let rise = model.biggestCategoryRise {
                            Text(model.isCurrentMonth
                                 ? String(localized: "Up most: \(rise.category.displayName), \(MoneyFormatting.string(minorUnits: rise.changeMinor)) more than the same days last month.")
                                 : String(localized: "Up most: \(rise.category.displayName), \(MoneyFormatting.string(minorUnits: rise.changeMinor)) more than the month before."))
                                .accessibilityIdentifier("biggestCategoryRise")
                        }
                        let quiet = model.quietCategories
                        if !quiet.isEmpty {
                            Text(model.isCurrentMonth
                                 ? String(localized: "Nothing yet on \(quiet.map(\.displayName).formatted(.list(type: .and))), unlike the same days last month.")
                                 : String(localized: "Nothing on \(quiet.map(\.displayName).formatted(.list(type: .and))), unlike the month before."))
                                .accessibilityIdentifier("quietCategories")
                        }
                    }
                }

                if !model.topMerchants.isEmpty {
                    Section {
                        ForEach(model.topMerchants) { merchant in
                            NavigationLink {
                                SpendingHistoryView(model: SpendingHistoryModel(scope: .merchant(merchant.merchant),
                                                                                repository: environment.transactionRepository))
                            } label: {
                                LabeledContent {
                                    Text(MoneyFormatting.string(minorUnits: merchant.amountMinor)).monospacedDigit()
                                } label: {
                                    Text(merchant.merchant)
                                    Text(merchant.paymentCount == 1 ? String(localized: "1 payment")
                                                                    : String(localized: "\(merchant.paymentCount) payments"))
                                }
                            }
                            .accessibilityIdentifier("topMerchantThisMonth")
                        }
                    } header: {
                        Text("Top merchants")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let share = model.topMerchantSharePercent, let top = model.topMerchants.first {
                                Text("\(top.merchant) was \((Double(share) / 100).formatted(.percent.precision(.fractionLength(0)))) of the month's spending.")
                                    .accessibilityIdentifier("topMerchantShare")
                            }
                            if let frequent = model.mostFrequentMerchant {
                                Text("Paid most often: \(frequent.merchant), \(frequent.paymentCount) times.")
                                    .accessibilityIdentifier("mostFrequentMerchant")
                            }
                        }
                    }
                }

                if model.timeOfDay.contains(where: { $0.paymentCount > 0 }) {
                    Section {
                        ForEach(model.timeOfDay) { spend in
                            LabeledContent {
                                Text(MoneyFormatting.string(minorUnits: spend.amountMinor)).monospacedDigit()
                            } label: {
                                Text(spend.part.title)
                                Text(spend.paymentCount == 1 ? String(localized: "1 payment")
                                                             : String(localized: "\(spend.paymentCount) payments"))
                            }
                            .accessibilityIdentifier("timeOfDay")
                        }
                    } header: {
                        Text("By time of day")
                    } footer: {
                        Text("Payments your bank gave a time for. Morning is 5am to noon, afternoon to 5pm, evening to 10pm.")
                    }
                }

                if !model.merchantRises.isEmpty {
                    Section {
                        ForEach(model.merchantRises) { change in
                            LabeledContent {
                                Text("+\(MoneyFormatting.string(minorUnits: change.changeMinor))").monospacedDigit()
                            } label: {
                                Text(change.merchant)
                                Text("\(MoneyFormatting.string(minorUnits: change.currentMinor)), up from \(MoneyFormatting.string(minorUnits: change.previousMinor))")
                            }
                            .accessibilityIdentifier("merchantRise")
                        }
                    } header: {
                        Text("Up on last month")
                    } footer: {
                        Text(model.isCurrentMonth ? LocalizedStringKey("Against the same days of last month.")
                                                  : LocalizedStringKey("Against the month before."))
                    }
                }

                if !model.newMerchants.isEmpty {
                    Section {
                        ForEach(model.newMerchants.prefix(5)) { merchant in
                            LabeledContent(merchant.merchant) {
                                Text(MoneyFormatting.string(minorUnits: merchant.amountMinor)).monospacedDigit()
                            }
                            .accessibilityIdentifier("newMerchant")
                        }
                    } header: {
                        Text("New this month")
                    } footer: {
                        Text("Places you hadn't paid in the year before.")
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
                                Text(smallPurchasesText)
                                    .accessibilityIdentifier("smallPurchases")
                            }
                            if model.largePurchases.count > 0 {
                                Text(largePurchasesText)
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
                                Text(incomeChangeText(change))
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
                                    Text("Biggest: \(biggest.merchant) (\(MoneyFormatting.string(minorUnits: biggest.amountMinor)))")
                                        .accessibilityIdentifier("biggestRefund")
                                }
                            }
                            .accessibilityIdentifier("monthRefunds")
                        }
                    } header: {
                        Text("Payments")
                    }
                }

                if let split = model.weekendSplit, split.weekendDays > 0, split.weekdayDays > 0,
                   split.weekendMinor + split.weekdayMinor > 0 {
                    Section {
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: split.weekdayMinor)).monospacedDigit()
                        } label: {
                            Text("Weekdays")
                            Text("About \(MoneyFormatting.string(minorUnits: split.weekdayPerDayMinor ?? 0)) a day")
                        }
                        .accessibilityIdentifier("weekdaySpend")
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: split.weekendMinor)).monospacedDigit()
                        } label: {
                            Text("Weekends")
                            Text("About \(MoneyFormatting.string(minorUnits: split.weekendPerDayMinor ?? 0)) a day")
                        }
                        .accessibilityIdentifier("weekendSpend")
                    } header: {
                        Text("Weekends and weekdays")
                    } footer: {
                        Text(model.isCurrentMonth ? LocalizedStringKey("Up to yesterday.") : LocalizedStringKey("The whole month."))
                    }
                }

                if model.weekdayAverages.contains(where: { $0.averageMinor > 0 }) {
                    Section {
                        weekdayChart
                    } header: {
                        Text("By day of the week")
                    } footer: {
                        Text("Average over the last \(InsightsViewModel.weekdayWeeks) full weeks.")
                    }
                }
            }
            .navigationTitle("Insights")
            .onAppear { model.reload() }
            .sheet(isPresented: $isEditingBudgets, onDismiss: { model.reload() }) {
                BudgetEditorView(model: model, assistant: assistant)
            }
        }
    }

    private func trendRangeText(_ range: MonthRange) -> String {
        let style = Date.FormatStyle.dateTime.month(.wide)
        return String(localized: "Highest \(range.highest.month.formatted(style)) (\(MoneyFormatting.string(minorUnits: range.highest.amountMinor))), lowest \(range.lowest.month.formatted(style)) (\(MoneyFormatting.string(minorUnits: range.lowest.amountMinor))).")
    }

    private func paydayText(_ payday: PaydaySpend) -> String {
        let date = payday.payday.formatted(.dateTime.day().month(.wide))
        let income = MoneyFormatting.string(minorUnits: payday.incomeMinor)
        return payday.days == 1
            ? String(localized: "\(income) came in today.")
            : String(localized: "\(income) came in on \(date): \(payday.days) days, today included.")
    }

    /// "£200 more income than the same days last month".
    private func incomeChangeText(_ change: Int) -> String {
        let amount = MoneyFormatting.string(minorUnits: abs(change))
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(amount) more income than the same days last month.")
        case (false, true): return String(localized: "\(amount) less income than the same days last month.")
        case (true, false): return String(localized: "\(amount) more income than the month before.")
        case (false, false): return String(localized: "\(amount) less income than the month before.")
        }
    }

    /// "At 12 merchants, 3 more than the same days last month".
    private var merchantCountText: String {
        let count = String(localized: "At \(model.merchantCount) merchants")
        guard let change = model.merchantCountChange else { return count }
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(count), \(change) more than the same days last month")
        case (false, true): return String(localized: "\(count), \(-change) fewer than the same days last month")
        case (true, false): return String(localized: "\(count), \(change) more than the month before")
        case (false, false): return String(localized: "\(count), \(-change) fewer than the month before")
        }
    }

    /// "42 purchases, 5 more than the same days last month".
    private var purchaseCountText: String {
        let count = model.purchaseCount == 1 ? String(localized: "1 purchase") : String(localized: "\(model.purchaseCount) purchases")
        guard let change = model.purchaseCountChange else { return count }
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(count), \(change) more than the same days last month")
        case (false, true): return String(localized: "\(count), \(-change) fewer than the same days last month")
        case (true, false): return String(localized: "\(count), \(change) more than the month before")
        case (false, false): return String(localized: "\(count), \(-change) fewer than the month before")
        }
    }

    private func mostExpensiveDayText(_ day: DailySpend) -> String {
        let date = day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return String(localized: "Most spent in a day: \(MoneyFormatting.string(minorUnits: day.amountMinor)) on \(date).")
    }

    private var largePurchasesText: String {
        let total = MoneyFormatting.string(minorUnits: model.largePurchases.totalMinor)
        let limit = MoneyFormatting.string(minorUnits: model.settings.largePaymentThresholdMinor)
        return model.largePurchases.count == 1
            ? String(localized: "1 payment of \(limit) or more, \(total).")
            : String(localized: "\(model.largePurchases.count) payments of \(limit) or more came to \(total).")
    }

    private var smallPurchasesText: String {
        let total = MoneyFormatting.string(minorUnits: model.smallPurchases.totalMinor)
        let limit = MoneyFormatting.string(minorUnits: SpendingInsights.smallPurchaseLimitMinor)
        return model.smallPurchases.count == 1
            ? String(localized: "1 payment under \(limit), \(total).")
            : String(localized: "\(model.smallPurchases.count) payments under \(limit) came to \(total).")
    }

    private func noSpendText(_ noSpend: NoSpendDays) -> String {
        let days = noSpend.count == 1 ? String(localized: "1 no-spend day") : String(localized: "\(noSpend.count) no-spend days")
        guard model.isCurrentMonth, noSpend.streak > 1 else { return days }
        return String(localized: "\(days), the last \(noSpend.streak) in a row.")
    }

    /// "£12 more than the same days last month".
    private func categoryChangeText(_ spend: CategorySpend) -> String? {
        guard let change = model.changeMinor(for: spend) else { return nil }
        let amount = MoneyFormatting.string(minorUnits: abs(change))
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(amount) more than the same days last month")
        case (false, true): return String(localized: "\(amount) less than the same days last month")
        case (true, false): return String(localized: "\(amount) more than the month before")
        case (false, false): return String(localized: "\(amount) less than the month before")
        }
    }

    private var categoryTotal: Int {
        model.byCategory.reduce(0) { $0 + $1.amountMinor }
    }

    private var monthPicker: some View {
        HStack {
            Button {
                model.showPreviousMonth()
            } label: {
                Image(systemName: "chevron.left")
                    .accessibilityLabel("Previous month")
            }
            .buttonStyle(.borderless)

            Spacer()
            Text(model.month.start.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("insightsMonth")
            Spacer()

            Button {
                model.showNextMonth()
            } label: {
                Image(systemName: "chevron.right")
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canGoForward)
        }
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
            if let comparison {
                Text(comparison)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let lastYear = lastYearComparison {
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
                Text(purchaseCountText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("monthPurchases")
            }
            if model.merchantCount > 1 {
                Text(merchantCountText)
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

    /// "8% more than the same days last year", or nil without last year to compare with.
    private var lastYearComparison: String? {
        guard let change = model.changeFromLastYear else { return nil }
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        if abs(change) < 0.005 {
            return model.isCurrentMonth ? String(localized: "About the same as the same days last year")
                                        : String(localized: "About the same as a year before")
        }
        if change > 0 {
            return model.isCurrentMonth ? String(localized: "\(percent) more than the same days last year")
                                        : String(localized: "\(percent) more than a year before")
        }
        return model.isCurrentMonth ? String(localized: "\(percent) less than the same days last year")
                                    : String(localized: "\(percent) less than a year before")
    }

    /// "12% less than the same days last month", or nil with nothing to compare with.
    private var comparison: String? {
        guard let change = model.changeFromPrevious else { return nil }
        let percent = abs(change).formatted(.percent.precision(.fractionLength(0)))
        if abs(change) < 0.005 {
            return model.isCurrentMonth ? String(localized: "About the same as the same days last month")
                                        : String(localized: "About the same as the month before")
        }
        if change > 0 {
            return model.isCurrentMonth ? String(localized: "\(percent) more than the same days last month")
                                        : String(localized: "\(percent) more than the month before")
        }
        return model.isCurrentMonth ? String(localized: "\(percent) less than the same days last month")
                                    : String(localized: "\(percent) less than the month before")
    }

    private var trendChart: some View {
        Chart {
            ForEach(model.trend) { month in
                BarMark(
                    x: .value("Month", month.month, unit: .month),
                    y: .value("Spent", Double(max(0, month.amountMinor)) / 100)
                )
                .foregroundStyle(month.month == model.month.start ? Color.accentColor : Color.accentColor.opacity(0.45))
                .accessibilityLabel(Text(month.month.formatted(.dateTime.month(.wide).year())))
                .accessibilityValue(Text(MoneyFormatting.string(minorUnits: month.amountMinor)))
            }
            if let average = model.trendAverageMinor {
                RuleMark(y: .value("Average", Double(average) / 100))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Monthly average"))
                    .accessibilityValue(Text(MoneyFormatting.string(minorUnits: average)))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 160)
        .padding(.vertical, 8)
        .accessibilityIdentifier("trendChart")
    }

    private var weekdayChart: some View {
        Chart(model.weekdayAverages) { day in
            BarMark(
                x: .value("Day", Self.weekdaySymbol(day.weekday)),
                y: .value("Average", Double(day.averageMinor) / 100)
            )
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel(Text(Calendar.current.weekdaySymbols[day.weekday - 1]))
            .accessibilityValue(Text(MoneyFormatting.string(minorUnits: day.averageMinor)))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 160)
        .padding(.vertical, 8)
        .accessibilityIdentifier("weekdayChart")
    }

    /// "Mon" for weekday 2.
    static func weekdaySymbol(_ weekday: Int) -> String {
        Calendar.current.shortWeekdaySymbols[(weekday - 1) % 7]
    }

    private var dailyChart: some View {
        Chart(model.daily) { day in
            BarMark(
                x: .value("Day", day.day, unit: .day),
                y: .value("Spent", Double(max(0, day.amountMinor)) / 100)
            )
            .foregroundStyle(Color.accentColor)
            .accessibilityLabel(Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))))
            .accessibilityValue(Text(MoneyFormatting.string(minorUnits: day.amountMinor)))
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pounds = value.as(Double.self) {
                        Text(MoneyFormatting.string(minorUnits: Int(pounds * 100)))
                    }
                }
            }
        }
        .frame(height: 180)
        .padding(.vertical, 8)
        .accessibilityIdentifier("dailyChart")
    }
}

/// A category's share of the month: name, amount and a bar.
private struct CategorySpendRow: View {
    let spend: CategorySpend
    let totalMinor: Int
    var changeText: String?

    private var share: Double {
        totalMinor > 0 ? Double(spend.amountMinor) / Double(totalMinor) : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(spend.category.displayName, systemImage: spend.category.symbolName)
                Spacer()
                Text(MoneyFormatting.string(minorUnits: spend.amountMinor))
                    .monospacedDigit()
            }
            ProgressView(value: share)
                .tint(.accentColor)
                .accessibilityHidden(true)
            if let changeText {
                Text(changeText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spend.category.displayName)
        .accessibilityValue(String(localized: "\(MoneyFormatting.string(minorUnits: spend.amountMinor)), \(share.formatted(.percent.precision(.fractionLength(0)))) of spending") + (changeText.map { ", " + $0 } ?? ""))
    }
}

/// How a budget is doing: "£80 of £200", a bar, and what's left (or how much over).
private struct BudgetRow: View {
    let status: BudgetStatus
    /// For the current month: what can be spent each day for the rest of it.
    var dailyAllowanceMinor: Int?
    /// For the current month: how far ahead of (positive) or behind an even pace it is.
    var paceDifferenceMinor: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(status.category.displayName, systemImage: status.category.symbolName)
                Spacer()
                if status.level != .onTrack {
                    Image(systemName: status.level == .over ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(status.level == .over ? Color.red : Color.orange)
                        .accessibilityHidden(true)
                }
            }
            ProgressView(value: min(status.fraction, 1))
                .tint(tint)
                .accessibilityHidden(true)
            HStack {
                Text("\(MoneyFormatting.string(minorUnits: max(0, status.spentMinor))) of \(MoneyFormatting.string(minorUnits: status.limitMinor))")
                Spacer()
                Text(remaining)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            if let daily = dailyAllowanceText {
                Text(daily)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("budgetDailyAllowance")
            }
            if let pace = paceText {
                Text(pace)
                    .font(.footnote)
                    .foregroundStyle((paceDifferenceMinor ?? 0) > 0 ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("budgetPace")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(status.category.displayName) budget"))
        .accessibilityValue(String(localized: "\(MoneyFormatting.string(minorUnits: max(0, status.spentMinor))) of \(MoneyFormatting.string(minorUnits: status.limitMinor)), \(remaining)\(dailyAllowanceText.map { ", " + $0 } ?? "")\(paceText.map { ", " + $0 } ?? "")"))
        .accessibilityIdentifier("budgetRow")
    }

    private var dailyAllowanceText: String? {
        dailyAllowanceMinor.map { String(localized: "About \(MoneyFormatting.string(minorUnits: $0)) a day for the rest of the month") }
    }

    /// "£20 ahead of pace": more spent than the share of the month gone would suggest.
    private var paceText: String? {
        guard let pace = paceDifferenceMinor else { return nil }
        let amount = MoneyFormatting.string(minorUnits: abs(pace))
        return pace > 0 ? String(localized: "\(amount) ahead of an even pace") : String(localized: "\(amount) under an even pace")
    }

    private var tint: Color {
        switch status.level {
        case .onTrack: return .accentColor
        case .nearLimit: return .orange
        case .over: return .red
        }
    }

    private var remaining: String {
        if status.remainingMinor < 0 {
            return String(localized: "\(MoneyFormatting.string(minorUnits: -status.remainingMinor)) over")
        }
        return String(localized: "\(MoneyFormatting.string(minorUnits: status.remainingMinor)) left")
    }
}

/// Spending from 1 January to today, by category, against the same stretch of last year.
struct YearSoFarView: View {
    let year: YearSoFar

    var body: some View {
        List {
            Section {
                LabeledContent("Spent in \(String(year.year))") {
                    Text(MoneyFormatting.string(minorUnits: year.totalMinor)).monospacedDigit()
                }
                .accessibilityIdentifier("yearSoFarTotal")
                if let average = year.averagePerMonthMinor(now: Date()) {
                    LabeledContent("Per month, so far") {
                        Text(MoneyFormatting.string(minorUnits: average)).monospacedDigit()
                    }
                    .accessibilityIdentifier("yearSoFarPerMonth")
                }
                if let last = year.lastYearSameStretchMinor {
                    LabeledContent("Same time last year") {
                        Text(MoneyFormatting.string(minorUnits: last)).monospacedDigit()
                    }
                    .accessibilityIdentifier("yearSoFarLastYear")
                }
            } footer: {
                if year.lastYearSameStretchMinor == nil {
                    Text("DayLedger has no transactions from last year to compare with.")
                }
            }

            Section("By category") {
                if year.byCategory.isEmpty {
                    Text("No spending yet this year.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(year.byCategory) { spend in
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: spend.amountMinor)).monospacedDigit()
                        } label: {
                            Label(spend.category.displayName, systemImage: spend.category.symbolName)
                        }
                    }
                }
            }
        }
        .navigationTitle("Year so far")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension TimeOfDaySpend.Part {
    var title: String {
        switch self {
        case .morning: String(localized: "Morning")
        case .afternoon: String(localized: "Afternoon")
        case .evening: String(localized: "Evening")
        case .night: String(localized: "Night")
        }
    }
}
