import SharedModels
import SwiftUI

/// Settings → Notifications: the daily and weekly spending summaries and when they come, budget,
/// spending pace and large-payment alerts, the come-back and trial reminders, quiet hours and the
/// weekly limit on alerts.
struct NotificationSettingsSection: View {
    /// The notifications this section can turn on, each behind the same system permission.
    private enum Kind: String, Identifiable {
        case dailySummary, weeklySummary, budgetAlerts, paceAlert, lowBalance, regularChanges, largePaymentAlerts, comeBackNudges, trialReminder

        var id: String { rawValue }
    }

    let environment: AppEnvironment
    @Bindable var settings: AppSettings

    @State private var wasRefused = false
    /// The notification waiting behind the primer screen.
    @State private var primer: Kind?
    /// The one the user chose to go ahead with on the primer; turned on once the primer has closed.
    @State private var confirmed: Kind?
    /// `NotificationPreferences` and the two reminders' own switches read straight from the
    /// defaults; this redraws after a change.
    @State private var revision = 0

    private var preferences: NotificationPreferences { NotificationPreferences(defaults: environment.defaults) }
    private var lowBalance: LowBalanceAlertSettings { LowBalanceAlertSettings(defaults: environment.defaults) }

    /// The amounts offered, with the one chosen even if it's no longer on the list.
    private static func lowBalanceThresholds(including chosen: Int) -> [Int] {
        LowBalanceAlertService.thresholds.contains(chosen) ? LowBalanceAlertService.thresholds
                                                           : (LowBalanceAlertService.thresholds + [chosen]).sorted()
    }

