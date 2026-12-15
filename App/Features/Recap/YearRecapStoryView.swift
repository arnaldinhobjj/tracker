import SharedModels
import SwiftUI

/// One screen of the year story, in words.
struct YearRecapSlide: Equatable, Identifiable {
    /// A line of a top-three list: "Groceries" and "£1,234.00 · 28%".
    struct Row: Equatable, Identifiable {
        let title: String
        let value: String
        var id: String { title }
    }

    let page: YearRecap.Page
    /// A decorative SF Symbol.
    let symbolName: String
    /// The small heading: "Top categories".
    let kicker: String
    /// The line leading into the headline: "Most of it went on".
    let lead: String
    /// The big figure or name.
    let headline: String
    /// The sentence under it. It says in words whether the news is good; the tone only colours it.
    let detail: String
    let tone: Design.Tone
    /// The top three, when the screen is a list.
    var rows: [Row] = []

    var id: YearRecap.Page { page }
}

/// The year story's wording, shared by the story, the banner and the Insights row.
struct YearRecapText {
    let recap: YearRecap

    /// "2026" (no thousands separator).
    var yearName: String { String(recap.year) }
    /// "2025".
    var previousYearName: String { String(recap.year - 1) }

    /// "Your 2026 in review".
    var title: String { String(localized: "Your \(yearName) in review") }

    /// The story's screens, in order.
    var slides: [YearRecapSlide] {
        recap.pages.compactMap(slide)
    }

    func slide(_ page: YearRecap.Page) -> YearRecapSlide? {
        switch page {
        case .total: total
        case .topCategories: topCategories
        case .topMerchants: topMerchants
        case .months: months
        case .streak: streak
        case .noSpendDays: noSpendDays
        case .payments: payments
        }
    }

    private func money(_ minor: Int) -> String {
        MoneyFormatting.string(minorUnits: minor)
    }

    private func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }

    private func monthName(_ month: Date) -> String {
        month.formatted(.dateTime.month(.wide))
    }

    private var total: YearRecapSlide {
        let comparison: String
        let tone: Design.Tone
        switch recap.changeFromPreviousMinor {
        case .none:
            comparison = String(localized: "DayLedger doesn't have enough of \(previousYearName) to compare it with.")
            tone = .neutral
        case .some(let change) where change < 0:
            comparison = recap.isWholeYear
                ? String(localized: "That's \(money(-change)) less than in \(previousYearName).")
                : String(localized: "That's \(money(-change)) less than over the same dates in \(previousYearName).")
            tone = .positive
        case .some(let change) where change > 0:
            comparison = recap.isWholeYear
                ? String(localized: "That's \(money(change)) more than in \(previousYearName).")
                : String(localized: "That's \(money(change)) more than over the same dates in \(previousYearName).")
            tone = .warning
        case .some:
            comparison = String(localized: "That's the same as in \(previousYearName).")
            tone = .neutral
        }
        let detail = recap.isWholeYear ? comparison : String(localized: "So far this year.") + " " + comparison
        return YearRecapSlide(page: .total, symbolName: "sterlingsign.circle",
                              kicker: String(localized: "\(yearName) in review"),
                              lead: String(localized: "You spent"), headline: money(recap.totalMinor),
                              detail: detail, tone: tone)
    }

    private var topCategories: YearRecapSlide? {
        guard let top = recap.topCategories.first else { return nil }
        let share = percent(recap.share(of: top))
        return YearRecapSlide(page: .topCategories, symbolName: top.category.symbolName,
                              kicker: String(localized: "Top categories"),
                              lead: String(localized: "Most of it went on"), headline: top.category.displayName,
                              detail: String(localized: "\(money(top.amountMinor)), which is \(share) of the year."),
                              tone: .accent,
                              rows: recap.topCategories.map { category in
                                  YearRecapSlide.Row(title: category.category.displayName,
                                                     value: "\(money(category.amountMinor)) · \(percent(recap.share(of: category)))")
                              })
    }

    private var topMerchants: YearRecapSlide? {
        guard let top = recap.topMerchants.first else { return nil }
        let detail = top.paymentCount == 1
            ? String(localized: "\(money(top.amountMinor)) in 1 payment.")
            : String(localized: "\(money(top.amountMinor)) over \(top.paymentCount) payments.")
        return YearRecapSlide(page: .topMerchants, symbolName: "storefront",
                              kicker: String(localized: "Top places"),
                              lead: String(localized: "You spent the most at"), headline: top.merchant,
                              detail: detail, tone: .accent,
                              rows: recap.topMerchants.map { merchant in
                                  YearRecapSlide.Row(title: merchant.merchant, value: money(merchant.amountMinor))
                              })
    }

    private var months: YearRecapSlide? {
        guard let biggest = recap.biggestMonth, let quietest = recap.quietestMonth else { return nil }
        let quietestName = monthName(quietest.month)
        return YearRecapSlide(page: .months, symbolName: "calendar",
                              kicker: String(localized: "Biggest month"),
                              lead: String(localized: "Your biggest month was"), headline: monthName(biggest.month),
                              detail: String(localized: "\(money(biggest.amountMinor)). The quietest was \(quietestName), at \(money(quietest.amountMinor))."),
                              tone: .neutral)
    }

    private var streak: YearRecapSlide? {
        guard let streak = recap.streak else { return nil }
        let detail = switch streak.kind {
        case .withinAllowance: String(localized: "in a row within your daily allowance.")
        case .noSpend: String(localized: "in a row with nothing spent.")
        }
        return YearRecapSlide(page: .streak, symbolName: "flame",
                              kicker: String(localized: "Longest streak"),
                              lead: String(localized: "Your longest run was"),
                              headline: StreakCardText.days(streak.days),
                              detail: detail, tone: .positive)
    }

    private var noSpendDays: YearRecapSlide? {
        guard recap.noSpendDays > 0 else { return nil }
        return YearRecapSlide(page: .noSpendDays, symbolName: "leaf",
                              kicker: String(localized: "No-spend days"),
                              lead: String(localized: "You had"),
                              headline: StreakCardText.days(recap.noSpendDays),
                              detail: String(localized: "with nothing spent at all."), tone: .positive)
    }

    private var payments: YearRecapSlide? {
        guard recap.paymentCount > 0 else { return nil }
        let average = money(Int((Double(recap.totalMinor) / Double(recap.paymentCount)).rounded()))
        return YearRecapSlide(page: .payments, symbolName: "creditcard",
                              kicker: String(localized: "Payments"),
                              lead: String(localized: "DayLedger tracked"),
                              headline: ShareCardText.paymentsLine(recap.paymentCount),
                              detail: String(localized: "An average of \(average) each."), tone: .neutral)
    }
}

