import SharedModels
import SwiftUI

/// Decides whether this launch shows "What's new": once after an update, never on a first install,
/// never with sample data or in UI tests (unless `-UITestWhatsNew` asks for the newest items).
@MainActor
enum WhatsNewLauncher {
    static let uiTestArgument = "-UITestWhatsNew"

    /// The items to show now. Records the running version as seen, so they show only once.
    /// - Parameter isExistingUser: DayLedger was opened before this launch (read before this
    ///   launch counts its own open).
    static func itemsForLaunch(environment: AppEnvironment, isExistingUser: Bool,
                               arguments: [String] = ProcessInfo.processInfo.arguments) -> [WhatsNew.Item] {
        if environment.isUITesting { return arguments.contains(uiTestArgument) ? WhatsNew.latestItems : [] }
        guard !SampleDataMode.isActive(), !environment.account.isDeveloperAccount,
              let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return [] }
        let defaults = environment.defaults
        let items = WhatsNew.itemsToShow(current: current, lastSeen: defaults.string(forKey: WhatsNew.lastSeenKey),
                                         isExistingUser: isExistingUser)
        defaults.set(current, forKey: WhatsNew.lastSeenKey)
        return items
    }
}

/// The "What's new" sheet: a short list of what changed since the last version the user opened.
struct WhatsNewView: View {
    let items: [WhatsNew.Item]
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Design.Spacing.xl) {
                    Text("What's new in DayLedger")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: Design.Spacing.md) {
                            Image(systemName: item.symbolName)
                                .font(.title2)
                                .foregroundStyle(Design.Palette.accent)
                                .frame(width: 36)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                                Text(Self.title(item.id)).font(.headline)
                                Text(Self.detail(item.id))
                                    .font(.subheadline)
                                    .foregroundStyle(Design.Palette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("whatsNew.\(item.id)")
                    }
                }
                .padding(Design.Spacing.xl)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onDone()
                } label: {
                    Text("Continue").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .padding(Design.Spacing.lg)
                .accessibilityIdentifier("whatsNewContinue")
            }
        }
        .accessibilityIdentifier("whatsNew")
    }

    static func title(_ id: String) -> String {
        switch id {
        case "yearRecap": return String(localized: "Your year in review")
        case "rollover": return String(localized: "Rollover budgets")
        case "renameMerchant": return String(localized: "Rename a merchant")
        case "tags": return String(localized: "Tags from your notes")
        case "paceAlert": return String(localized: "Spending pace alert")
        case "appearance": return String(localized: "Light or Dark")
        default: return id
        }
    }

    static func detail(_ id: String) -> String {
        switch id {
        case "yearRecap": return String(localized: "From mid-December, a story of your year: what you spent, where and your best streak.")
        case "rollover": return String(localized: "Carry what's left of a budget into next month.")
        case "renameMerchant": return String(localized: "Give a merchant a name you'll recognise, on your payments and in search.")
        case "tags": return String(localized: "Write #holiday in a payment's note to tag it, then filter and total by tag.")
        case "paceAlert": return String(localized: "A heads-up mid-month when your spending is on course to go over your budgets.")
        case "appearance": return String(localized: "Choose System, Light or Dark in Settings.")
        default: return ""
        }
    }
}

#Preview {
    WhatsNewView(items: WhatsNew.latestItems) {}
}
