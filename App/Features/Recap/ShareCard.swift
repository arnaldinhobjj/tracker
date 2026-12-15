import SharedModels
import SwiftUI

/// The words on a share card. First person, because the person sharing it is talking about
/// themselves. Only what `ShareCardContent` holds can appear: percentages, day counts, category
/// names and dates, never an amount, a merchant or a balance.
struct ShareCardText: Equatable {
    /// The small heading: "November in review".
    let kicker: String
    /// A decorative SF Symbol.
    let symbolName: String
    /// The line leading into the headline: "I spent".
    let lead: String
    /// The big figure or name: "13% less".
    let headline: String
    /// The sentence under it: "than in October."
    let detail: String
    /// An extra line in small type, when there is one: "4 days with no spending".
    let footnote: String?

    init(_ content: ShareCardContent) {
        switch content {
        case .monthTotal(let month, let change, let noSpendDays):
            let name = Self.monthName(month)
            let previous = Self.monthName(SpendingInsights.previousMonth(before: month))
            kicker = String(localized: "\(name) in review")
            footnote = Self.noSpendLine(noSpendDays)
            switch change {
            case .none:
                symbolName = "calendar"
                lead = String(localized: "I tracked")
                headline = name
                detail = String(localized: "day by day.")
            case .some(let percent) where percent < 0:
                symbolName = "chart.line.downtrend.xyaxis"
                lead = String(localized: "I spent")
                headline = String(localized: "\(-percent)% less")
                detail = String(localized: "than in \(previous).")
            case .some(let percent) where percent > 0:
                symbolName = "chart.line.uptrend.xyaxis"
                lead = String(localized: "I spent")
                headline = String(localized: "\(percent)% more")
                detail = String(localized: "than in \(previous).")
            case .some:
                symbolName = "equal.circle"
                lead = String(localized: "I spent")
                headline = String(localized: "The same")
                detail = String(localized: "as in \(previous).")
            }

        case .topCategory(let month, let category, let share):
            kicker = String(localized: "Top category")
            symbolName = category.symbolName
            lead = String(localized: "Most of my spending went on")
            headline = category.displayName
            detail = String(localized: "\(share)% of \(Self.monthName(month)).")
            footnote = nil

        case .bestDay(_, let day, let noSpendDays):
            kicker = String(localized: "Best day")
            symbolName = "leaf"
            lead = String(localized: "My lightest spending day was")
            headline = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            detail = String(localized: "Small days add up.")
            footnote = Self.noSpendLine(noSpendDays)

        case .monthStreak(let month, let kind, let days):
            kicker = String(localized: "Longest streak in \(Self.monthName(month))")
            symbolName = "flame"
            lead = String(localized: "My longest run was")
            headline = StreakCardText.days(days)
            detail = switch kind {
            case .withinAllowance: String(localized: "in a row within my daily allowance.")
            case .noSpend: String(localized: "in a row with nothing spent.")
            }
            footnote = nil

        case .biggestChange(let month, let category, let change):
            let previous = Self.monthName(SpendingInsights.previousMonth(before: month))
            kicker = String(localized: "Biggest change")
            symbolName = (change ?? 1) > 0 ? "arrow.up.right" : "arrow.down.right"
            lead = String(localized: "The biggest change was in")
            headline = category.displayName
            detail = switch change {
            case .none: String(localized: "New in \(Self.monthName(month)).")
            case .some(let percent) where percent < 0: String(localized: "\(-percent)% less than in \(previous).")
            case .some(let percent): String(localized: "\(percent)% more than in \(previous).")
            }
            footnote = nil

        case .streak(let current, let best, let earned, let badgeCount):
            kicker = String(localized: "Under-budget streak")
            symbolName = "flame.fill"
            if current > 0 {
                lead = String(localized: "I've stayed within my daily allowance for")
                headline = StreakCardText.days(current)
                detail = current >= best ? String(localized: "in a row. My best run yet.")
                                         : String(localized: "in a row. Best: \(StreakCardText.days(best)).")
            } else {
                lead = String(localized: "My best run within my daily allowance is")
                headline = StreakCardText.days(best)
                detail = String(localized: "in a row.")
            }
            footnote = String(localized: "\(earned) of \(badgeCount) badges earned")
        }
    }

