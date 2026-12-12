import Foundation
import SharedModels

/// One screen of the recap story, in words.
struct MonthlyRecapSlide: Equatable, Identifiable {
    let page: MonthlyRecap.Page
    /// A decorative SF Symbol.
    let symbolName: String
    /// The small heading: "Top category".
    let kicker: String
    /// The line leading into the headline: "Most of it went on".
    let lead: String
    /// The big figure or name.
    let headline: String
    /// The sentence under it. It says in words whether the news is good; the tone only colours it.
    let detail: String
    let tone: Design.Tone

    var id: MonthlyRecap.Page { page }
}

/// The recap's wording, shared by the story and the banner.
struct MonthlyRecapText {
    let recap: MonthlyRecap

    /// "November".
    var monthName: String { recap.month.start.formatted(.dateTime.month(.wide)) }

    /// The month before: "October".
    var previousMonthName: String {
        SpendingInsights.previousMonth(before: recap.month).start.formatted(.dateTime.month(.wide))
    }

    /// "Your November recap".
    var title: String { String(localized: "Your \(monthName) recap") }

    /// The story's screens, in order.
    var slides: [MonthlyRecapSlide] {
        recap.pages.compactMap(slide)
    }

    func slide(_ page: MonthlyRecap.Page) -> MonthlyRecapSlide? {
        switch page {
        case .total: total
        case .topCategory: topCategory
        case .bestDay: bestDay
        case .streak: streak
        case .biggestChange: biggestChange
        }
    }

    private func money(_ minor: Int) -> String {
        MoneyFormatting.string(minorUnits: minor)
    }

    private var total: MonthlyRecapSlide? {
        let detail: String
        let tone: Design.Tone
        switch recap.changeFromPreviousMinor {
        case .none:
            detail = String(localized: "DayLedger doesn't have enough of \(previousMonthName) to compare it with.")
            tone = .neutral
        case .some(let change) where change < 0:
            detail = String(localized: "That's \(money(-change)) less than in \(previousMonthName).")
            tone = .positive
        case .some(let change) where change > 0:
            detail = String(localized: "That's \(money(change)) more than in \(previousMonthName).")
            tone = .warning
        case .some:
            detail = String(localized: "That's the same as in \(previousMonthName).")
            tone = .neutral
        }
        return MonthlyRecapSlide(page: .total, symbolName: "sterlingsign.circle",
                                 kicker: String(localized: "\(monthName) in review"),
                                 lead: String(localized: "You spent"), headline: money(recap.totalMinor),
                                 detail: detail, tone: tone)
    }

    private var topCategory: MonthlyRecapSlide? {
        guard let top = recap.topCategory else { return nil }
        let share = (recap.topCategoryShare ?? 0).formatted(.percent.precision(.fractionLength(0)))
        return MonthlyRecapSlide(page: .topCategory, symbolName: top.category.symbolName,
                                 kicker: String(localized: "Top category"),
                                 lead: String(localized: "Most of it went on"), headline: top.category.displayName,
                                 detail: String(localized: "\(money(top.amountMinor)), which is \(share) of the month."),
                                 tone: .accent)
    }

    private var bestDay: MonthlyRecapSlide? {
        guard let day = recap.bestDay else { return nil }
        var detail = String(localized: "Only \(money(day.amountMinor)) spent that day.")
        if recap.noSpendDays == 1 {
            detail += " " + String(localized: "And 1 day with no spending at all.")
        } else if recap.noSpendDays > 1 {
            detail += " " + String(localized: "And \(recap.noSpendDays) days with no spending at all.")
        }
        return MonthlyRecapSlide(page: .bestDay, symbolName: "leaf",
                                 kicker: String(localized: "Best day"),
                                 lead: String(localized: "Your lightest spending day was"),
                                 headline: day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                                 detail: detail, tone: .positive)
    }

    private var streak: MonthlyRecapSlide? {
        guard let streak = recap.streak else { return nil }
        let detail = switch streak.kind {
        case .withinAllowance: String(localized: "in a row within your daily allowance.")
        case .noSpend: String(localized: "in a row with nothing spent.")
        }
        return MonthlyRecapSlide(page: .streak, symbolName: "flame",
                                 kicker: String(localized: "Longest streak"),
                                 lead: String(localized: "Your longest run was"),
                                 headline: String(localized: "\(streak.days) days"),
                                 detail: detail, tone: .positive)
    }

    private var biggestChange: MonthlyRecapSlide? {
        guard let change = recap.biggestChange else { return nil }
        let amount = money(abs(change.changeMinor))
        let now = money(change.currentMinor)
        let before = money(change.previousMinor)
        let detail: String
        if change.previousMinor <= 0 {
            detail = String(localized: "\(now) in \(monthName), after nothing in \(previousMonthName).")
        } else if change.currentMinor <= 0 {
            detail = String(localized: "Nothing in \(monthName), after \(before) in \(previousMonthName).")
        } else if change.changeMinor > 0 {
            detail = String(localized: "\(amount) more than in \(previousMonthName): \(now), up from \(before).")
        } else {
            detail = String(localized: "\(amount) less than in \(previousMonthName): \(now), down from \(before).")
        }
        return MonthlyRecapSlide(page: .biggestChange, symbolName: change.changeMinor > 0 ? "arrow.up.right" : "arrow.down.right",
                                 kicker: String(localized: "Biggest change"),
                                 lead: String(localized: "The biggest change was in"),
                                 headline: change.category.displayName,
                                 detail: detail, tone: change.changeMinor > 0 ? .warning : .positive)
    }
}