/// The year as a full-screen story, in the monthly recap's style: one figure per screen, swiped
/// through (or stepped through with the buttons, which is how VoiceOver and Switch Control move).
struct YearRecapStoryView: View {
    private let text: YearRecapText
    private let slides: [YearRecapSlide]
    @State private var index = 0
    /// Which way the last move went, so the next screen slides in from the right side.
    @State private var movedForward = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Made-up transactions (UI tests): nothing to share.
    private let isSampleData: Bool

    init(recap: YearRecap, isSampleData: Bool = false) {
        text = YearRecapText(recap: recap)
        slides = text.slides
        self.isSampleData = isSampleData
    }

    private var slide: YearRecapSlide? { slides.indices.contains(index) ? slides[index] : nil }
    private var isLast: Bool { index >= slides.count - 1 }
    /// The screen on show as a share card (no amounts, no merchants). Nil with sample data.
    private var shareCard: YearRecapShareContent? {
        let isSample = isSampleData || SampleDataMode.isActive()
        return slide.flatMap { YearRecapShareContent.page(text.recap, $0.page, isSampleData: isSample) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let slide {
                YearRecapSlideView(slide: slide)
                    .id(slide.page)
                    .transition(transition)
            }
            footer
        }
        .background { backdrop.ignoresSafeArea() }
        .contentShape(Rectangle())
        // Alongside the page's own scrolling (large text can make a screen taller than the display).
        .simultaneousGesture(swipe)
        .accessibilityAction(.escape) { dismiss() }
    }

    // MARK: Pieces