    /// A screen of the year story. Same privacy rule: `YearRecapShareContent` holds no amounts.
    init(year content: YearRecapShareContent) {
        let year = String(content.year)
        let previous = String(content.year - 1)
        let reviewKicker = String(localized: "\(year) in review")
        switch content {
        case .total(_, let change, let paymentCount):
            kicker = reviewKicker
            footnote = paymentCount > 0 ? Self.paymentsLine(paymentCount) : nil
            switch change {
            case .none:
                symbolName = "calendar"
                lead = String(localized: "I tracked")
                headline = year
                detail = String(localized: "day by day.")
            case .some(let percent) where percent < 0:
                symbolName = "chart.line.downtrend.xyaxis"
                lead = String(localized: "I spent")
                headline = String(localized: "\(-percent)% less")
                detail = String(localized: "than in \(previous).")
            case .some(let percent) where percent > 0:
                symbolName = "chart.line.uptrend.xyaxis"
                lead = String(localized: "I spent")
                headline = String(localized: "\(percent)% more")
                detail = String(localized: "than in \(previous).")
            case .some:
                symbolName = "equal.circle"
                lead = String(localized: "I spent")
                headline = String(localized: "The same")
                detail = String(localized: "as in \(previous).")
            }

        case .topCategories(_, let categories, let shares):
            kicker = String(localized: "Top categories of \(year)")
            symbolName = categories.first?.symbolName ?? "chart.pie"
            lead = String(localized: "Most of my spending went on")
            headline = categories.first?.displayName ?? ""
            let firstShare = shares.first ?? 0
            detail = String(localized: "\(firstShare)% of my year.")
            let others = zip(categories, shares).dropFirst().map { category, share in
                String(localized: "\(category.displayName) (\(share)%)")
            }
            footnote = others.isEmpty ? nil : String(localized: "Then \(others.formatted(.list(type: .and))).")

        case .months(_, let biggest, let quietest):
            kicker = reviewKicker
            symbolName = "calendar"
            lead = String(localized: "My biggest month was")
            headline = biggest.formatted(.dateTime.month(.wide))
            let quietestName = quietest.formatted(.dateTime.month(.wide))
            detail = String(localized: "The quietest was \(quietestName).")
            footnote = nil

        case .streak(_, let kind, let days):
            kicker = String(localized: "Longest streak of \(year)")
            symbolName = "flame"
            lead = String(localized: "My longest run was")
            headline = StreakCardText.days(days)
            detail = switch kind {
            case .withinAllowance: String(localized: "in a row within my daily allowance.")
            case .noSpend: String(localized: "in a row with nothing spent.")
            }
            footnote = nil

        case .noSpendDays(_, let days):
            kicker = reviewKicker
            symbolName = "leaf"
            lead = String(localized: "I had")
            headline = StreakCardText.days(days)
            detail = String(localized: "with no spending at all.")
            footnote = nil

        case .payments(_, let count):
            kicker = reviewKicker
            symbolName = "creditcard"
            lead = String(localized: "I tracked")
            headline = Self.paymentsLine(count)
            detail = String(localized: "day by day.")
            footnote = nil
        }
    }

    /// "1 payment", "312 payments".
    static func paymentsLine(_ count: Int) -> String {
        count == 1 ? String(localized: "1 payment") : String(localized: "\(count) payments")
    }

    /// The title of the share sheet's preview for a year story screen.
    static func shareTitle(year content: YearRecapShareContent) -> String {
        let year = String(content.year)
        return String(localized: "My \(year) on DayLedger")
    }

    /// The title of the share sheet's preview.
    static func shareTitle(_ content: ShareCardContent) -> String {
        if let month = content.month { return String(localized: "My \(monthName(month)) on DayLedger") }
        return String(localized: "My DayLedger streak")
    }

    private static func monthName(_ month: DateInterval) -> String {
        month.start.formatted(.dateTime.month(.wide))
    }

    private static func noSpendLine(_ days: Int) -> String? {
        switch days {
        case ..<1: nil
        case 1: String(localized: "1 day with no spending at all")
        default: String(localized: "\(days) days with no spending at all")
        }
    }
}

