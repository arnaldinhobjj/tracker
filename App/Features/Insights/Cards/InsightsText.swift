import Foundation
import SharedModels

/// The sentences Insights builds from the month's figures, shared by the cards and their
/// "See all" pages so both word a figure the same way.
@MainActor
struct InsightsText {
    let model: InsightsViewModel

    func trendRangeText(_ range: MonthRange) -> String {
        let style = Date.FormatStyle.dateTime.month(.wide)
        return String(localized: "Highest \(range.highest.month.formatted(style)) (\(MoneyFormatting.string(minorUnits: range.highest.amountMinor))), lowest \(range.lowest.month.formatted(style)) (\(MoneyFormatting.string(minorUnits: range.lowest.amountMinor))).")
    }

    func paydayText(_ payday: PaydaySpend) -> String {
        let date = payday.payday.formatted(.dateTime.day().month(.wide))
        let income = MoneyFormatting.string(minorUnits: payday.incomeMinor)
        return payday.days == 1
            ? String(localized: "\(income) came in today.")
            : String(localized: "\(income) came in on \(date): \(payday.days) days, today included.")
    }

    /// "£200 more income than the same days last month".
    func incomeChangeText(_ change: Int) -> String {
        let amount = MoneyFormatting.string(minorUnits: abs(change))
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(amount) more income than the same days last month.")
        case (false, true): return String(localized: "\(amount) less income than the same days last month.")
        case (true, false): return String(localized: "\(amount) more income than the month before.")
        case (false, false): return String(localized: "\(amount) less income than the month before.")
        }
    }

    /// "At 12 merchants, 3 more than the same days last month".
    var merchantCountText: String {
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
    var purchaseCountText: String {
        let count = model.purchaseCount == 1 ? String(localized: "1 purchase") : String(localized: "\(model.purchaseCount) purchases")
        guard let change = model.purchaseCountChange else { return count }
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(count), \(change) more than the same days last month")
        case (false, true): return String(localized: "\(count), \(-change) fewer than the same days last month")
        case (true, false): return String(localized: "\(count), \(change) more than the month before")
        case (false, false): return String(localized: "\(count), \(-change) fewer than the month before")
        }
    }

    func mostExpensiveDayText(_ day: DailySpend) -> String {
        let date = day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return String(localized: "Most spent in a day: \(MoneyFormatting.string(minorUnits: day.amountMinor)) on \(date).")
    }

    var largePurchasesText: String {
        let total = MoneyFormatting.string(minorUnits: model.largePurchases.totalMinor)
        let limit = MoneyFormatting.string(minorUnits: model.settings.largePaymentThresholdMinor)
        return model.largePurchases.count == 1
            ? String(localized: "1 payment of \(limit) or more, \(total).")
            : String(localized: "\(model.largePurchases.count) payments of \(limit) or more came to \(total).")
    }

    var smallPurchasesText: String {
        let total = MoneyFormatting.string(minorUnits: model.smallPurchases.totalMinor)
        let limit = MoneyFormatting.string(minorUnits: SpendingInsights.smallPurchaseLimitMinor)
        return model.smallPurchases.count == 1
            ? String(localized: "1 payment under \(limit), \(total).")
            : String(localized: "\(model.smallPurchases.count) payments under \(limit) came to \(total).")
    }

    func noSpendText(_ noSpend: NoSpendDays) -> String {
        let days = noSpend.count == 1 ? String(localized: "1 no-spend day") : String(localized: "\(noSpend.count) no-spend days")
        guard model.isCurrentMonth, noSpend.streak > 1 else { return days }
        return String(localized: "\(days), the last \(noSpend.streak) in a row.")
    }

    /// "£12 more than the same days last month".
    func categoryChangeText(_ spend: CategorySpend) -> String? {
        guard let change = model.changeMinor(for: spend) else { return nil }
        let amount = MoneyFormatting.string(minorUnits: abs(change))
        switch (change > 0, model.isCurrentMonth) {
        case (true, true): return String(localized: "\(amount) more than the same days last month")
        case (false, true): return String(localized: "\(amount) less than the same days last month")
        case (true, false): return String(localized: "\(amount) more than the month before")
        case (false, false): return String(localized: "\(amount) less than the month before")
        }
    }

    var categoryTotal: Int {
        model.byCategory.reduce(0) { $0 + $1.amountMinor }
    }

    /// "8% more than the same days last year", or nil without last year to compare with.
    var lastYearComparison: String? {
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
    var comparison: String? {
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
}
