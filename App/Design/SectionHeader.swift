import SwiftUI

/// The heading above a group of cards, with an optional subtitle and trailing button.
///
/// ```swift
/// SectionHeader("Budgets", subtitle: "Resets on the 1st") {
///     Button("Edit") { isEditing = true }
/// }
/// ```
///
/// VoiceOver announces the title as a heading, so the rotor can jump between sections. At
/// accessibility text sizes the button moves under the title rather than squeezing it.
struct SectionHeader<Accessory: View>: View {
    private let title: Text
    private let subtitle: Text?
    /// What VoiceOver reads for a subtitle with hidden amounts in it ("hidden amount of hidden
    /// amount saved"); nil to read the subtitle as shown.
    private let spokenSubtitle: String?
    private let accessory: Accessory

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - titleKey: The localised section title.
    ///   - subtitle: An optional localised line under the title.
    ///   - accessory: A trailing control, usually one `Button`. It keeps a 44-point touch target.
    init(_ titleKey: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.init(title: Text(titleKey), subtitle: subtitle.map { Text($0) }, accessory: accessory())
    }

    /// A header whose text is already localised (a month or category name, for example).
    init(
        verbatim title: some StringProtocol,
        subtitle: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(verbatim: String(title)), subtitle: subtitle.map { Text(verbatim: $0) }, accessory: accessory(),
            spokenSubtitle: subtitle.flatMap { $0.contains(DiscreetAmounts.mask) ? DiscreetAmounts.spoken($0) : nil })
    }

    private init(title: Text, subtitle: Text?, accessory: Accessory, spokenSubtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.spokenSubtitle = spokenSubtitle
        self.accessory = accessory
    }

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Design.Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Design.Spacing.md))
        layout {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                title
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Design.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    subtitle
                        .font(.subheadline)
                        .foregroundStyle(Design.Palette.textSecondary)
                        .accessibilityLabel(spokenSubtitle.map { Text(verbatim: $0) } ?? subtitle)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            if Accessory.self != EmptyView.self {
                accessory
                    .font(.subheadline.weight(.medium))
                    .frame(minWidth: Design.Size.minimumTapTarget, minHeight: Design.Size.minimumTapTarget, alignment: isStacked ? .leading : .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SectionHeader where Accessory == EmptyView {
    /// A header with no trailing control.
    init(_ titleKey: LocalizedStringKey, subtitle: LocalizedStringKey? = nil) {
        self.init(titleKey, subtitle: subtitle, accessory: { EmptyView() })
    }

    /// A header with no trailing control, whose text is already localised.
    init(verbatim title: some StringProtocol, subtitle: String? = nil) {
        self.init(verbatim: title, subtitle: subtitle, accessory: { EmptyView() })
    }
}

#if DEBUG
private struct SectionHeaderPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.xl) {
                VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                    SectionHeader(verbatim: "This month")
                    StatTile(verbatim: "Spent", value: "£1,284.50", systemImage: "sterlingsign.circle")
                }
                VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                    SectionHeader(verbatim: "Budgets", subtitle: "Resets on the 1st of each month") {
                        Button {
                        } label: {
                            Text(verbatim: "Edit")
                        }
                    }
                    DesignCard {
                        HStack(spacing: Design.Spacing.md) {
                            ProgressRing(verbatim: "Groceries budget", progress: 0.62, tone: .positive, diameter: 44, lineWidth: 6)
                            Text(verbatim: "Groceries")
                        }
                    }
                }
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
    }
}

#Preview("Section header, light") {
    SectionHeaderPreview()
}

#Preview("Section header, dark") {
    SectionHeaderPreview().preferredColorScheme(.dark)
}

#Preview("Section header, largest text") {
    SectionHeaderPreview().dynamicTypeSize(.accessibility5)
}
#endif
