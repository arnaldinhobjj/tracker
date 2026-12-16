import SwiftUI
import UIKit

/// Shared design tokens: one place for the spacing, corner radii and colours that the design kit
/// components (`DesignCard`, `StatTile`, `ProgressRing`, `SectionHeader`) are built from.
///
/// Screens should use these rather than literal numbers and colours, so a later change to the
/// look happens here once.
enum Design {
    /// Distances between and inside elements, on a 4-point grid.
    ///
    /// These are fixed values. Where a distance should grow with the reader's text size, wrap it
    /// in `@ScaledMetric` at the point of use, as the kit's components do.
    enum Spacing {
        /// 2 pt. Between a title and the caption directly under it.
        static let xxs: CGFloat = 2
        /// 4 pt. Between an icon and the text it belongs to.
        static let xs: CGFloat = 4
        /// 8 pt. Between related rows inside one card.
        static let sm: CGFloat = 8
        /// 12 pt. Between an icon tile and its text; between tiles in a grid.
        static let md: CGFloat = 12
        /// 16 pt. Card padding and the screen's side margins.
        static let lg: CGFloat = 16
        /// 24 pt. Between sections of a screen.
        static let xl: CGFloat = 24
        /// 32 pt. Above a screen's first block, around hero content.
        static let xxl: CGFloat = 32
    }

    /// Corner radii. Always drawn with the `.continuous` style.
    enum Radius {
        /// 8 pt. Small chips and badges.
        static let sm: CGFloat = 8
        /// 12 pt. Icon tiles, text fields, buttons.
        static let md: CGFloat = 12
        /// 16 pt. Cards and stat tiles.
        static let lg: CGFloat = 16
        /// 24 pt. Hero artwork and sheets.
        static let xl: CGFloat = 24
        /// 26 pt. Cards on iOS 26, whose glass surfaces have rounder corners to match the system's.
        static let glassCard: CGFloat = 26
    }

    /// Liquid Glass (iOS 26 and later). Older iOS keeps the solid card surfaces.
    enum Glass {
        /// Whether this iPhone draws the glass surfaces: iOS 26 or later, and the app was built
        /// with the iOS 26 SDK.
        static var isAvailable: Bool {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) { return true }
            #endif
            return false
        }
    }

    /// Sizes that are not spacing or radii.
    enum Size {
        /// The smallest comfortable touch target (Apple's Human Interface Guidelines).
        static let minimumTapTarget: CGFloat = 44
        /// Hairline borders.
        static let hairline: CGFloat = 0.5
    }

    /// How things move. Pass every animation through `animation(_:reduceMotion:)`, so that with
    /// Reduce Motion on, a change happens at once instead.
    enum Motion {
        /// A progress ring filling or emptying.
        static let ring = Animation.easeInOut(duration: 0.6)
        /// A number rolling to its new value.
        static let number = Animation.snappy(duration: 0.35)
        /// Content swapping in place, such as a row's category.
        static let content = Animation.easeInOut(duration: 0.25)

        /// `animation`, or none with Reduce Motion on.
        static func animation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
            reduceMotion ? nil : animation
        }
    }

    /// Semantic colours. Every one adapts to Light and Dark Mode, and to Increase Contrast.
    enum Palette {
        /// Behind a whole screen of cards.
        static let screenBackground = Color(uiColor: .systemGroupedBackground)
        /// The surface of a card or tile.
        static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
        /// A surface nested inside a card.
        static let nestedBackground = Color(uiColor: .tertiarySystemGroupedBackground)
        /// Hairlines and card borders.
        static let separator = Color(uiColor: .separator)
        /// The unfilled part of a progress ring or bar.
        static let track = Color(uiColor: .tertiarySystemFill)

        /// Main text.
        static let textPrimary = Color(uiColor: .label)
        /// Supporting text: titles above values, captions.
        static let textSecondary = Color(uiColor: .secondaryLabel)

        /// The app's accent colour (from the asset catalogue).
        static let accent = Color.accentColor
        /// A soft wash of the accent, behind accent-coloured icons.
        static let accentSoft = Color.accentColor.opacity(0.12)

        /// Good news: under budget, money in. At least 4.5:1 against card and screen backgrounds.
        static let positive = Color.designDynamic(
            light: 0x1B7F3B, dark: 0x4CD97B, lightHighContrast: 0x0F5C28, darkHighContrast: 0x7BE89C)
        /// Worth a look: close to a budget. At least 4.5:1 against card and screen backgrounds.
        static let warning = Color.designDynamic(
            light: 0x8F5200, dark: 0xFFB340, lightHighContrast: 0x6B3D00, darkHighContrast: 0xFFC870)
        /// Bad news: over budget, errors. At least 4.5:1 against card and screen backgrounds.
        static let negative = Color.designDynamic(
            light: 0xC4281C, dark: 0xFF6B5E, lightHighContrast: 0x99190F, darkHighContrast: 0xFF948A)
    }

    /// What a value means, so components pick a colour by meaning rather than by name.
    ///
    /// Colour never carries the meaning alone: pair a tone with text or an icon.
    enum Tone: Sendable, CaseIterable {
        case neutral, accent, positive, warning, negative

        /// The colour for text and icons in this tone.
        var color: Color {
            switch self {
            case .neutral: Palette.textSecondary
            case .accent: Palette.accent
            case .positive: Palette.positive
            case .warning: Palette.warning
            case .negative: Palette.negative
            }
        }
    }
}

