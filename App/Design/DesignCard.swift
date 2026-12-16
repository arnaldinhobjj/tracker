import SwiftUI

/// A rounded surface that groups related content.
///
/// ```swift
/// DesignCard {
///     Text("Spent this month")
///     Text(total).font(.title2)
/// }
/// ```
///
/// The card does not change how VoiceOver reads its content: each child stays its own element, so
/// buttons inside still work. To have a card read as one item, add
/// `.accessibilityElement(children: .combine)` where it is used.
struct DesignCard<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    /// - Parameters:
    ///   - padding: Space between the card's edge and its content, before text-size scaling.
    ///   - content: The card's content, laid out top to bottom and leading-aligned.
    init(padding: CGFloat = Design.Spacing.lg, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .designCard(padding: padding)
    }
}

/// The card surface as a modifier, for content that brings its own layout.
struct DesignCardStyle: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric private var padding: CGFloat

    init(padding: CGFloat = Design.Spacing.lg) {
        _padding = ScaledMetric(wrappedValue: padding, relativeTo: .body)
    }

    func body(content: Content) -> some View {
        let radius = Design.Glass.isAvailable ? Design.Radius.glassCard : Design.Radius.lg
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .designGlassSurface(in: shape)
            // With Increase Contrast on, an outline separates the card from the screen behind it.
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Design.Palette.separator, lineWidth: 1)
                }
            }
            .contentShape(shape)
    }
}

/// A card's surface: Liquid Glass on iOS 26 (which turns frosted by itself with Reduce
/// Transparency on), the solid card colour before.
private struct DesignGlassSurface<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color?

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(tint.map { Glass.regular.tint($0) } ?? .regular, in: shape)
        } else {
            content.background(Design.Palette.cardBackground, in: shape)
        }
        #else
        content.background(Design.Palette.cardBackground, in: shape)
        #endif
    }
}

extension View {
    /// The card surface in `shape`: glass on iOS 26, the solid card colour before.
    /// - Parameter tint: A colour the glass picks up (iOS 26 only), for a hero surface.
    func designGlassSurface<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(DesignGlassSurface(shape: shape, tint: tint))
    }
}

extension View {
    /// Puts this view on a card surface: padding, card background and rounded corners.
    func designCard(padding: CGFloat = Design.Spacing.lg) -> some View {
        modifier(DesignCardStyle(padding: padding))
    }
}

extension View {
    /// The app's main action button in a toolbar: prominent glass on iOS 26, unchanged before.
    @ViewBuilder
    func designProminentGlassButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG
private struct DesignCardPreview: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Design.Spacing.lg) {
                DesignCard {
                    Text(verbatim: "Spent this month")
                        .font(.subheadline)
                        .foregroundStyle(Design.Palette.textSecondary)
                    Text(verbatim: "£1,284.50")
                        .font(.title2.weight(.semibold))
                    Text(verbatim: "£215.50 left of your £1,500 budget")
                        .font(.footnote)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
                HStack {
                    Text(verbatim: "Any view can sit on a card with .designCard()")
                    Spacer(minLength: 0)
                }
                .designCard()
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
    }
}

#Preview("Card, light") {
    DesignCardPreview()
}

#Preview("Card, dark") {
    DesignCardPreview().preferredColorScheme(.dark)
}

#Preview("Card, largest text") {
    DesignCardPreview().dynamicTypeSize(.accessibility5)
}
#endif
