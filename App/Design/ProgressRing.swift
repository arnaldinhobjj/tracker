import SwiftUI

/// A circular progress indicator, optionally with content in the middle.
///
/// ```swift
/// ProgressRing("Groceries budget", progress: spent / budget, tone: .warning) {
///     Text("82%").font(.caption.weight(.semibold))
/// }
/// ```
///
/// VoiceOver reads the ring as one element: the label, then the progress as a percentage (or the
/// `valueDescription` if one is given). The ring grows with the reader's text size, and its fill
/// animates unless Reduce Motion is on. With `.progressRingFillsOnAppear()` it also fills up from
/// empty when it first appears (again, not with Reduce Motion).
struct ProgressRing<CenterContent: View>: View {
    private let label: Text
    private let fraction: Double
    private let tone: Design.Tone
    private let valueDescription: Text?
    private let centerContent: CenterContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.progressRingFillsOnAppear) private var fillsOnAppear
    @State private var hasAppeared = false
    @ScaledMetric private var diameter: CGFloat
    @ScaledMetric private var lineWidth: CGFloat

    /// - Parameters:
    ///   - label: What the ring measures, read by VoiceOver. Not drawn on screen.
    ///   - progress: From 0 (empty) to 1 (full). Values outside that range, and NaN, are clamped.
    ///   - tone: The colour of the filled part.
    ///   - diameter: The ring's width and height at the default text size.
    ///   - lineWidth: The ring's thickness at the default text size.
    ///   - valueDescription: Read by VoiceOver instead of the percentage, such as "£82 of £100".
    ///   - centerContent: Shown inside the ring. Hidden from VoiceOver, which reads the value instead.
    init(
        _ label: LocalizedStringKey,
        progress: Double,
        tone: Design.Tone = .accent,
        diameter: CGFloat = 64,
        lineWidth: CGFloat = 8,
        valueDescription: Text? = nil,
        @ViewBuilder centerContent: () -> CenterContent
    ) {
        self.init(
            label: Text(label), progress: progress, tone: tone, diameter: diameter, lineWidth: lineWidth,
            valueDescription: valueDescription, centerContent: centerContent())
    }

    /// A ring whose label is already localised (a category name, for example).
    init(
        verbatim label: some StringProtocol,
        progress: Double,
        tone: Design.Tone = .accent,
        diameter: CGFloat = 64,
        lineWidth: CGFloat = 8,
        valueDescription: Text? = nil,
        @ViewBuilder centerContent: () -> CenterContent
    ) {
        self.init(
            label: Text(verbatim: String(label)), progress: progress, tone: tone, diameter: diameter, lineWidth: lineWidth,
            valueDescription: valueDescription, centerContent: centerContent())
    }

    private init(
        label: Text, progress: Double, tone: Design.Tone, diameter: CGFloat, lineWidth: CGFloat,
        valueDescription: Text?, centerContent: CenterContent
    ) {
        self.label = label
        self.fraction = ProgressRingMath.clamped(progress)
        self.tone = tone
        self.valueDescription = valueDescription
        self.centerContent = centerContent
        _diameter = ScaledMetric(wrappedValue: diameter, relativeTo: .body)
        _lineWidth = ScaledMetric(wrappedValue: lineWidth, relativeTo: .body)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Design.Palette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: drawnFraction)
                .stroke(tone.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                // Start at 12 o'clock and fill clockwise.
                .rotationEffect(.degrees(-90))
                .animation(Design.Motion.animation(Design.Motion.ring, reduceMotion: reduceMotion), value: drawnFraction)
            centerContent
                .padding(lineWidth + Design.Spacing.xs)
        }
        // Keep the stroke inside the frame so neighbouring views are not overlapped.
        .padding(lineWidth / 2)
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueDescription ?? Text(verbatim: ProgressRingMath.percentText(fraction)))
        .onAppear { hasAppeared = true }
    }

    /// The part drawn filled: empty until the ring has appeared, when it fills on appear.
    /// VoiceOver always reads the real value.
    private var drawnFraction: Double {
        ProgressRingMath.drawnFraction(fraction, fillsOnAppear: fillsOnAppear, hasAppeared: hasAppeared, reduceMotion: reduceMotion)
    }
}

private struct ProgressRingFillsOnAppearKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether progress rings fill up from empty when they first appear.
    var progressRingFillsOnAppear: Bool {
        get { self[ProgressRingFillsOnAppearKey.self] }
        set { self[ProgressRingFillsOnAppearKey.self] = newValue }
    }
}

extension View {
    /// Progress rings inside fill up from empty when they first appear, instead of appearing
    /// full. Use it for a ring that is the centre of a screen, not for rows of a list (which
    /// appear again each time they scroll into view). Nothing moves with Reduce Motion on.
    func progressRingFillsOnAppear(_ fills: Bool = true) -> some View {
        environment(\.progressRingFillsOnAppear, fills)
    }
}

extension ProgressRing where CenterContent == EmptyView {
    /// A ring with nothing in the middle.
    init(
        _ label: LocalizedStringKey,
        progress: Double,
        tone: Design.Tone = .accent,
        diameter: CGFloat = 64,
        lineWidth: CGFloat = 8,
        valueDescription: Text? = nil
    ) {
        self.init(
            label, progress: progress, tone: tone, diameter: diameter, lineWidth: lineWidth,
            valueDescription: valueDescription, centerContent: { EmptyView() })
    }

    /// A ring with nothing in the middle, whose label is already localised.
    init(
        verbatim label: some StringProtocol,
        progress: Double,
        tone: Design.Tone = .accent,
        diameter: CGFloat = 64,
        lineWidth: CGFloat = 8,
        valueDescription: Text? = nil
    ) {
        self.init(
            verbatim: label, progress: progress, tone: tone, diameter: diameter, lineWidth: lineWidth,
            valueDescription: valueDescription, centerContent: { EmptyView() })
    }
}

/// The ring's arithmetic, kept apart from the generic view so it can be called and tested directly.
enum ProgressRingMath {
    /// `progress` limited to 0...1. NaN counts as 0.
    static func clamped(_ progress: Double) -> Double {
        guard !progress.isNaN else { return 0 }
        return min(max(progress, 0), 1)
    }

    /// The part of the ring to draw filled. A ring that fills on appear starts empty, unless
    /// Reduce Motion is on: then it shows its value straight away.
    static func drawnFraction(_ fraction: Double, fillsOnAppear: Bool, hasAppeared: Bool, reduceMotion: Bool) -> Double {
        fillsOnAppear && !hasAppeared && !reduceMotion ? 0 : clamped(fraction)
    }

    /// A whole-number percentage in the reader's locale, such as "82%".
    static func percentText(_ fraction: Double) -> String {
        clamped(fraction).formatted(.percent.precision(.fractionLength(0)))
    }
}

#if DEBUG
private struct ProgressRingPreview: View {
    @State private var progress = 0.82

    var body: some View {
        ScrollView {
            VStack(spacing: Design.Spacing.xl) {
                HStack(spacing: Design.Spacing.xl) {
                    ProgressRing(verbatim: "Empty", progress: 0)
                    ProgressRing(verbatim: "Groceries budget", progress: 0.45, tone: .positive)
                    ProgressRing(verbatim: "Eating out budget", progress: 0.9, tone: .warning)
                    ProgressRing(verbatim: "Transport budget", progress: 1.4, tone: .negative)
                }
                ProgressRing(
                    verbatim: "Monthly budget", progress: progress, diameter: 140, lineWidth: 14,
                    valueDescription: Text(verbatim: "£1,230 of £1,500")
                ) {
                    VStack(spacing: Design.Spacing.xxs) {
                        Text(verbatim: ProgressRingMath.percentText(progress))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text(verbatim: "of budget")
                            .font(.caption)
                            .foregroundStyle(Design.Palette.textSecondary)
                    }
                    .minimumScaleFactor(0.6)
                }
                Slider(value: $progress, in: 0...1)
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
    }
}

#Preview("Progress ring, light") {
    ProgressRingPreview()
}

#Preview("Progress ring, dark") {
    ProgressRingPreview().preferredColorScheme(.dark)
}

#Preview("Progress ring, large text") {
    ProgressRingPreview().dynamicTypeSize(.accessibility2)
}
#endif