    private var header: some View {
        VStack(spacing: Design.Spacing.sm) {
            HStack(spacing: Design.Spacing.xs) {
                ForEach(slides.indices, id: \.self) { position in
                    Capsule()
                        .fill(position <= index ? Design.Palette.accent : Design.Palette.track)
                        .frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Year in review progress")
            .accessibilityValue("Screen \(index + 1) of \(slides.count)")

            HStack {
                Text(text.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Design.Palette.textSecondary)
                Spacer(minLength: Design.Spacing.sm)
                if let shareCard {
                    ShareCardButton(year: shareCard, identifier: "shareYearRecapPage")
                        .foregroundStyle(Design.Palette.textPrimary)
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Design.Palette.textPrimary)
                        .frame(width: Design.Size.minimumTapTarget, height: Design.Size.minimumTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close year in review")
                .accessibilityIdentifier("closeYearRecap")
            }
        }
        .padding(.horizontal, Design.Spacing.lg)
        .padding(.top, Design.Spacing.sm)
    }

    private var footer: some View {
        HStack(spacing: Design.Spacing.md) {
            if index > 0 {
                Button("Back") { move(by: -1) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("yearRecapBack")
            }
            Spacer(minLength: 0)
            Button {
                if isLast { dismiss() } else { move(by: 1) }
            } label: {
                isLast ? Text("Done") : Text("Next")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("yearRecapNext")
        }
        .controlSize(.large)
        .padding(.horizontal, Design.Spacing.lg)
        .padding(.vertical, Design.Spacing.md)
    }

    /// The screen background with a wash of the slide's tone.
    private var backdrop: some View {
        ZStack {
            Design.Palette.screenBackground
            LinearGradient(colors: [(slide?.tone ?? .accent).color.opacity(0.14), .clear],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: movedForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: movedForward ? .leading : .trailing).combined(with: .opacity))
    }

    // MARK: Moving

    /// Left for the next screen, right for the one before. (No swipe down to close: a screen
    /// can scroll at large text sizes, and scrolling back up must not close the story.)
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                if abs(horizontal) > abs(vertical), abs(horizontal) > 40 {
                    move(by: horizontal < 0 ? 1 : -1)
                }
            }
    }

    private func move(by step: Int) {
        let target = index + step
        guard slides.indices.contains(target) else { return }
        movedForward = step > 0
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy) {
            index = target
        }
    }
}

/// One screen: a symbol, the sentence it stands for and, for the top threes, the list. Read by
/// VoiceOver as one element.
private struct YearRecapSlideView: View {
    let slide: YearRecapSlide
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 88

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: Design.Spacing.lg) {
                    Image(systemName: slide.symbolName)
                        .font(.system(size: symbolSize * 0.45, weight: .semibold))
                        .foregroundStyle(slide.tone == .neutral ? Design.Palette.accent : slide.tone.color)
                        .frame(width: symbolSize, height: symbolSize)
                        .background(Design.Palette.cardBackground, in: Circle())
                        .accessibilityHidden(true)

                    Text(slide.kicker)
                        .font(.subheadline.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(Design.Palette.textSecondary)

                    VStack(spacing: Design.Spacing.sm) {
                        Text(slide.lead)
                            .font(.title3)
                            .foregroundStyle(Design.Palette.textPrimary)
                        Text(slide.headline)
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .foregroundStyle(Design.Palette.textPrimary)
                            .minimumScaleFactor(0.6)
                        Text(slide.detail)
                            .font(.body)
                            .foregroundStyle(slide.tone == .neutral ? Design.Palette.textSecondary : slide.tone.color)
                    }

                    if !slide.rows.isEmpty {
                        rows
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Design.Spacing.xl)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("yearRecapPage.\(slide.page.rawValue)")
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The top three, numbered, on a card.
    private var rows: some View {
        VStack(spacing: Design.Spacing.sm) {
            ForEach(Array(slide.rows.enumerated()), id: \.element.id) { position, row in
                AdaptiveFigureStack {
                    HStack(spacing: Design.Spacing.sm) {
                        Text(verbatim: "\(position + 1)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Design.Palette.accent)
                        Text(row.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Design.Palette.textPrimary)
                    }
                } trailing: {
                    Text(row.value)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(Design.Spacing.lg)
        .background(Design.Palette.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension View {
    /// The year story, full screen, while `model` says it is open. Nothing without a model.
    func yearRecapStory(_ model: YearRecapModel?) -> some View {
        fullScreenCover(isPresented: Binding(get: { model?.isShowingStory ?? false },
                                             set: { model?.isShowingStory = $0 })) {
            if let recap = model?.recap {
                YearRecapStoryView(recap: recap, isSampleData: model?.usesSampleData ?? false)
            }
        }
    }
}

#if DEBUG
#Preview("Year in review") {
    let now = Date()
    let calendar = Calendar.current
    let year = YearRecapModel.sampleYear(now: now, calendar: calendar)
    let recap = YearRecap.make(from: SampleData.transactions(asOf: now, days: YearRecapModel.sampleDays),
                               budgets: SampleData.budgets, year: year, now: now)
        ?? YearRecap(year: 2026, period: year, isWholeYear: true, totalMinor: 1_234_567, previousTotalMinor: 1_300_000,
                     topCategories: [CategorySpend(category: .groceries, amountMinor: 320_000)],
                     topMerchants: [MerchantSpend(merchant: "Tesco", amountMinor: 210_000, paymentCount: 52)],
                     noSpendDays: 40, paymentCount: 900)
    return YearRecapStoryView(recap: recap)
}
#endif