    var body: some View {
        // `preferences` isn't observable: reading the revision redraws both sections after a change.
        let _ = revision
        Section {
            toggle("Daily summary", .dailySummary, isOn: settings.dailySummaryEnabled)
            if settings.dailySummaryEnabled {
                DatePicker("Time", selection: Binding(get: { Self.date(minutes: settings.dailySummaryMinutes) }, set: { setDailyTime($0) }),
                           displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("dailySummaryTime")
            }
            toggle("Weekly summary", .weeklySummary, isOn: settings.weeklySummaryEnabled)
            if settings.weeklySummaryEnabled {
                Picker("Day", selection: Binding(get: { preferences.weeklySummaryWeekday }, set: { weekday in
                    preferences.weeklySummaryWeekday = weekday
                    weeklyTimeChanged()
                })) {
                    ForEach(Self.weekdays(), id: \.self) { weekday in
                        Text(Self.weekdayName(weekday)).tag(weekday)
                    }
                }
                .accessibilityIdentifier("weeklySummaryDay")
                DatePicker("Time", selection: Binding(get: { Self.date(minutes: preferences.weeklySummaryMinutes) }, set: { date in
                    preferences.weeklySummaryMinutes = Self.minutes(of: date)
                    weeklyTimeChanged()
                }), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("weeklySummaryTime")
            }
            toggle("Budget alerts", .budgetAlerts, isOn: settings.budgetAlertsEnabled)
            toggle("Spending pace alert", .paceAlert, isOn: PaceAlertSettings(defaults: environment.defaults).isEnabled)
            toggle("Low balance warning", .lowBalance, isOn: lowBalance.isEnabled)
            if lowBalance.isEnabled {
                Picker("Below", selection: Binding(get: { lowBalance.thresholdMinor }, set: { minor in
                    Task {
                        await LowBalanceAlertService.current?.setThreshold(minor)
                        revision += 1
                    }
                })) {
                    ForEach(Self.lowBalanceThresholds(including: lowBalance.thresholdMinor), id: \.self) { minor in
                        Text(MoneyFormatting.string(minorUnits: minor)).tag(minor)
                    }
                }
                .accessibilityIdentifier("lowBalanceThreshold")
            }
            toggle("Price rises and new regular payments", .regularChanges,
                   isOn: SubscriptionChangeAlertSettings(defaults: environment.defaults).isEnabled)
            toggle("Large payments", .largePaymentAlerts, isOn: settings.largePaymentAlertsEnabled)
            if settings.largePaymentAlertsEnabled {
                Picker("Over", selection: Binding(get: { settings.largePaymentThresholdMinor },
                                                  set: { environment.largePaymentAlerts.setThreshold($0) })) {
                    ForEach(LargePaymentAlertService.thresholds, id: \.self) { minor in
                        Text(MoneyFormatting.string(minorUnits: minor)).tag(minor)
                    }
                }
                .accessibilityIdentifier("largePaymentThreshold")
            }
            toggle("Come-back reminders", .comeBackNudges, isOn: ComeBackNudgeSettings(defaults: environment.defaults).isEnabled)
            toggle("Trial ending reminder", .trialReminder, isOn: TrialReminderSettings(defaults: environment.defaults).isEnabled)
        } header: {
            Text("Notifications")
        } footer: {
            if wasRefused {
                Text("Notifications are off for DayLedger. Turn them on in the Settings app → DayLedger → Notifications.")
            } else {
                Text("The daily summary says what you've spent, from DayLedger's latest bank update. The weekly summary comes on the day and time you choose (Sunday evening at first) and compares the last seven days with the seven before. Budget alerts tell you when a category reaches 80% of its monthly budget, and if it goes over (set budgets in Insights). The spending pace alert comes at most once a month, between the 10th and the 25th, if your budgeted categories are on track to end the month over their budgets. The low balance warning comes at most once before each payday, if your balances minus the regular payments due before payday fall below the amount you choose. Price rises and new regular payments tells you when a regular payment's latest charge is more than the one before, and when DayLedger finds a new one. Large payments tells you about each payment over the amount you choose. Come-back reminders are one notification after a week without opening DayLedger and a last one after three weeks, then nothing. The trial ending reminder comes two days before a free trial becomes a paid subscription.")
            }
        }
        .sheet(item: $primer, onDismiss: primerClosed) { kind in
            NotificationPrimerView(onContinue: {
                confirmed = kind
                primer = nil
            }, onNotNow: {
                primer = nil
            })
        }

        Section {
            Toggle("Quiet hours", isOn: Binding(get: { preferences.quietHoursEnabled }, set: { enabled in
                preferences.quietHoursEnabled = enabled
                policyChanged()
            }))
            .accessibilityIdentifier("quietHours")
            if preferences.quietHoursEnabled {
                DatePicker("From", selection: Binding(get: { Self.date(minutes: preferences.quietHoursStartMinutes) }, set: { date in
                    preferences.quietHoursStartMinutes = Self.minutes(of: date)
                    policyChanged()
                }), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("quietHoursStart")
                DatePicker("Until", selection: Binding(get: { Self.date(minutes: preferences.quietHoursEndMinutes) }, set: { date in
                    preferences.quietHoursEndMinutes = Self.minutes(of: date)
                    policyChanged()
                }), displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("quietHoursEnd")
            }
            Picker("Alerts a week", selection: Binding(get: { preferences.weeklyAlertCap }, set: { cap in
                preferences.weeklyAlertCap = cap
                policyChanged()
            })) {
                ForEach(Self.capChoices(including: preferences.weeklyAlertCap), id: \.self) { cap in
                    if cap == 0 {
                        Text("No limit").tag(cap)
                    } else {
                        Text("Up to \(cap)").tag(cap)
                    }
                }
            }
            .accessibilityIdentifier("weeklyAlertCap")
        } header: {
            Text("Quiet hours and limits")
        } footer: {
            VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                Text("During quiet hours, budget alerts, the spending pace alert, the low balance warning, price rise and new regular payment alerts, large-payment alerts, come-back reminders and payment reminders wait until quiet hours end. The weekly limit counts budget alerts, the spending pace alert, the low balance warning, price rise and new regular payment alerts, large-payment alerts and come-back reminders over any seven days; once it's reached, further alerts aren't sent. Summaries always come at the time you chose.")
                if summaryIsInQuietHours {
                    Label("A summary is set for a time inside your quiet hours. It will still come at that time.",
                          systemImage: "exclamationmark.circle")
                        .foregroundStyle(Design.Palette.warning)
                        .accessibilityIdentifier("summaryInQuietHours")
                }
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ kind: Kind, isOn: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { set(kind, $0) }))
            .accessibilityIdentifier(kind.rawValue)
    }

    /// Whether a summary that is switched on falls inside quiet hours that are switched on.
    private var summaryIsInQuietHours: Bool {
        guard let quietHours = preferences.policy.quietHours else { return false }
        let times = (settings.dailySummaryEnabled ? [settings.dailySummaryMinutes] : [])
            + (settings.weeklySummaryEnabled ? [preferences.weeklySummaryMinutes] : [])
        return times.contains { quietHours.contains(Self.date(minutes: $0)) }
    }

    /// Turning one on for the first time shows the primer before the system's permission prompt.
    private func set(_ kind: Kind, _ enabled: Bool) {
        Task {
            var undecided = false
            // The trial reminder asks for permission itself, once there is a trial to remind about.
            if enabled, kind != .trialReminder { undecided = await environment.notificationScheduler.permissionIsUndecided() }
            if NotificationPrimer.shouldShow(enabling: enabled, permissionIsUndecided: undecided) {
                primer = kind
            } else {
                await apply(kind, enabled)
            }
        }
    }

    private func primerClosed() {
        guard let kind = confirmed else { return }
        confirmed = nil
        Task { await apply(kind, true) }
    }

    private func apply(_ kind: Kind, _ enabled: Bool) async {
        let isOn: Bool
        switch kind {
        case .dailySummary: isOn = await environment.dailySummary.setEnabled(enabled)
        case .weeklySummary: isOn = await environment.weeklySummary.setEnabled(enabled)
        case .budgetAlerts: isOn = await environment.budgetAlerts.setEnabled(enabled)
        case .paceAlert: isOn = await PaceAlertService.current?.setEnabled(enabled) ?? false
        case .lowBalance: isOn = await LowBalanceAlertService.current?.setEnabled(enabled) ?? false
        case .regularChanges: isOn = await SubscriptionChangeAlertService.current?.setEnabled(enabled) ?? false
        case .largePaymentAlerts: isOn = await environment.largePaymentAlerts.setEnabled(enabled)
        case .comeBackNudges: isOn = await ComeBackNudgeService.current?.setEnabled(enabled) ?? false
        case .trialReminder: isOn = await environment.subscriptions.trialReminder?.setEnabled(enabled) ?? false
        }
        revision += 1
        wasRefused = enabled && !isOn
        // An alert of a kind just turned off may be waiting for quiet hours to end: remove it.
        if !isOn, let scheduler = environment.notificationScheduler as? PolicyNotificationScheduler {
            switch kind {
            case .budgetAlerts:
                // The pace alert shares the prefix but has its own switch.
                scheduler.cancelHeldAlerts(withPrefix: NotificationRoute.budgetPrefix, excluding: PaceAlertService.notificationPrefix)
            case .paceAlert: scheduler.cancelHeldAlerts(withPrefix: PaceAlertService.notificationPrefix)
            case .lowBalance: scheduler.cancelHeldAlerts(withPrefix: LowBalanceAlertService.notificationPrefix)
            case .regularChanges: scheduler.cancelHeldAlerts(withPrefix: SubscriptionChangeAlertService.notificationPrefix)
            case .largePaymentAlerts: scheduler.cancelHeldAlerts(withPrefix: NotificationRoute.largePaymentPrefix)
            case .dailySummary, .weeklySummary, .comeBackNudges, .trialReminder: break
            }
        }
    }

    private func setDailyTime(_ date: Date) {
        settings.dailySummaryMinutes = Self.minutes(of: date)
        Task { await environment.dailySummary.update() }
    }

    private func weeklyTimeChanged() {
        revision += 1
        Task { await environment.weeklySummary.update() }
    }

    /// Quiet hours or the cap changed: reminders already waiting move to fit.
    private func policyChanged() {
        revision += 1
        Task { await (environment.notificationScheduler as? PolicyNotificationScheduler)?.preferencesChanged() }
    }

    // MARK: - Times and days

    private static func date(minutes: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private static func minutes(of date: Date, calendar: Calendar = .current) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// The seven weekdays (`Calendar`'s numbers, 1 is Sunday), starting with the week's first day
    /// where the user lives.
    private static func weekdays(calendar: Calendar = .current) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }

    private static func weekdayName(_ weekday: Int, calendar: Calendar = .current) -> String {
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }

    /// The caps on offer, with the stored one added if it isn't among them, so the picker always
    /// has a row for the current value.
    private static func capChoices(including current: Int) -> [Int] {
        NotificationPreferences.alertCapChoices.contains(current)
            ? NotificationPreferences.alertCapChoices
            : (NotificationPreferences.alertCapChoices + [current]).sorted()
    }
}
