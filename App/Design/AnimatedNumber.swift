import SharedModels
import SwiftUI

extension View {
    /// Rolls the digits of a number to its new value when `value` changes, as in "£300.00" to
    /// "£350.00". Apply it to the `Text` showing the number. With Reduce Motion on, the new
    /// number simply replaces the old one.
    func animatedNumber<Value: Equatable>(_ value: Value) -> some View {
        modifier(AnimatedNumberModifier(value: value))
    }

    /// `animatedNumber` for an amount of money: shown as "••••" while amounts are hidden
    /// (Today's eye button), and read by VoiceOver as "Hidden amount". Apply it to the `Text`
    /// showing the amount, before `.font(...)`.
    func animatedAmount<Value: Equatable>(_ value: Value) -> some View {
        discreetAmount().animatedNumber(value)
    }

    /// Animates a change of content in place (a row's category, for example) when `value`
    /// changes. Nothing moves with Reduce Motion on.
    func animatedContentChange<Value: Equatable>(_ value: Value) -> some View {
        modifier(AnimatedContentModifier(value: value))
    }
}

private struct AnimatedNumberModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While amounts are hidden there are no digits to roll, and the switch to and from the dots
    /// shouldn't roll either.
    @Environment(\.hidesAmounts) private var hidesAmounts

    func body(content: Content) -> some View {
        let still = reduceMotion || hidesAmounts
        content
            .contentTransition(still ? .identity : .numericText())
            .animation(Design.Motion.animation(Design.Motion.number, reduceMotion: still), value: value)
    }
}

private struct AnimatedContentModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .animation(Design.Motion.animation(Design.Motion.content, reduceMotion: reduceMotion), value: value)
    }
}

#if DEBUG
private struct AnimatedNumberPreview: View {
    @State private var pence = 30_000

    var body: some View {
        VStack(spacing: Design.Spacing.xl) {
            Text(verbatim: MoneyFormatting.string(minorUnits: pence))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                .animatedNumber(pence)
            Button(String("Add £50")) { pence += 5_000 }
        }
        .padding(Design.Spacing.lg)
    }
}

#Preview("Animated number") {
    AnimatedNumberPreview()
}
#endif
