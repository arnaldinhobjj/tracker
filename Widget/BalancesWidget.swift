import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

// The balances widget: each account's balance and the total, from the Balances card in Insights.
// Small on the Home Screen, rectangular on the Lock Screen. It shows something only once the user
// turns it on in Settings (the app then writes `balances-widget.json`); until then it says how.
// Edit the widget to hide amounts.

struct BalancesEntry: TimelineEntry {
    let date: Date
    /// Nil when the widget is off in Settings, or there are no balances yet.
    let snapshot: BalancesWidgetSnapshot?
}

struct BalancesProvider: TimelineProvider {
    private func load() -> BalancesWidgetSnapshot? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return BalancesWidgetStore(appGroupID: groupID)?.load()
    }

    func placeholder(in context: Context) -> BalancesEntry {
        BalancesEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (BalancesEntry) -> Void) {
        // The widget gallery shows sample accounts until there are real ones.
        completion(BalancesEntry(date: Date(), snapshot: load() ?? (context.isPreview ? .placeholder : nil)))
    }

    /// The app reloads the widget after each balance fetch, so one entry is enough.
    func getTimeline(in context: Context, completion: @escaping (Timeline<BalancesEntry>) -> Void) {
        completion(Timeline(entries: [BalancesEntry(date: Date(), snapshot: load())], policy: .never))
    }
}

struct BalancesWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: BalancesWidgetStore.widgetKind, intent: HideAmountsWidgetIntent.self,
                               provider: HidingAmountsProvider(base: BalancesProvider())) { entry in
            BalancesWidgetView(entry: entry.base)
                .environment(\.widgetHidesAmounts, entry.hidesAmounts)
        }
        .configurationDisplayName("Balances")
        .description("Your accounts' balances. Turn it on in DayLedger's Settings first. Edit the widget to hide amounts.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

struct BalancesWidgetView: View {
    let entry: BalancesEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        content
            .widgetURL(WidgetLink.today)
            .containerBackground(for: .widget) {
                if family == .systemSmall { Color(.systemBackground) } else { Color.clear }
            }
    }

    private func money(_ minor: Int, _ currency: String) -> String {
        WidgetAmounts.money(minorUnits: minor, currencyCode: currency, hidden: hidesAmounts)
    }

    /// A card's balance is what's owed, shown as minus.
    private func balance(_ account: BalancesWidgetSnapshot.Account) -> String {
        money(account.kind == .card ? -account.currentMinor : account.currentMinor, account.currency)
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = entry.snapshot, !snapshot.isEmpty {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(snapshot.shown(3)) { account in
                        HStack {
                            Text(verbatim: account.name)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(verbatim: balance(account))
                                .monospacedDigit()
                                .privacySensitive()
                        }
                        .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Balances")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: money(snapshot.totalMinor, snapshot.currency))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .privacySensitive()
                    Spacer(minLength: 2)
                    ForEach(snapshot.shown(3)) { account in
                        HStack(spacing: 4) {
                            Text(verbatim: account.name)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(verbatim: balance(account))
                                .monospacedDigit()
                                .privacySensitive()
                        }
                        .font(.caption2)
                        .minimumScaleFactor(0.7)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityElement(children: .combine)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if family == .systemSmall {
                    Image(systemName: "building.columns")
                        .font(.title3)
                        .widgetAccentable()
                    Spacer(minLength: 0)
                }
                Text("Turn on the Balances widget in DayLedger’s Settings, with a bank connected")
                    .font(family == .systemSmall ? .footnote : .caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

#Preview(as: .systemSmall) {
    BalancesWidget()
} timeline: {
    HidingAmountsEntry(base: BalancesEntry(date: .now, snapshot: .placeholder), hidesAmounts: false)
    HidingAmountsEntry(base: BalancesEntry(date: .now, snapshot: nil), hidesAmounts: false)
}

#Preview(as: .accessoryRectangular) {
    BalancesWidget()
} timeline: {
    HidingAmountsEntry(base: BalancesEntry(date: .now, snapshot: .placeholder), hidesAmounts: true)
}
