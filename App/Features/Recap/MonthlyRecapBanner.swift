import SharedModels
import SwiftUI

/// "Your November recap is ready": a bar above the tabs from the 1st to the 7th, until it is
/// closed or the story has been opened from it. Nothing otherwise.
struct MonthlyRecapBanner: View {
    let model: MonthlyRecapModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if model.showsBanner, let recap = model.recap {
            let text = MonthlyRecapText(recap: recap)
            Group {
                // At the largest text sizes the buttons go under the text instead of beside it.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                        explanation(text)
                        HStack(spacing: Design.Spacing.md) {
                            viewButton
                            Spacer(minLength: 0)
                            closeButton
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: Design.Spacing.md) {
                        explanation(text)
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
            .accessibilityIdentifier("monthlyRecapBanner")
        }
    }

    private func explanation(_ text: MonthlyRecapText) -> some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
            Label(text.title, systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.textPrimary)
            Text("A short look back at last month's spending.")
                .font(.caption)
                .foregroundStyle(Design.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var viewButton: some View {
        Button("View") { model.open(fromBanner: true) }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel("View recap")
            .accessibilityIdentifier("openMonthlyRecap")
    }

    private var closeButton: some View {
        Button {
            model.dismissBanner()
        } label: {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Design.Palette.textSecondary)
                .frame(width: Design.Size.minimumTapTarget, height: Design.Size.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide recap banner")
        .accessibilityHint("The recap stays available on the Insights tab.")
        .accessibilityIdentifier("dismissMonthlyRecap")
    }
}

/// The way back to the recap once the banner has gone: a slim row pinned above the tab bar of
/// the Insights tab, all month. Nothing while the banner is showing, or without a recap.
struct MonthlyRecapEntry: View {
    let model: MonthlyRecapModel

    var body: some View {
        if !model.showsBanner, let recap = model.recap {
            Button {
                model.open()
            } label: {
                HStack(spacing: Design.Spacing.sm) {
                    Label(MonthlyRecapText(recap: recap).title, systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Design.Palette.textSecondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, Design.Spacing.lg)
                .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Design.Palette.textPrimary)
            .background(.bar)
            .overlay(alignment: .top) {
                Design.Palette.separator.frame(height: Design.Size.hairline)
            }
            .accessibilityHint("Opens the story of last month's spending.")
            .accessibilityIdentifier("monthlyRecapEntry")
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

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $model.isShowingStory) {
            if let recap = model.recap {
                MonthlyRecapStoryView(recap: recap)
            }
        }
    }
}
