import SharedModels
import SwiftUI

/// Subscriptions and other payments that repeat: what they cost a year (the headline) and a
/// month, which ones went up in price, how to cancel the well-known ones, a reminder the day
/// before any of them, and hiding ones that aren't regular (or have stopped). Subscriptions and
/// bills are listed apart, each with its own totals, and one can be moved between them.
struct RecurringPaymentsView: View {
    let model: InsightsViewModel
    let reminders: RenewalReminderService
    /// Where the Subscription or Bill choices are kept (`environment.defaults`).
    let defaults: UserDefaults
    @State private var kinds: RegularPaymentKinds
    @State private var reminderRefused = false
    /// The payment a renewal reminder or a search result was about, while it is highlighted.
    @State private var focused: ItemLink?

    init(model: InsightsViewModel, reminders: RenewalReminderService, defaults: UserDefaults) {
        self.model = model
        self.reminders = reminders
        self.defaults = defaults
        _kinds = State(initialValue: RegularPaymentKinds(defaults: defaults))
    }

    /// "3 monthly".
    private func cadenceCountText(_ cadence: RecurringPayment.Cadence, _ count: Int) -> String {
        switch cadence {
        case .weekly: return String(localized: "\(count) weekly")
        case .monthly: return String(localized: "\(count) monthly")
        case .yearly: return String(localized: "\(count) yearly")
        }
    }

