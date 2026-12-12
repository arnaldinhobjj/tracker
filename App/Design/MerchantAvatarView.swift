import SharedModels
import SwiftUI

/// A merchant's avatar: its initials on a colour picked from its name, with the transaction's
/// category as a small badge. The same merchant looks the same everywhere, and nothing is
/// downloaded (no logos).
///
/// ```swift
/// MerchantAvatarView(merchant: transaction.merchant, category: transaction.category, diameter: 36)
/// ```
///
/// The avatar is decoration: VoiceOver skips it, because the merchant and category are always
/// written next to it. Pass a `diameter` from `@ScaledMetric` to have it grow with text size.
struct MerchantAvatarView: View {
    private let avatar: MerchantAvatar
    private let category: SpendCategory
    private let diameter: CGFloat
    private let showsCategoryBadge: Bool

    /// - Parameters:
    ///   - merchant: The merchant's name as shown to the user.
    ///   - category: The transaction's category: the badge, and the whole avatar when the name has no letters.
    ///   - diameter: The avatar's width and height.
    ///   - showsCategoryBadge: Whether the category's symbol sits on the avatar's corner.
    init(merchant: String, category: SpendCategory, diameter: CGFloat = 36, showsCategoryBadge: Bool = true) {
        avatar = MerchantAvatar(merchant: merchant)
        self.category = category
        self.diameter = diameter
        self.showsCategoryBadge = showsCategoryBadge
    }

    private var badgeDiameter: CGFloat { (diameter * 0.44).rounded() }

    var body: some View {
        ZStack {
            Circle().fill(Self.color(at: avatar.colorIndex))
            if avatar.initials.isEmpty {
                Image(systemName: category.symbolName)
                    .font(.system(size: diameter * 0.42, weight: .semibold))
            } else {
                Text(verbatim: avatar.initials)
                    .font(.system(size: diameter * (avatar.initials.count > 1 ? 0.38 : 0.44), weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(Color.white)
        .frame(width: diameter, height: diameter)
        .overlay(alignment: .bottomTrailing) {
            if showsCategoryBadge, !avatar.initials.isEmpty {
                Image(systemName: category.symbolName)
                    .font(.system(size: badgeDiameter * 0.52, weight: .semibold))
                    .foregroundStyle(Design.Palette.accent)
                    .frame(width: badgeDiameter, height: badgeDiameter)
                    .background(Design.Palette.cardBackground, in: Circle())
                    .overlay(Circle().strokeBorder(Design.Palette.separator, lineWidth: Design.Size.hairline))
                    .offset(x: badgeDiameter * 0.25, y: badgeDiameter * 0.25)
            }
        }
        .accessibilityHidden(true)
    }

    /// The avatar colours. White text on each is at least 5:1; Increase Contrast darkens them.
    static let palette: [Color] = [
        .designDynamic(light: 0x2A5FC7, dark: 0x2A5FC7, lightHighContrast: 0x1E4694, darkHighContrast: 0x1E4694),
        .designDynamic(light: 0x0F766E, dark: 0x0F766E, lightHighContrast: 0x0B5751, darkHighContrast: 0x0B5751),
        .designDynamic(light: 0x2E7D32, dark: 0x2E7D32, lightHighContrast: 0x215C24, darkHighContrast: 0x215C24),
        .designDynamic(light: 0x6D3FC0, dark: 0x6D3FC0, lightHighContrast: 0x512E90, darkHighContrast: 0x512E90),
        .designDynamic(light: 0xB0306A, dark: 0xB0306A, lightHighContrast: 0x84244F, darkHighContrast: 0x84244F),
        .designDynamic(light: 0xB3362B, dark: 0xB3362B, lightHighContrast: 0x862820, darkHighContrast: 0x862820),
        .designDynamic(light: 0x9A5200, dark: 0x9A5200, lightHighContrast: 0x733D00, darkHighContrast: 0x733D00),
        .designDynamic(light: 0x4B5563, dark: 0x4B5563, lightHighContrast: 0x383F4A, darkHighContrast: 0x383F4A),
    ]

    static func color(at index: Int) -> Color {
        palette[((index % palette.count) + palette.count) % palette.count]
    }
}

#if DEBUG
#Preview("Merchant avatars") {
    VStack(alignment: .leading, spacing: Design.Spacing.md) {
        ForEach(["Pure Gym", "Tesco", "Transport for London", "Netflix", "Costa Coffee", "Amazon", "Shell", "***"], id: \.self) { name in
            HStack(spacing: Design.Spacing.md) {
                MerchantAvatarView(merchant: name, category: .shopping)
                MerchantAvatarView(merchant: name, category: .coffee, diameter: 56)
                Text(verbatim: name)
            }
        }
    }
    .padding(Design.Spacing.lg)
}
#endif