extension Color {
    /// A colour that follows Light/Dark Mode and the Increase Contrast setting. Values are 0xRRGGBB.
    static func designDynamic(light: UInt32, dark: UInt32, lightHighContrast: UInt32, darkHighContrast: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHighContrast = traits.accessibilityContrast == .high
            let hex = switch (isDark, isHighContrast) {
            case (false, false): light
            case (true, false): dark
            case (false, true): lightHighContrast
            case (true, true): darkHighContrast
            }
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
        })
    }
}

#if DEBUG
private struct DesignTokensPreview: View {
    private let colors: [(String, Color)] = [
        ("screenBackground", Design.Palette.screenBackground),
        ("cardBackground", Design.Palette.cardBackground),
        ("nestedBackground", Design.Palette.nestedBackground),
        ("track", Design.Palette.track),
        ("accent", Design.Palette.accent),
        ("accentSoft", Design.Palette.accentSoft),
        ("positive", Design.Palette.positive),
        ("warning", Design.Palette.warning),
        ("negative", Design.Palette.negative),
    ]
    private let spacings: [(String, CGFloat)] = [
        ("xxs", Design.Spacing.xxs), ("xs", Design.Spacing.xs), ("sm", Design.Spacing.sm), ("md", Design.Spacing.md),
        ("lg", Design.Spacing.lg), ("xl", Design.Spacing.xl), ("xxl", Design.Spacing.xxl),
    ]

    var body: some View {
        List {
            Section {
                ForEach(colors, id: \.0) { name, color in
                    HStack(spacing: Design.Spacing.md) {
                        RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                            .fill(color)
                            .frame(width: 44, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                                    .stroke(Design.Palette.separator, lineWidth: Design.Size.hairline))
                        Text(verbatim: name)
                    }
                }
            } header: {
                Text(verbatim: "Palette")
            }
            Section {
                ForEach(spacings, id: \.0) { name, value in
                    HStack(spacing: Design.Spacing.md) {
                        Text(verbatim: name).frame(width: 44, alignment: .leading)
                        Capsule().fill(Design.Palette.accent).frame(width: value, height: 8)
                        Text(verbatim: "\(Int(value)) pt").foregroundStyle(Design.Palette.textSecondary)
                    }
                }
            } header: {
                Text(verbatim: "Spacing")
            }
        }
    }
}

#Preview("Tokens, light") {
    DesignTokensPreview()
}

#Preview("Tokens, dark") {
    DesignTokensPreview().preferredColorScheme(.dark)
}
#endif