    var body: some View {
        List {
            if !model.recurring.isEmpty {
                Section {
                    StatTile("A year of regular payments",
                             value: MoneyFormatting.string(minorUnits: model.recurringYearlyTotalMinor),
                             systemImage: "calendar",
                             detail: .init(verbatim: String(localized: "About \(MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor)) a month")))
                        .accessibilityIdentifier("recurringYearlyTotal")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            let priceRises = RecurringPaymentDetector.priceRises(model.recurring)
            if !priceRises.isEmpty {
                Section {
                    ForEach(priceRises) { rise in
                        PriceRiseRow(rise: rise)
                    }
                } header: {
                    Text("Price went up")
                } footer: {
                    Text("The latest payment was higher than the one before. Check they're still worth it at the new price.")
                }
            }

            Section {
                if let next = RecurringPaymentDetector.next(model.recurring, now: Date()) {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: next.amountMinor)).monospacedDigit()
                    } label: {
                        Text("Next: \(MerchantRenames.shown(next.merchant))")
                        Text(next.nextExpected.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    }
                    .accessibilityIdentifier("recurringNext")
                }
                LabeledContent("Per month, about", value: MoneyFormatting.string(minorUnits: model.recurringMonthlyTotalMinor))
                LabeledContent("Per day, about", value: MoneyFormatting.string(minorUnits: RecurringPaymentDetector.dailyCostMinor(model.recurring)))
                    .accessibilityIdentifier("recurringDailyCost")
                if let top = model.mostExpensiveRecurring {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: top.yearlyCostMinor)).monospacedDigit()
                    } label: {
                        Text("Costs the most")
                        Text(String(localized: "\(MerchantRenames.shown(top.merchant)), a year"))
                    }
                    .accessibilityIdentifier("recurringMostExpensive")
                }
                if let cheapest = RecurringPaymentDetector.cheapest(model.recurring) {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: cheapest.yearlyCostMinor))
                    } label: {
                        Text("Costs the least")
                        Text(String(localized: "\(MerchantRenames.shown(cheapest.merchant)), a year"))
                    }
                    .accessibilityIdentifier("recurringCheapest")
                }
                if let longest = RecurringPaymentDetector.longestRunning(model.recurring), let first = longest.firstPaid {
                    LabeledContent {
                        Text(first.formatted(.dateTime.month(.abbreviated).year()))
                    } label: {
                        Text("Paid the longest")
                        Text(String(localized: "\(MerchantRenames.shown(longest.merchant)), since"))
                    }
                    .accessibilityIdentifier("recurringLongestRunning")
                }
                let nextWeek = model.recurringNextSevenDays
                if !nextWeek.isEmpty {
                    LabeledContent("Due in the next 7 days",
                                   value: MoneyFormatting.string(minorUnits: RecurringPaymentDetector.totalMinor(nextWeek)))
                        .accessibilityIdentifier("recurringNextSevenDays")
                }
                let nextMonth = RecurringPaymentDetector.upcoming(model.recurring, now: Date(), withinDays: 30)
                if nextMonth.count > nextWeek.count {
                    LabeledContent("Due in the next 30 days",
                                   value: MoneyFormatting.string(minorUnits: RecurringPaymentDetector.totalMinor(nextMonth)))
                        .accessibilityIdentifier("recurringNextThirtyDays")
                }
                let cadences = RecurringPaymentDetector.countsByCadence(model.recurring)
                if cadences.count > 1 {
                    Text(cadences.map { cadenceCountText($0.cadence, $0.count) }.formatted(.list(type: .and)))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("recurringCadences")
                }
                if let busiest = RecurringPaymentDetector.busiestDayOfMonth(model.recurring) {
                    Text("\(busiest.count) monthly payments are due on day \(busiest.day) of the month.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("recurringBusiestDay")
                }
                let stillToCome = model.recurringStillToCome
                if !stillToCome.isEmpty {
                    LabeledContent("Still to come this month",
                                   value: MoneyFormatting.string(minorUnits: stillToCome.reduce(0) { $0 + $1.amountMinor }))
                        .accessibilityIdentifier("recurringStillToCome")
                }
                let rises = RecurringPaymentDetector.yearlyPriceRiseMinor(model.recurring)
                if rises > 0 {
                    LabeledContent("Price rises add a year", value: MoneyFormatting.string(minorUnits: rises))
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("recurringPriceRises")
                }
                let cuts = RecurringPaymentDetector.priceCuts(model.recurring)
                if !cuts.isEmpty {
                    LabeledContent {
                        Text(MoneyFormatting.string(minorUnits: RecurringPaymentDetector.yearlyPriceCutMinor(cuts)))
                    } label: {
                        Text("Price cuts save a year")
                        Text(cuts.map { MerchantRenames.shown($0.merchant) }.formatted(.list(type: .and)))
                    }
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("recurringPriceCuts")
                }
            } footer: {
                Text("Worked out on this iPhone from payments to the same merchant, of about the same amount, at a regular interval.")
            }

            let byCategory = RecurringPaymentDetector.yearlyByCategory(model.recurring)
            if byCategory.count > 1 {
                Section("A year, by category") {
                    ForEach(byCategory) { spend in
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: spend.amountMinor)).monospacedDigit()
                        } label: {
                            Label(spend.category.displayName, systemImage: spend.category.symbolName)
                        }
                    }
                }
            }

            let renewals = model.yearlyRenewalsSoon
            if !renewals.isEmpty {
                Section {
                    ForEach(renewals) { payment in
                        LabeledContent {
                            Text(MoneyFormatting.string(minorUnits: payment.amountMinor)).monospacedDigit()
                        } label: {
                            Text(verbatim: MerchantRenames.shown(payment.merchant))
                            Text(payment.nextExpected.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        }
                        .accessibilityIdentifier("yearlyRenewal")
                    }
                } header: {
                    Text("Yearly renewals in the next 30 days")
                } footer: {
                    Text("Check you still want them before they renew.")
                }
            }

            let overdue = model.recurringMayHaveStopped
            if !overdue.isEmpty {
                Section {
                    ForEach(overdue) { payment in
                        LabeledContent {
                            Button("Hide") { hide(payment) }
                                .buttonStyle(.borderless)
                        } label: {
                            Text(verbatim: MerchantRenames.shown(payment.merchant))
                            Text("Last paid \(payment.lastPaid.formatted(.dateTime.day().month(.wide)))")
                        }
                        .accessibilityIdentifier("recurringMayHaveStopped")
                    }
                } header: {
                    Text("May have stopped")
                } footer: {
                    Text("Later than usual. Together they cost \(MoneyFormatting.string(minorUnits: model.mayHaveStoppedYearlyMinor)) a year. If you've cancelled one, hide it so it isn't counted in the totals.")
                        .accessibilityIdentifier("mayHaveStoppedYearly")
                }
            }

            let split = kinds.split(model.recurring)
            let kindsShown = RegularPaymentKind.allCases.filter { !split.payments($0).isEmpty }
            ForEach(kindsShown, id: \.self) { kind in
                Section {
                    kindTotalRow(kind, split: split)
                    ForEach(split.payments(kind)) { payment in
                        paymentRow(payment, kind: kind)
                    }
                } header: {
                    Text(kind == .subscription ? LocalizedStringKey("Subscriptions") : LocalizedStringKey("Bills"))
                        .accessibilityIdentifier(kind == .subscription ? "subscriptionsSection" : "billsSection")
                } footer: {
                    if kind == kindsShown.last {
                        if reminderRefused {
                            Text("Notifications are off for DayLedger. Turn them on in the Settings app → DayLedger → Notifications.")
                        } else {
                            Text("Next payment first. Swipe right for a reminder the day before a payment, or left to hide one that isn't regular or has stopped, or to move it between Subscriptions and Bills. \"How to cancel\" opens the service's own help page.")
                        }
                    }
                }
            }

            if !model.hiddenRecurring.isEmpty {
                Section("Hidden") {
                    ForEach(model.hiddenRecurring) { payment in
                        HStack {
                            Text(verbatim: MerchantRenames.shown(payment.merchant))
                            Spacer()
                            Button("Show") { model.show(payment) }
                                .buttonStyle(.borderless)
                        }
                        .accessibilityIdentifier("hiddenRecurringPayment")
                    }
                }
            }
        }
        .navigationTitle("Regular payments")
        // Shown again after a sheet over it (a reminder or search result) may have moved a payment.
        .onAppear { kinds = RegularPaymentKinds(defaults: defaults) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    BillsCalendarView(model: model, defaults: defaults)
                } label: {
                    Label("Bills calendar", systemImage: "calendar")
                }
                .accessibilityIdentifier("billsCalendar")
            }
        }
        // A renewal reminder, or a regular payment found in iPhone search, leads here: read which
        // payment it was about, scroll to it and highlight it.
        .itemFocus($focused) { if case .regularPayment = $0 { true } else { false } }
    }

    /// "A month, about £22.98" and "£275.76 a year" for one kind.
    private func kindTotalRow(_ kind: RegularPaymentKind, split: RegularPaymentSplit) -> some View {
        LabeledContent {
            Text(MoneyFormatting.string(minorUnits: split.monthlyTotalMinor(kind))).monospacedDigit()
        } label: {
            Text("A month, about")
            Text("\(MoneyFormatting.string(minorUnits: split.yearlyTotalMinor(kind))) a year")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(kind == .subscription ? "subscriptionsTotal" : "billsTotal")
    }

    private func paymentRow(_ payment: RecurringPayment, kind: RegularPaymentKind) -> some View {
        VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            RecurringPaymentRow(payment: payment, showsYearlyCost: true,
                                hasReminder: reminders.isOn(for: payment), isNew: model.isNew(payment))
            if let guide = CancelGuides.guide(for: payment.merchant) {
                CancelGuideLink(guide: guide)
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Hide", systemImage: "eye.slash") { hide(payment) }
                .tint(.gray)
            moveButton(for: payment, from: kind)
        }
        .swipeActions(edge: .leading) {
            reminderButton(for: payment)
        }
        .contextMenu {
            reminderButton(for: payment)
            moveButton(for: payment, from: kind)
            Button("Hide", systemImage: "eye.slash") { hide(payment) }
        }
        .id(ItemLink.regularPayment(id: payment.id))
        .itemHighlight(focused == .regularPayment(id: payment.id))
    }

    /// "Move to Bills" or "Move to Subscriptions": remembered in the settings for this payment.
    private func moveButton(for payment: RecurringPayment, from kind: RegularPaymentKind) -> some View {
        Button(kind == .subscription ? LocalizedStringKey("Move to Bills") : LocalizedStringKey("Move to Subscriptions"),
               systemImage: kind == .subscription ? "doc.text" : "repeat") {
            // Start from what's stored, so a choice made on another copy of this page (one
            // opened from a reminder or search) isn't overwritten.
            var latest = RegularPaymentKinds(defaults: defaults)
            latest.set(kind.other, for: payment)
            latest.save(to: defaults)
            withAnimation { kinds = latest }
        }
        .tint(.teal)
        .accessibilityIdentifier("moveRegularPayment")
    }

    @ViewBuilder
    private func reminderButton(for payment: RecurringPayment) -> some View {
        let isOn = reminders.isOn(for: payment)
        Button(isOn ? "No reminder" : "Remind me", systemImage: isOn ? "bell.slash" : "bell") {
            Task {
                let result = await reminders.setReminder(!isOn, for: payment)
                reminderRefused = !isOn && !result
            }
        }
        .tint(.indigo)
    }

    private func hide(_ payment: RecurringPayment) {
        if reminders.isOn(for: payment) {
            Task { await reminders.setReminder(false, for: payment) }
        }
        model.hide(payment)
    }
}

