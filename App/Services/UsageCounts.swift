import AccountKit
import Foundation
import Networking
import Observation
import OSLog
import UIKit

/// The only steps DayLedger ever counts. Adding a case here also needs the `usage` Edge Function
/// and the `usage_events` table to accept it.
enum UsageStep: String, CaseIterable, Sendable {
    /// The app was opened for the first time (where onboarding starts).
    case onboardingReached = "onboarding_reached"
    case bankConnected = "bank_connected"
    case paywallShown = "paywall_shown"
    case trialStarted = "trial_started"
    case subscriptionStarted = "subscription_started"

    /// The steps sent with the paywall variant the install saw (see `Experiments`).
    var carriesPaywallVariant: Bool { self == .paywallShown || self == .trialStarted }
}

/// Everything one upload contains: nothing else leaves the device.
struct UsageReport: Encodable, Equatable, Sendable {
    struct Event: Encodable, Equatable, Sendable {
        let step: String
        /// UTC calendar day, `yyyy-MM-dd`. Never a time of day.
        let day: String
        /// The paywall variant (`a` or `b`), only on "paywall shown" and "trial started". Left
        /// out of the JSON when nil.
        var variant: String? = nil
    }

    /// Random, made when the user switches usage counts on. Not derived from the account, the
    /// email address or the device.
    let installID: String
    let appVersion: String
    let events: [Event]

    enum CodingKeys: String, CodingKey {
        case installID = "install_id"
        case appVersion = "app_version"
        case events
    }
}

protocol UsageSending: Sendable {
    func send(_ report: UsageReport) async throws
    /// Deletes everything stored for the install number.
    func forget(installID: String) async throws
}

/// Talks to the `usage` Edge Function with the public anon key only: never the user's session, so
/// the server can't tell which account (if any) a count belongs to.
struct BackendUsageSender: UsageSending {
    let endpoint: URL
    let anonKey: String
    var http: HTTPClient = URLSessionHTTPClient()

    func send(_ report: UsageReport) async throws {
        _ = try await http.sendValidated(request(body: try JSONEncoder().encode(report)))
    }

    func forget(installID: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["install_id": installID, "forget": true] as [String: Any])
        _ = try await http.sendValidated(request(body: body))
    }

    private func request(body: Data) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setBearer(anonKey)
        request.httpBody = body
        return request
    }
}

/// What the app looks like right now, reduced to the four facts the steps are derived from.
struct UsageSignals: Equatable {
    /// When the oldest bank connection was made, if any bank is connected.
    var firstBankConnection: Date?
    var paywallShown = false
    var subscription: Entitlement.Status?
    var isPurchasing = false
}

/// Opt-in, anonymous usage counts (Settings → Privacy & your data). Off by default.
///
/// The day each step was first reached is noted on this device only. Nothing is sent unless the
/// user switches the counts on; then each step is sent once, as a step name and a day, with the
/// app version and a random install number. "Paywall shown" and "trial started" also carry the
/// paywall variant the install saw (`Experiments`), so the two paywalls can be compared. Switching them off forgets the install number and asks
/// the server to delete what it holds for it.
@MainActor
final class UsageCounts {
    /// The instance of the running app (set by `start(in:)`).
    static private(set) var current: UsageCounts?

    enum Keys {
        static let enabled = "usageCounts.enabled"
        static let installID = "usageCounts.installID"
        static let days = "usageCounts.days"
        static let sent = "usageCounts.sent"
        /// Step raw value → the paywall variant when the step was reached.
        static let variants = "usageCounts.variants"
        static let pendingForgets = "usageCounts.pendingForgets"
    }

    private let defaults: UserDefaults
    private let sender: UsageSending?
    private let appVersion: String
    private let now: () -> Date
    /// This install's paywall variant, or nil when it isn't in the experiment.
    private let paywallVariant: @MainActor () -> PaywallVariant?
    /// A purchase was made while this instance was running (so a new trial or subscription is
    /// this install's doing, not an existing one being noticed).
    private var purchaseSeen = false
    /// Uploads and deletions run one after another, so a deletion can't overtake an upload.
    private var work: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?

    init(defaults: UserDefaults, sender: UsageSending?, appVersion: String, now: @escaping () -> Date = Date.init,
         paywallVariant: @escaping @MainActor () -> PaywallVariant? = { nil }) {
        self.defaults = defaults
        self.sender = sender
        self.appVersion = appVersion
        self.now = now
        self.paywallVariant = paywallVariant
    }

