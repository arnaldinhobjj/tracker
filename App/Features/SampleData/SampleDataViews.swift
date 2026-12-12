import SwiftUI

/// Under "Connect a bank" on Today's empty state: look around with made-up transactions first.
struct SampleDataTryButton: View {
    var body: some View {
        // Already on sample data (its bank was disconnected by "Erase everything"): the banner's
        // button is the way out.
        if !SampleDataMode.isActive() {
            Button("Try with sample data") { SampleDataMode.enter() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("trySampleData")
                .accessibilityHint("Fills the app with made-up transactions. Nothing is connected or uploaded.")
        }
    }
}

/// Shown above every tab for as long as the app is showing sample data, with the one-tap way out.
///
/// A bar rather than a list section, so `RootView` can pin it over the whole tab view: whichever
/// tab is open, it stays clear that the figures are made up.
struct SampleDataBanner: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if SampleDataMode.isActive() {
            Group {
                // At the largest text sizes the button goes under the text instead of beside it.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                        explanation
                        removeButton
                    }
                } else {
                    HStack(alignment: .center, spacing: Design.Spacing.md) {
                        explanation
                        Spacer(minLength: 0)
                        removeButton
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
                    Color.orange.opacity(0.12)
                }
                .ignoresSafeArea(edges: .top)
            }
            .overlay(alignment: .bottom) {
                Design.Palette.separator.frame(height: Design.Size.hairline)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sampleDataBanner")
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
            Label("Sample data", systemImage: "testtube.2")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.warning)
            Text("Made-up transactions. They stay on this iPhone, aren't synced and don't appear in your widgets.")
                .font(.caption)
                .foregroundStyle(Design.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var removeButton: some View {
        Button("Remove") { SampleDataMode.leave() }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel("Remove sample data")
            .accessibilityIdentifier("removeSampleData")
            .accessibilityHint("Removes every sample transaction. You can then connect your own bank.")
    }
}
