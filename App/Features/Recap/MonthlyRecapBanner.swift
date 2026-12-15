import SharedModels
import SwiftUI

/// "Your November recap is ready": a bar above the tabs from the 1st to the 7th, until it is
/// closed or the story has been opened from it. From 15 December to 15 January the year story's
/// banner takes its place until that one is closed or opened. Nothing otherwise.
struct MonthlyRecapBanner: View {
    let model: MonthlyRecapModel
    /// The year story, when the app has one.
    private var year: YearRecapModel? { YearRecapModel.current }

    var body: some View {
        if let year, year.showsBanner, let recap = year.recap {
            RecapBannerBar(
                title: YearRecapText(recap: recap).title,
                explanation: String(localized: "A look back at your year of spending."),
                viewLabel: String(localized: "View year in review"),
                viewIdentifier: "openYearRecap",
                closeLabel: String(localized: "Hide year in review banner"),
                closeHint: String(localized: "The year in review stays available on the Insights tab until 15 January."),
                closeIdentifier: "dismissYearRecap",
                bannerIdentifier: "yearRecapBanner",
                onView: { year.open(fromBanner: true) },
                onClose: { year.dismissBanner() })
        } else if model.showsBanner, let recap = model.recap {
            RecapBannerBar(
                title: MonthlyRecapText(recap: recap).title,
                explanation: String(localized: "A short look back at last month's spending."),
                viewLabel: String(localized: "View recap"),
                viewIdentifier: "openMonthlyRecap",
                closeLabel: String(localized: "Hide recap banner"),
                closeHint: String(localized: "The recap stays available on the Insights tab."),
                closeIdentifier: "dismissMonthlyRecap",
                bannerIdentifier: "monthlyRecapBanner",
                onView: { model.open(fromBanner: true) },
                onClose: { model.dismissBanner() })
        }
    }
}

/// The bar the monthly and year banners share: a title and a line, View and a close button.
private struct RecapBannerBar: View {
    let title: String
    let explanation: String
    let viewLabel: String
    let viewIdentifier: String
    let closeLabel: String
    let closeHint: String
    let closeIdentifier: String
    let bannerIdentifier: String
    let onView: () -> Void
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            // At the largest text sizes the buttons go under the text instead of beside it.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                    explanationView
                    HStack(spacing: Design.Spacing.md) {
                        viewButton
                        Spacer(minLength: 0)
                        closeButton
                    }
                }
            } else {
                HStack(alignment: .center, spacing: Design.Spacing.md) {
                    explanationView
                    Spacer(minLength: 0)
                    viewButton
                    closeButton
                }
            }
        }
        .padding(.horizontal, Design.Spacing.lg)
        .padding(.vertical, Design.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Opaque, and up behind the status bar, so a scrolling screen never shows through.
        .background {
            ZStack {
                Design.Palette.screenBackground
                Design.Palette.accentSoft
            }
            .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Design.Palette.separator.frame(height: Design.Size.hairline)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(bannerIdentifier)
    }

    private var explanationView: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
            Label(title, systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.textPrimary)
            Text(explanation)
                .font(.caption)
                .foregroundStyle(Design.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var viewButton: some View {
        Button("View", action: onView)
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel(viewLabel)
            .accessibilityIdentifier(viewIdentifier)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Design.Palette.textSecondary)
                .frame(width: Design.Size.minimumTapTarget, height: Design.Size.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(closeLabel)
        .accessibilityHint(closeHint)
        .accessibilityIdentifier(closeIdentifier)
    }
}

/// The way back to the recap once the banner has gone: a row at the foot of the This month card
/// on Insights, all month. Nothing while the banner is showing, or without a recap. The year
/// story gets a row of its own the same way, from 15 December to 15 January.
struct MonthlyRecapEntry: View {
    let model: MonthlyRecapModel
    /// The year story, when the app has one.
    private var year: YearRecapModel? { YearRecapModel.current }

    var body: some View {
        VStack(spacing: 0) {
            if let year, !year.showsBanner, let recap = year.recap {
                RecapEntryRow(title: YearRecapText(recap: recap).title,
                              hint: String(localized: "Opens the story of your year's spending."),
                              identifier: "yearRecapEntry") { year.open() }
            }
            if !model.showsBanner, let recap = model.recap {
                RecapEntryRow(title: MonthlyRecapText(recap: recap).title,
                              hint: String(localized: "Opens the story of last month's spending."),
                              identifier: "monthlyRecapEntry") { model.open() }
            }
        }
    }
}

/// One row of `MonthlyRecapEntry`: a hairline above, then the title and a chevron.
private struct RecapEntryRow: View {
    let title: String
    let hint: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Design.Palette.separator.frame(height: Design.Size.hairline)
                .accessibilityHidden(true)
            Button(action: action) {
                HStack(spacing: Design.Spacing.sm) {
                    Label(title, systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Design.Palette.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            // Borderless, so it is pressed on its own and not with the card's other buttons.
            .buttonStyle(.borderless)
            .foregroundStyle(Design.Palette.textPrimary)
            .accessibilityHint(hint)
            .accessibilityIdentifier(identifier)
        }
    }
}

extension View {
    /// Everything the recap adds around the tabs' content: the story itself, full screen.
    func monthlyRecapStory(_ model: MonthlyRecapModel) -> some View {
        modifier(MonthlyRecapStoryPresenter(model: model))
    }
}

private struct MonthlyRecapStoryPresenter: ViewModifier {
    @Bindable var model: MonthlyRecapModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $model.isShowingStory) {
                if let recap = model.recap {
                    MonthlyRecapStoryView(recap: recap)
                }
            }
            .yearRecapStory(YearRecapModel.current)
            // The year story reloads itself after a bank sync. Here: a pull from another device,
            // a change to last month's recap (a category edit, say), and the app coming back
            // (the window may have opened or closed).
            .task { YearRecapModel.current?.reload() }
            .onChange(of: YearRecapModel.current?.cloudSyncStamp) { _, _ in YearRecapModel.current?.reload() }
            .onChange(of: model.recap) { _, _ in YearRecapModel.current?.reload() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { YearRecapModel.current?.reload() }
            }
    }
}
