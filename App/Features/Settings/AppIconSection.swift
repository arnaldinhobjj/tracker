import SwiftUI
import UIKit

/// The icons DayLedger can show on the Home Screen. The standard icon and Midnight are free;
/// the others come with DayLedger Pro. The system remembers the choice, so there is nothing to
/// store or sync.
enum AppIconChoice: String, CaseIterable, Identifiable, Sendable {
    case standard
    case midnight
    case mint
    case sunrise

    var id: String { rawValue }

    /// The icon set's name in the asset catalog, as `setAlternateIconName` takes it (and as
    /// project.yml lists it in ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES). Nil: the standard icon.
    var alternateIconName: String? {
        switch self {
        case .standard: return nil
        case .midnight: return "AppIcon-Midnight"
        case .mint: return "AppIcon-Mint"
        case .sunrise: return "AppIcon-Sunrise"
        }
    }

    /// A small copy of the icon in the asset catalog, for the picker (an app icon set can't be
    /// loaded as an image). Nil for the standard icon, which shows the app's accent colour.
    var previewImageName: String? {
        alternateIconName.map { $0.replacingOccurrences(of: "AppIcon-", with: "AppIconPreview-") }
    }

    var title: LocalizedStringKey {
        switch self {
        case .standard: return "Standard"
        case .midnight: return "Midnight"
        case .mint: return "Mint"
        case .sunrise: return "Sunrise"
        }
    }

    /// True for the icons that come with DayLedger Pro.
    var needsPro: Bool {
        switch self {
        case .standard, .midnight: return false
        case .mint, .sunrise: return true
        }
    }

    /// The choice the app's current icon stands for. An icon name this version doesn't know
    /// (from a later version, say) reads as the standard icon.
    init(alternateIconName name: String?) {
        self = Self.allCases.first { $0.alternateIconName == name } ?? .standard
    }

    /// What tapping the icon does with this Pro access.
    func action(access: ProAccess) -> AppIconAction {
        if needsPro && access != .available {
            return access == .unavailable ? .unavailable : .requestPro
        }
        return .apply
    }
}

/// What tapping an icon in the picker does. Pure, so it can be unit tested.
enum AppIconAction: Equatable {
    /// Switch to it.
    case apply
    /// A Pro icon without Pro: open sign-in or the paywall.
    case requestPro
    /// A Pro icon in a build that can't offer Pro: nothing to do.
    case unavailable
}

/// Settings → Appearance: the row that opens the icon picker.
struct AppIconSettingsSection: View {
    let environment: AppEnvironment

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Section("Appearance") {
                NavigationLink {
                    AppIconPickerView(environment: environment)
                } label: {
                    Label("App icon", systemImage: "app.badge")
                }
                .accessibilityIdentifier("appIconRow")
            }
        }
    }
}

/// The icons, the one in use ticked. A Pro icon without Pro is marked as such and opens the
/// paywall (or sign-in first) instead.
struct AppIconPickerView: View {
    let environment: AppEnvironment

    @State private var current = AppIconChoice(alternateIconName: UIApplication.shared.alternateIconName)
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                ForEach(AppIconChoice.allCases) { choice in
                    Button {
                        choose(choice)
                    } label: {
                        row(choice)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("appIcon.\(choice.rawValue)")
                    .accessibilityAddTraits(choice == current ? .isSelected : [])
                }
            } footer: {
                if let errorMessage {
                    Text(verbatim: errorMessage)
                        .foregroundStyle(Design.Palette.warning)
                } else if environment.proAccess == .available {
                    Text("Thanks for supporting DayLedger: every icon is yours to use.")
                } else {
                    Text("Midnight is free. Mint and Sunrise come with DayLedger Pro.")
                }
            }
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ choice: AppIconChoice) -> some View {
        let isLocked = choice.action(access: environment.proAccess) != .apply
        return HStack(spacing: Design.Spacing.md) {
            preview(choice)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(choice.title)
                    .foregroundStyle(Design.Palette.textPrimary)
                if choice.needsPro {
                    Label("DayLedger Pro", systemImage: isLocked ? "lock.fill" : "star.fill")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            }
            Spacer()
            if choice == current {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Design.Palette.accent)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Design.Size.minimumTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func preview(_ choice: AppIconChoice) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if let name = choice.previewImageName {
                Image(name).resizable().scaledToFill()
            } else {
                Design.Palette.accent
                    .overlay {
                        Image(systemName: "circle.circle")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.quaternary, lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    private func choose(_ choice: AppIconChoice) {
        switch choice.action(access: environment.proAccess) {
        case .requestPro:
            environment.requestPro()
        case .unavailable:
            errorMessage = String(localized: "DayLedger Pro isn't available in this build.")
        case .apply:
            guard choice != current else { return }
            errorMessage = nil
            Task {
                do {
                    try await UIApplication.shared.setAlternateIconName(choice.alternateIconName)
                    current = choice
                } catch {
                    errorMessage = String(localized: "The icon couldn't be changed. Try again in a moment.")
                }
            }
        }
    }
}
