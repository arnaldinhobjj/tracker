import SharedModels
import SwiftUI

/// Last month as a full-screen story: one figure per screen, swiped through (or stepped through
/// with the buttons, which is how VoiceOver and Switch Control move).
struct MonthlyRecapStoryView: View {
    private let text: MonthlyRecapText
    private let slides: [MonthlyRecapSlide]
    @State private var index = 0
    /// Which way the last move went, so the next screen slides in from the right side.
    @State private var movedForward = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(recap: MonthlyRecap) {
        text = MonthlyRecapText(recap: recap)
        slides = text.slides
    }

    private var slide: MonthlyRecapSlide? { slides.indices.contains(index) ? slides[index] : nil }
    private var isLast: Bool { index >= slides.count - 1 }
    /// The screen on show as a share card (no amounts). Nil with sample data, which is never shared.
    private var shareCard: ShareCardContent? {
        slide.flatMap { ShareCardContent.recap(text.recap, page: $0.page, isSampleData: SampleDataMode.isActive()) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let slide {
                MonthlyRecapSlideView(slide: slide)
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
            .accessibilityLabel("Recap progress")
            .accessibilityValue("Screen \(index + 1) of \(slides.count)")

            HStack {
                Text(text.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Design.Palette.textSecondary)
                Spacer(minLength: Design.Spacing.sm)
                if let shareCard {
                    ShareCardButton(content: shareCard, identifier: "shareRecapPage")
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
                .accessibilityLabel("Close recap")
                .accessibilityIdentifier("closeMonthlyRecap")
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
                    .accessibilityIdentifier("recapBack")
            }
            Spacer(minLength: 0)
            Button {
                if isLast { dismiss() } else { move(by: 1) }
            } label: {
                isLast ? Text("Done") : Text("Next")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("recapNext")
        }
        .controlSize(.large)
        .padding(.horizontal, Design.Spacing.lg)
        .padding(.vertical, Design.Spacing.md)
    }

    /// The screen background with a wash of the slide's tone, so each screen has its own mood
    /// while text keeps the contrast of the standard backgrounds.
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

/// One screen: a symbol, then the sentence it stands for, read by VoiceOver as one element.
private struct MonthlyRecapSlideView: View {
    let slide: MonthlyRecapSlide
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
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Design.Spacing.xl)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("recapPage.\(slide.page.rawValue)")
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

#if DEBUG
#Preview("Recap story") {
    let calendar = Calendar.current
    let now = Date()
    let month = MonthlyRecapOffer.recapMonth(now: now)
    let recap = MonthlyRecap.make(from: SampleData.transactions(asOf: now), budgets: SampleData.budgets, month: month)
        ?? MonthlyRecap(month: month, totalMinor: 123_456, previousTotalMinor: 140_000,
                        topCategory: CategorySpend(category: .groceries, amountMinor: 32_000),
                        bestDay: DailySpend(day: calendar.startOfDay(for: month.start), amountMinor: 340), noSpendDays: 3,
                        streak: .init(kind: .withinAllowance, days: 6),
                        biggestChange: CategoryChange(category: .eatingOut, currentMinor: 9_000, previousMinor: 14_000))
    return MonthlyRecapStoryView(recap: recap)
}
#endif
