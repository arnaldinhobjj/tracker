import AccountKit
import SharedModels
import StoreKit
import SwiftUI

/// DayLedger Pro, presented as a sheet to signed-in users without a subscription. Everything that
/// works on the device alone stays free.
struct PaywallView: View {
    let subscriptions: SubscriptionManager
    let account: AccountController
    let configuration: AppConfiguration
    /// Closes the sheet. Nil when not presented as a sheet.
    var onClose: (() -> Void)?

    @State private var isSigningOut = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    if let onClose {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Not now", action: onClose)
                                .accessibilityIdentifier("closePaywall")
                        }
                    }
                }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                benefits
                FreeVersusProTable()
                if let steps = trialSteps {
                    TrialTimeline(steps: steps)
                }
                purchaseArea
                footer
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(colors: [Color.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.14), Color(.systemBackground)],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
        .task {
            await subscriptions.loadProduct()
            // Past subscribers get a different headline and, when the App Store allows one, an offer.
            await subscriptions.refreshWinBackOffers()
        }
        .alert(item: Binding(get: { subscriptions.error }, set: { subscriptions.error = $0 })) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
        .alert("DayLedger Pro", isPresented: Binding(get: { subscriptions.notice != nil }, set: { if !$0 { subscriptions.notice = nil } })) {
            Button("OK") {}
        } message: {
            Text(subscriptions.notice ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 80, height: 80)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHidden(true)
            if let welcomeBack = lapsedHeader {
                Text(welcomeBack.headline)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("paywallWelcomeBack")
                Text(welcomeBack.subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(variant.headline)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("paywallHeadline")
                Text(variant.subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: Returning subscribers

    /// The wording for someone whose subscription has ended, for one plan: with that plan's
    /// win-back offer when the App Store allows one. Nil for everyone else.
    private func lapsedCopy(for product: Product) -> LapsedPaywallCopy? {
        guard subscriptions.isLapsedSubscriber,
              let plan = ProPlan(productID: product.id),
              let period = product.subscription.flatMap({ SubscriptionManager.winBackPeriod(from: $0.subscriptionPeriod) }) else { return nil }
        return WinBack.copy(offer: subscriptions.winBackOffers[plan], regularPrice: product.price, regularPeriod: period,
                            regularDisplayPrice: recurringPrice(for: product))
    }

    /// The headline for a returning subscriber. Follows the selected plan, and falls back to the
    /// wording without an offer while the App Store products are still loading.
    private var lapsedHeader: LapsedPaywallCopy? {
        guard subscriptions.isLapsedSubscriber else { return nil }
        return subscriptions.product.flatMap(lapsedCopy(for:))
            ?? WinBack.copy(offer: nil, regularPrice: 0, regularPeriod: .init(unit: .month, value: 1), regularDisplayPrice: "")
    }

    /// This install's paywall experiment variant (A when the experiment isn't running). Fixed
    /// per install, so it never changes while the paywall is open.
    private var variant: PaywallVariant { Experiments.current?.paywallVariant ?? .a }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.lg) {
            Benefit(icon: "checkmark.circle", title: String(localized: "Free without Pro"), detail: String(localized: "Budgets with rollover, the payday forecast, savings goals, recaps and widgets stay free on this iPhone."))
            Benefit(icon: "sparkles", title: String(localized: "DayLedger AI"), detail: String(localized: "Ask about your spending and get suggestions from an anonymised summary. Nothing changes until you approve it."))
            Benefit(icon: "lock.icloud", title: String(localized: "Synced and backed up"), detail: String(localized: "End-to-end encrypted across your devices, so only you can read it. Visits too, if you choose."))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .designCard(padding: Design.Spacing.lg)
    }

    // MARK: Trial timeline

    /// How many days before the first charge the reminder arrives (`TrialReminderService`
    /// schedules the notification itself).
    private static let reminderLeadDays = TrialReminderService.daysBefore

    /// What happens between starting the free trial and the first charge on the selected plan.
    /// Nil when there is no free trial to show (not eligible, or the products haven't loaded).
    private var trialSteps: [TrialStep]? {
        guard subscriptions.introOfferDescription != nil,
              let product = subscriptions.product,
              let period = product.subscription?.introductoryOffer?.period else { return nil }
        return Self.makeTrialSteps(trial: period, price: recurringPrice(for: product), now: Date(), calendar: .current)
    }

    /// Today, the reminder (two days before the charge) and the first charge. For the one-week
    /// trial that is today, day 5 and day 7. The reminder is left out of a trial too short for it.
    static func makeTrialSteps(trial: Product.SubscriptionPeriod, price: String, now: Date, calendar: Calendar) -> [TrialStep]? {
        let unit: Calendar.Component
        switch trial.unit {
        case .day: unit = .day
        case .week: unit = .weekOfYear
        case .month: unit = .month
        case .year: unit = .year
        @unknown default: return nil
        }
        let today = calendar.startOfDay(for: now)
        guard let chargeDate = calendar.date(byAdding: unit, value: trial.value, to: today),
              let trialDays = calendar.dateComponents([.day], from: today, to: chargeDate).day, trialDays > 0 else { return nil }

        var steps = [TrialStep(id: 0, icon: "lock.open", when: String(localized: "Today"),
                               title: String(localized: "Full access"),
                               detail: String(localized: "Sync, backup and AI suggestions unlock straight away. Nothing to pay today."))]
        let reminderDay = trialDays - reminderLeadDays
        if reminderDay > 0, let reminderDate = calendar.date(byAdding: .day, value: reminderDay, to: today) {
            steps.append(TrialStep(id: 1, icon: "bell", when: String(localized: "Day \(reminderDay)"),
                                   title: String(localized: "Reminder"),
                                   detail: String(localized: "On \(dayAndMonth(reminderDate)) DayLedger notifies you that your trial ends in \(reminderLeadDays) days, if you allow notifications.")))
        }
        steps.append(TrialStep(id: 2, icon: "creditcard", when: String(localized: "Day \(trialDays)"),
                               title: String(localized: "First charge"),
                               detail: String(localized: "\(price) on \(dayAndMonth(chargeDate)), unless you cancel at least 24 hours before.")))
        return steps
    }

    /// E.g. "19 December".
    private static func dayAndMonth(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide))
    }

    @ViewBuilder
    private var purchaseArea: some View {
        VStack(spacing: 12) {
            if let product = subscriptions.product {
                if subscriptions.availablePlans.count > 1 {
                    planPicker
                }

                Button {
                    Task { await subscriptions.purchase() }
                } label: {
                    VStack(spacing: 2) {
                        if subscriptions.isPurchasing {
                            ProgressView().tint(.white)
                        } else if let trial = subscriptions.introOfferDescription {
                            Text("Start \(trial) free trial")
                                .font(.headline)
                        } else if let welcomeBack = lapsedCopy(for: product) {
                            Text(welcomeBack.button)
                                .font(.headline)
                        } else {
                            Text("Subscribe")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(subscriptions.isPurchasing || subscriptions.isRestoring)
                .accessibilityIdentifier("startTrial")

                Text(priceLine(for: product))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(subscriptions.winBackOffer == nil ? "paywallPrice" : "winBackOfferPrice")
                Text("Cancel anytime in Settings → Apple ID → Subscriptions, at least 24 hours before the renewal date. Payment is charged to your Apple ID.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if subscriptions.productLoadFailed {
                VStack(spacing: 8) {
                    Text("Couldn't reach the App Store.")
                        .font(.subheadline.weight(.medium))
                    Button("Try again") { Task { await subscriptions.loadProduct(); await subscriptions.refreshWinBackOffers() } }
                }
            } else {
                ProgressView()
                    .frame(minHeight: 52)
            }

            Button {
                Task { await subscriptions.restorePurchases() }
            } label: {
                if subscriptions.isRestoring {
                    ProgressView()
                } else {
                    Text("Restore purchases")
                }
            }
            .font(.subheadline.weight(.medium))
            .disabled(subscriptions.isRestoring || subscriptions.isPurchasing)
            .padding(.top, 4)
            .accessibilityIdentifier("restorePurchases")
        }
    }

    /// In the order of the install's experiment variant (A: yearly first, B: monthly first).
    /// Tapping a row selects that plan.
    private var planPicker: some View {
        VStack(spacing: 10) {
            ForEach(variant.planOrder(subscriptions.availablePlans), id: \.self) { plan in
                if let product = subscriptions.products[plan] {
                    PlanOption(title: planTitle(plan),
                               detail: planDetail(plan, product: product),
                               badge: planBadge(plan, product: product),
                               isSelected: subscriptions.selectedPlan == plan) {
                        subscriptions.select(plan)
                    }
                    .disabled(subscriptions.isPurchasing || subscriptions.isRestoring)
                    .accessibilityIdentifier(plan == .yearly ? "planYearly" : "planMonthly")
                }
            }
        }
    }

    /// The win-back offer's label on the plan that carries one; otherwise the yearly saving.
    private func planBadge(_ plan: ProPlan, product: Product) -> String? {
        if let offerBadge = lapsedCopy(for: product)?.badge { return offerBadge }
        return plan == .yearly ? subscriptions.yearlySavingPercent.map { String(localized: "Save \($0)%") } : nil
    }

    private func planTitle(_ plan: ProPlan) -> String {
        switch plan {
        case .monthly: return String(localized: "Monthly")
        case .yearly: return String(localized: "Yearly")
        }
    }

    private func planDetail(_ plan: ProPlan, product: Product) -> String {
        switch plan {
        case .monthly:
            return String(localized: "\(product.displayPrice)/month")
        case .yearly:
            if let perMonth = subscriptions.yearlyPricePerMonth {
                if let perWeek = Self.perWeek(product) {
                    return String(localized: "\(product.displayPrice)/year, which is \(perMonth)/month or \(perWeek)/week")
                }
                return String(localized: "\(product.displayPrice)/year, which is \(perMonth)/month")
            }
            return String(localized: "\(product.displayPrice)/year")
        }
    }

    /// The yearly price spread over 52 weeks in the store's currency, e.g. "£0.77". Rounded to
    /// the currency's usual precision; nil for a non-yearly product.
    static func perWeek(_ product: Product) -> String? {
        guard ProPlan(productID: product.id) == .yearly else { return nil }
        return (product.price / 52).formatted(product.priceFormatStyle)
    }

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 20) {
                if let terms = configuration.termsURL {
                    Link("Terms of Use", destination: terms)
                }
                if let privacy = configuration.privacyURL {
                    Link("Privacy Policy", destination: privacy)
                }
            }
            .font(.footnote)

            if let email = account.email {
                Text("Signed in as \(email)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button(isSigningOut ? "Signing out…" : "Sign out") {
                isSigningOut = true
                Task {
                    await account.signOut()
                    isSigningOut = false
                }
            }
            .font(.footnote)
            .disabled(isSigningOut)
            .accessibilityIdentifier("paywallSignOut")
        }
    }

    /// E.g. "£39.99/year".
    private func recurringPrice(for product: Product) -> String {
        ProPlan(productID: product.id) == .yearly ? String(localized: "\(product.displayPrice)/year")
                                                   : String(localized: "\(product.displayPrice)/month")
    }

    private func priceLine(for product: Product) -> String {
        let price = recurringPrice(for: product)
        if subscriptions.introOfferDescription != nil {
            return String(localized: "Then \(price) after the free trial")
        }
        if let welcomeBack = lapsedCopy(for: product) {
            return welcomeBack.priceLine
        }
        return price
    }
}

/// One selectable plan on the paywall.
private struct PlanOption: View {
    let title: String
    let detail: String
    /// E.g. "Save 33%". Nil for no badge.
    let badge: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                        if let badge {
                            Text(badge)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.accentColor, in: Capsule())
                        }
                    }
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color(.separator), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// One point on the paywall's trial timeline.
struct TrialStep: Identifiable, Equatable {
    let id: Int
    let icon: String
    /// E.g. "Today" or "Day 5".
    let when: String
    let title: String
    let detail: String
}

/// The steps of the free trial, top to bottom, joined by a line.
private struct TrialTimeline: View {
    let steps: [TrialStep]

    @ScaledMetric(relativeTo: .body) private var markerSize: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("How your free trial works")
                .font(.subheadline.weight(.semibold))
                .padding(.bottom, Design.Spacing.md)
                .accessibilityAddTraits(.isHeader)
            ForEach(steps) { step in
                row(step, isLast: step.id == steps.last?.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .designCard(padding: Design.Spacing.lg)
        .accessibilityIdentifier("trialTimeline")
    }

    private func row(_ step: TrialStep, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: Design.Spacing.md) {
            VStack(spacing: 0) {
                Image(systemName: step.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Design.Palette.accent)
                    .frame(width: markerSize, height: markerSize)
                    .background(Design.Palette.accentSoft, in: Circle())
                if !isLast {
                    Rectangle()
                        .fill(Design.Palette.accentSoft)
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(step.when)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Design.Palette.accent)
                Text(step.title)
                    .font(.subheadline.weight(.semibold))
                Text(step.detail)
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .padding(.bottom, isLast ? 0 : Design.Spacing.lg)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct Benefit: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Design.Palette.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Design.Palette.textSecondary)
            }
        }
    }
}