/// The image that is shared: one figure on a dark card with small DayLedger branding. Drawn at a
/// fixed size and text size so every shared image looks the same, whatever the phone's settings.
struct ShareCard: View {
    let text: ShareCardText

    /// Points; rendered at 3x, this is 1080 by 1350 pixels (a 4:5 portrait post).
    static let size = CGSize(width: 360, height: 450)

    init(content: ShareCardContent) {
        text = ShareCardText(content)
    }

    init(year content: YearRecapShareContent) {
        text = ShareCardText(year: content)
    }

    init(text: ShareCardText) {
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.lg) {
            Text(text.kicker)
                .font(.subheadline.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Spacer(minLength: 0)

            Image(systemName: text.symbolName)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Design.Palette.accent)
                .frame(width: 64, height: 64)
                .background(.white.opacity(0.1), in: Circle())

            VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                Text(text.lead)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.85))
                Text(text.headline)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                Text(text.detail)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.85))
                if let footnote = text.footnote {
                    Text(footnote)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack(spacing: Design.Spacing.xs) {
                Image(systemName: "book.closed.fill")
                    .foregroundStyle(Design.Palette.accent)
                Text(verbatim: "DayLedger")
                    .fontWeight(.semibold)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .font(.footnote)
        }
        .padding(Design.Spacing.xl)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .background {
            ZStack {
                Color(white: 0.08)
                RadialGradient(colors: [Design.Palette.accent.opacity(0.45), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: Self.size.width)
            }
        }
        .environment(\.dynamicTypeSize, .large)
        .environment(\.colorScheme, .dark)
    }

    /// The card as an image to share. Nil if it could not be drawn.
    @MainActor
    static func image(for text: ShareCardText) -> Image? {
        let renderer = ImageRenderer(content: ShareCard(text: text))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// A share button for a card: the image is drawn when the button appears (and again when the card
/// changes), then handed to the share sheet.
struct ShareCardButton: View {
    /// What the card says.
    let text: ShareCardText
    /// The title of the share sheet's preview.
    let title: String
    /// For UI tests.
    let identifier: String

    @State private var image: Image?
    @State private var drawnFor: ShareCardText?

    init(content: ShareCardContent, identifier: String) {
        text = ShareCardText(content)
        title = ShareCardText.shareTitle(content)
        self.identifier = identifier
    }

    init(year content: YearRecapShareContent, identifier: String) {
        text = ShareCardText(year: content)
        title = ShareCardText.shareTitle(year: content)
        self.identifier = identifier
    }

    var body: some View {
        Group {
            if let image, drawnFor == text {
                ShareLink(item: image, preview: SharePreview(title, image: image)) {
                    label
                }
            } else {
                // Shown for the moment it takes to draw the image.
                Button {} label: { label }
                    .disabled(true)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Share")
        .accessibilityHint("Shares an image with percentages and days only, no amounts")
        .accessibilityIdentifier(identifier)
        .task(id: text) {
            image = ShareCard.image(for: text)
            drawnFor = text
        }
    }

    private var label: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.body.weight(.semibold))
            .frame(width: Design.Size.minimumTapTarget, height: Design.Size.minimumTapTarget)
            .contentShape(Rectangle())
    }
}

#if DEBUG
#Preview("Share cards") {
    let month = MonthlyRecapOffer.recapMonth(now: Date())
    return ScrollView {
        VStack(spacing: Design.Spacing.lg) {
            ShareCard(content: .monthTotal(month: month, changePercent: -13, noSpendDays: 4))
            ShareCard(content: .topCategory(month: month, category: .groceries, sharePercent: 33))
            ShareCard(content: .biggestChange(month: month, category: .eatingOut, changePercent: nil))
            ShareCard(content: .streak(currentDays: 12, bestDays: 34, badgesEarned: 1, badgeCount: 3))
            ShareCard(year: .topCategories(year: 2026, categories: [.groceries, .eatingOut, .transport],
                                           sharePercents: [28, 14, 9]))
        }
        .padding()
    }
}
#endif