struct RecurringPaymentRow: View {
    let payment: RecurringPayment
    var showsYearlyCost = false
    var hasReminder = false
    /// First paid in the last few weeks: often a free trial that has started charging.
    var isNew = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: payment.category.symbolName)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: MerchantRenames.shown(payment.merchant))
                    if isNew {
                        Text("New")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .accessibilityLabel("New regular payment")
                            .accessibilityIdentifier("newRecurringPayment")
                    }
                }
                Text("\(cadenceText) · next \(payment.nextExpected.formatted(.dateTime.day().month()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if showsYearlyCost && payment.cadence != .yearly {
                    DiscreetText(String(localized: "\(MoneyFormatting.string(minorUnits: payment.yearlyCostMinor)) a year"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if hasReminder {
                Image(systemName: "bell.fill")
                    .font(.caption)
                    .foregroundStyle(.indigo)
                    .accessibilityLabel("Reminder on")
                    .accessibilityIdentifier("renewalReminderOn")
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormatting.string(minorUnits: payment.amountMinor))
                    .discreetAmount()
                    .monospacedDigit()
                if let rise = payment.priceRiseMinor {
                    PriceRiseLabel(riseMinor: rise)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recurringPayment")
    }

    private var cadenceText: String {
        switch payment.cadence {
        case .weekly: return String(localized: "Weekly")
        case .monthly: return String(localized: "Monthly")
        case .yearly: return String(localized: "Yearly")
        }
    }
}

/// "Up £1.00" on a regular payment whose latest price went up.
struct PriceRiseLabel: View {
    let riseMinor: Int
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        Label("Up \(DiscreetAmounts.money(minorUnits: riseMinor, hidden: hidesAmounts))", systemImage: "arrow.up.right")
            .font(.caption)
            .foregroundStyle(.orange)
            .accessibilityLabel(hidesAmounts ? Text("Price went up") : Text("Price went up by \(MoneyFormatting.string(minorUnits: riseMinor))"))
            .accessibilityIdentifier("priceRise")
    }
}

/// "How to cancel Netflix": opens the service's own help page in the browser.
struct CancelGuideLink: View {
    let guide: CancelGuide

    var body: some View {
        Link(destination: guide.url) {
            Label("How to cancel \(guide.service)", systemImage: "arrow.up.right.square")
                .font(.footnote.weight(.medium))
        }
        // Borderless, so only the link is tappable, not the whole list row.
        .buttonStyle(.borderless)
        .foregroundStyle(Design.Palette.accent)
        .accessibilityHint(Text("Opens the service's help page in your browser"))
        .accessibilityIdentifier("howToCancel")
    }
}

/// A regular payment that went up: the old and new price, what the rise adds over a year, and
/// how to cancel it when it's a service on the bundled list.
struct PriceRiseRow: View {
    let rise: PriceRise

    /// "18%", written the way the reader's region writes percentages.
    private var percentText: String {
        (Double(rise.percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.md) {
                VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                    Text(verbatim: MerchantRenames.shown(rise.payment.merchant))
                    Text("Was \(MoneyFormatting.string(minorUnits: rise.previousAmountMinor)), now \(MoneyFormatting.string(minorUnits: rise.payment.amountMinor))")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
                Spacer(minLength: Design.Spacing.sm)
                VStack(alignment: .trailing, spacing: Design.Spacing.xxs) {
                    Label("Up \(percentText)", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Design.Palette.warning)
                    Text("\(MoneyFormatting.string(minorUnits: rise.yearlyRiseMinor)) more a year")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("priceWentUp")
            if let guide = CancelGuides.guide(for: rise.payment.merchant) {
                CancelGuideLink(guide: guide)
            }
        }
    }
}