    // MARK: The setting

    var isEnabled: Bool { defaults.bool(forKey: Keys.enabled) }

    var installID: String? { defaults.string(forKey: Keys.installID) }

    func setEnabled(_ enabled: Bool) async {
        await enqueue { [self] in
            guard enabled != isEnabled else { return }
            if enabled {
                defaults.set(UUID().uuidString.lowercased(), forKey: Keys.installID)
                defaults.set(true, forKey: Keys.enabled)
            } else {
                if let installID {
                    defaults.set(pendingForgets + [installID], forKey: Keys.pendingForgets)
                }
                defaults.set(false, forKey: Keys.enabled)
                defaults.removeObject(forKey: Keys.installID)
                defaults.removeObject(forKey: Keys.sent)
            }
            await upload()
        }.value
    }

    /// Install numbers the server still has to be asked to forget: the one in use (if the counts
    /// are on) and every deletion that hasn't got through yet.
    static func deletionsOwed(in defaults: UserDefaults) -> [String] {
        var ids = defaults.stringArray(forKey: Keys.pendingForgets) ?? []
        if let current = defaults.string(forKey: Keys.installID), !ids.contains(current) { ids.append(current) }
        return ids
    }

    /// Wiping the app's preferences ("Delete all my data", deleting the account, a different
    /// account signing in) switches the counts off and forgets the install number. What was
    /// already sent must still be deleted, so the numbers owed are put back to be retried until
    /// the server confirms. Call with `deletionsOwed(in:)` taken before the wipe.
    static func keepDeletionsOwed(_ installIDs: [String], in defaults: UserDefaults) {
        guard !installIDs.isEmpty else { return }
        defaults.set(installIDs, forKey: Keys.pendingForgets)
    }

    // MARK: Steps

    /// The day each step was first reached (step raw value → `yyyy-MM-dd`), kept on this device.
    var notedDays: [String: String] {
        defaults.dictionary(forKey: Keys.days) as? [String: String] ?? [:]
    }

    /// The paywall variant noted with each step that carries one (step raw value → `a` or `b`).
    var notedVariants: [String: String] {
        defaults.dictionary(forKey: Keys.variants) as? [String: String] ?? [:]
    }

    var sentSteps: [String] { defaults.stringArray(forKey: Keys.sent) ?? [] }

    var pendingForgets: [String] { defaults.stringArray(forKey: Keys.pendingForgets) ?? [] }

    /// Notes the first time a step is reached. Later calls for the same step change nothing.
    func note(_ step: UsageStep, on date: Date? = nil) {
        var days = notedDays
        guard days[step.rawValue] == nil else { return }
        days[step.rawValue] = Self.day(date ?? now())
        defaults.set(days, forKey: Keys.days)
        if let variant = experimentVariant(for: step) {
            var variants = notedVariants
            variants[step.rawValue] = variant.rawValue
            defaults.set(variants, forKey: Keys.variants)
        }
        if isEnabled { enqueue { [self] in await upload() } }
    }

    /// The paywall variant to note with a step reached now. A trial only counts for the
    /// experiment when the paywall was first shown with a variant too: an install that saw the
    /// paywall before the experiment existed has its exposure on record without one, and a trial
    /// with a variant would then be a conversion with no matching exposure.
    private func experimentVariant(for step: UsageStep) -> PaywallVariant? {
        switch step {
        case .paywallShown:
            return paywallVariant()
        case .trialStarted:
            return notedVariants[UsageStep.paywallShown.rawValue].flatMap(PaywallVariant.init(rawValue:))
        default:
            return nil
        }
    }

    /// Derives the steps from the app's state.
    func observe(_ signals: UsageSignals) {
        if let connected = signals.firstBankConnection { note(.bankConnected, on: connected) }
        if signals.paywallShown { note(.paywallShown) }
        if signals.isPurchasing { purchaseSeen = true }
        switch signals.subscription {
        case .trial? where purchaseSeen:
            note(.trialStarted)
        case .active? where purchaseSeen || notedDays[UsageStep.trialStarted.rawValue] != nil:
            // Bought outright, or the trial counted earlier has become a paid subscription.
            note(.subscriptionStarted)
        default:
            break
        }
    }

