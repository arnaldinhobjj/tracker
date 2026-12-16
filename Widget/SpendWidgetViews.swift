import AppIntents
import SharedModels
import SwiftUI
import WidgetKit

struct SpendWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SpendEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, snapshot.hasBankConnection {
                switch family {
                case .systemMedium: MediumView(snapshot: snapshot)
                case .systemLarge: LargeView(snapshot: snapshot, date: entry.date)
                case .accessoryRectangular: RectangularView(snapshot: snapshot)
                case .accessoryInline: InlineView(snapshot: snapshot)
                case .accessoryCircular: CircularView(snapshot: snapshot)
                default: SmallView(snapshot: snapshot)
                }
            } else {
                NotConnectedView(family: family)
            }
        }
        .widgetURL(WidgetLink.today)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

private func total(_ snapshot: WidgetSnapshot, hidden: Bool) -> String {
    WidgetAmounts.money(minorUnits: snapshot.totalSpentMinor, currencyCode: snapshot.currency, hidden: hidden)
}

private struct SmallView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HeaderLabel(needsReconnect: snapshot.needsReconnect)
            Text(total(snapshot, hidden: hidesAmounts))
                .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .privacySensitive()
            Spacer(minLength: 0)
            ForEach(snapshot.latest.prefix(2)) { item in
                HStack(spacing: 4) {
                    Text(item.merchant).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(WidgetAmounts.amount(item.formattedAmount, hidden: hidesAmounts)).monospacedDigit().privacySensitive()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            if snapshot.latest.isEmpty {
                Text("No spending yet")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct MediumView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HeaderLabel(needsReconnect: snapshot.needsReconnect)
                Text(total(snapshot, hidden: hidesAmounts))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .privacySensitive()
                // Plural forms come from the String Catalog ("%lld transactions").
                Text("\(snapshot.transactionCount) transactions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                // Runs in the widget, without opening the app: re-reads the app's latest snapshot.
                Button(intent: RefreshSpendWidgetIntent()) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                if snapshot.latest.isEmpty {
                    Text("No spending yet today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshot.latest) { item in
                    // Each row opens the app with its own link; the rest of the widget opens Today.
                    Link(destination: WidgetLink.transaction(id: item.id)) {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbolName)
                                .font(.caption)
                                .foregroundStyle(.tint)
                                .frame(width: 16)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.merchant).font(.caption).lineLimit(1)
                                if let time = item.time {
                                    Text(time, style: .time).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 2)
                            Text(WidgetAmounts.amount(item.formattedAmount, hidden: hidesAmounts))
                                .font(.caption.monospacedDigit())
                                .privacySensitive()
                        }
                        .foregroundStyle(.primary)
                        .contentShape(Rectangle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Today's total and latest spending, then the month's budgets and the regular payments due soon.
private struct LargeView: View {
    let snapshot: WidgetSnapshot
    let date: Date
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    private var budgets: [BudgetStatus] {
        Array(snapshot.displayedBudgets(at: date).prefix(WidgetSnapshot.largeWidgetRows))
    }

    private var upcoming: [WidgetSnapshot.UpcomingPayment] {
        Array(snapshot.displayedUpcoming(at: date).prefix(WidgetSnapshot.largeWidgetRows))
    }

    private func money(_ minor: Int) -> String {
        WidgetAmounts.money(minorUnits: minor, currencyCode: snapshot.currency, hidden: hidesAmounts)
    }

    var body: some View {
        // Tight spacing: the large widget on an iPhone SE is only about 290 points tall.
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    HeaderLabel(needsReconnect: snapshot.needsReconnect)
                    Text(total(snapshot, hidden: hidesAmounts))
                        .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .privacySensitive()
                }
                Spacer(minLength: Design.Spacing.sm)
                // Plural forms come from the String Catalog ("%lld transactions").
                Text("\(snapshot.transactionCount) transactions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SectionTitle("Budgets this month")
            if budgets.isEmpty {
                Text("Set budgets in DayLedger to see them here")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(budgets, id: \.category) { budget in
                BudgetRow(budget: budget, money: money)
            }

            SectionTitle("Coming up")
            if upcoming.isEmpty {
                Text("No regular payments due this week")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(upcoming.enumerated()), id: \.offset) { _, payment in
                HStack(spacing: Design.Spacing.sm) {
                    Text(payment.merchant)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer(minLength: Design.Spacing.xs)
                    Text(payment.date, format: .dateTime.weekday(.abbreviated).day())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(money(payment.amountMinor))
                        .font(.caption.monospacedDigit())
                        .privacySensitive()
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SectionTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, Design.Spacing.sm)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One budget: its name, a bar, and what's left (or how far over).
private struct BudgetRow: View {
    let budget: BudgetStatus
    let money: (Int) -> String

    private var tone: Design.Tone {
        switch budget.level {
        case .over: .negative
        case .nearLimit: .warning
        case .onTrack: .positive
        }
    }

    private var left: String {
        budget.remainingMinor < 0
            ? String(localized: "\(money(-budget.remainingMinor)) over")
            : String(localized: "\(money(budget.remainingMinor)) left")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
            HStack(spacing: Design.Spacing.xs) {
                Image(systemName: budget.category.symbolName)
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .frame(width: 14)
                    .accessibilityHidden(true)
                Text(budget.category.displayName)
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: Design.Spacing.xs)
                Text(left)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tone.color)
                    .privacySensitive()
            }
            ProgressView(value: min(budget.fraction, 1))
                .tint(tone.color)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text("\(money(budget.spentMinor)) of \(money(budget.limitMinor))"))
    }
}

private struct RectangularView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Spent today")
                .font(.caption2)
                .widgetAccentable()
            Text(total(snapshot, hidden: hidesAmounts))
                .font(.headline.monospacedDigit())
                .privacySensitive()
            if let item = snapshot.latest.first {
                Text("\(item.merchant) \(WidgetAmounts.amount(item.formattedAmount, hidden: hidesAmounts))")
                    .font(.caption2)
                    .lineLimit(1)
                    .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct InlineView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        Label("\(total(snapshot, hidden: hidesAmounts)) today", systemImage: "sterlingsign.circle")
            .privacySensitive()
    }
}

private struct CircularView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetHidesAmounts) private var hidesAmounts

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "sterlingsign")
                    .font(.caption2)
                Text(compactTotal)
                    .font(.system(.caption, design: .rounded).weight(.semibold).monospacedDigit())
                    .minimumScaleFactor(0.5)
                    .privacySensitive()
            }
        }
        // The rounded "25" isn't meaningful on its own: read the exact amount.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Spent today, \(total(snapshot, hidden: hidesAmounts))"))
    }

    /// "£25" or "£1.2k": the circular widget only fits a few characters.
    private var compactTotal: String {
        guard !hidesAmounts else { return WidgetAmounts.mask }
        let pounds = Double(snapshot.totalSpentMinor) / 100
        if pounds >= 1_000 { return String(format: "%.1fk", pounds / 1_000) }
        return String(format: "%.0f", pounds.rounded())
    }
}

private struct HeaderLabel: View {
    let needsReconnect: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text("Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if needsReconnect {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Bank needs reconnecting")
            }
        }
    }
}

private struct NotConnectedView: View {
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("DayLedger: open to connect")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "sterlingsign")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("DayLedger: open to connect your bank"))
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "building.columns")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Open DayLedger to connect your bank")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