/// What stays free and what Pro adds, side by side. Each row reads as one sentence to VoiceOver
/// ("Synced and backed up: Pro").
private struct FreeVersusProTable: View {
    private struct Row: Identifiable {
        let id: String
        let title: String
        let isFree: Bool
    }

    private let rows = [
        Row(id: "budgets", title: String(localized: "Budgets with rollover and the payday forecast"), isFree: true),
        Row(id: "goals", title: String(localized: "Savings goals and recaps"), isFree: true),
        Row(id: "widgets", title: String(localized: "Widgets, Apple Watch and places"), isFree: true),
        Row(id: "sync", title: String(localized: "Synced and backed up"), isFree: false),
        Row(id: "ai", title: String(localized: "AI suggestions"), isFree: false),
        Row(id: "icons", title: String(localized: "Extra app icons"), isFree: false),
    ]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Design.Spacing.md, verticalSpacing: Design.Spacing.sm) {
            GridRow {
                Text(verbatim: "")
                    .accessibilityHidden(true)
                Text("Free")
                    .gridColumnAlignment(.center)
                Text("Pro")
                    .gridColumnAlignment(.center)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Design.Palette.textSecondary)
            .accessibilityHidden(true)
            ForEach(rows) { row in
                Divider()
                GridRow {
                    Text(row.title)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    mark(row.isFree)
                    mark(true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(row.title))
                .accessibilityValue(row.isFree ? Text("Free and Pro") : Text("Pro"))
                .accessibilityIdentifier("freeVersusPro.\(row.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .designCard(padding: Design.Spacing.lg)
        .accessibilityIdentifier("freeVersusPro")
    }

    private func mark(_ included: Bool) -> some View {
        Image(systemName: included ? "checkmark.circle.fill" : "minus")
            .foregroundStyle(included ? Design.Palette.accent : Design.Palette.textSecondary)
            .frame(minWidth: 36)
    }
}