    /// Sends whatever is still owed: deletions first, then steps not sent yet (only when on).
    func flush() async {
        await enqueue { [self] in await upload() }.value
    }

    private func upload() async {
        guard let sender else { return }
        for id in pendingForgets {
            do {
                try await sender.forget(installID: id)
                defaults.set(pendingForgets.filter { $0 != id }, forKey: Keys.pendingForgets)
            } catch {
                // Tried again with the next upload.
                Log.usage.info("Couldn't delete usage counts: \(error.localizedDescription, privacy: .public)")
            }
        }
        guard isEnabled, let installID else { return }
        let days = notedDays
        let variants = notedVariants
        let sent = Set(sentSteps)
        let events = UsageStep.allCases.compactMap { step -> UsageReport.Event? in
            guard !sent.contains(step.rawValue), let day = days[step.rawValue] else { return nil }
            let variant = step.carriesPaywallVariant ? variants[step.rawValue].flatMap(PaywallVariant.init(rawValue:)) : nil
            return UsageReport.Event(step: step.rawValue, day: day, variant: variant?.rawValue)
        }
        guard !events.isEmpty else { return }
        do {
            try await sender.send(UsageReport(installID: installID, appVersion: appVersion, events: events))
            defaults.set(sent.union(events.map(\.step)).sorted(), forKey: Keys.sent)
        } catch {
            // Tried again the next time the app is opened or a step is reached.
            Log.usage.info("Couldn't send usage counts: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = work
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        work = task
        return task
    }

    /// UTC calendar day: no time of day and no time zone leave the device.
    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Wiring

    /// Creates the running app's instance and starts watching the environment. UI tests, the
    /// developer account and builds without a backend never send anything.
    static func start(in environment: AppEnvironment) {
        if let observer = current?.activeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        // The paywall experiment is set up here because its results are recorded here.
        let experiments = Experiments.make(defaults: environment.defaults, isUITesting: environment.isUITesting)
        Experiments.current = experiments
        let counts = UsageCounts(
            defaults: environment.defaults,
            sender: environment.cloudREST == nil ? nil : makeSender(configuration: environment.configuration),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            paywallVariant: { [weak experiments] in experiments?.recordedPaywallVariant }
        )
        current = counts
        counts.note(.onboardingReached)
        counts.watch(environment)
        // Connecting a bank changes nothing observable. A new connection is synced straight away,
        // so look again after every bank sync (keeping whatever else listens to it)...
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [weak counts, weak environment] in
            synced?()
            guard let counts, let environment, UsageCounts.current === counts else { return }
            counts.observe(UsageCounts.signals(from: environment))
        }
        // ...and whenever the app comes to the front, which is also when anything that couldn't
        // be sent earlier is retried.
        counts.activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak counts, weak environment] _ in
            Task { @MainActor [weak counts, weak environment] in
                guard let counts, let environment else { return }
                counts.observe(UsageCounts.signals(from: environment))
                await counts.flush()
            }
        }
    }

    static func makeSender(configuration: AppConfiguration, http: HTTPClient = URLSessionHTTPClient()) -> UsageSending? {
        let supabase = SupabaseConfiguration(urlString: configuration.supabaseURL, anonKey: configuration.supabaseAnonKey)
        guard let endpoint = try? supabase.endpoint("functions/v1/usage") else { return nil }
        return BackendUsageSender(endpoint: endpoint, anonKey: supabase.anonKey, http: http)
    }

    static func signals(from environment: AppEnvironment) -> UsageSignals {
        UsageSignals(
            firstBankConnection: environment.bankService.connections().map(\.connectedAt).min(),
            paywallShown: environment.accountSheet == .paywall,
            subscription: environment.subscriptions.entitlement?.status,
            isPurchasing: environment.subscriptions.isPurchasing
        )
    }

    /// Looks again whenever the paywall opens or the subscription changes.
    private func watch(_ environment: AppEnvironment) {
        guard Self.current === self else { return }
        let signals = withObservationTracking {
            Self.signals(from: environment)
        } onChange: { [weak self, weak environment] in
            Task { @MainActor [weak self, weak environment] in
                guard let self, let environment else { return }
                self.watch(environment)
            }
        }
        observe(signals)
    }
}

extension Log {
    static let usage = Logger(subsystem: subsystem, category: "usage")
}
