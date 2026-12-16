import Observation
import SwiftData
import SwiftUI
import UserNotifications

@main
@MainActor
struct DayLedgerApp: App {
    @State private var root = AppRoot()
    /// Home Screen quick actions (Today, Add to a goal, Search).
    @UIApplicationDelegateAdaptor(QuickActionAppDelegate.self) private var quickActionDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // BGProcessingTask handlers must be registered before launch finishes. (The app refresh
        // task is handled by SwiftUI's `.backgroundTask` below.)
        BackgroundRefresh.registerProcessing()
        MetricsReporter.shared.start()
        // Budget alerts and the daily summary also show while DayLedger is open.
        UNUserNotificationCenter.current().delegate = ForegroundNotificationPresenter.shared
        WeeklyReviewNotificationDelegate.install()
        // Feature tips (TipKit). Hidden for the whole run under UI tests.
        FeatureTips.configure()
    }

    var body: some Scene {
        WindowGroup {
            FirstRunView(environment: root.environment)
                .weeklyReview(environment: root.environment)
                // Settings → Appearance: System, Light or Dark, for every screen and sheet.
                .appAppearance(defaults: root.environment.defaults)
                // Today's eye button: "••••" in place of amounts on every screen that reads it.
                .discreetAmounts(defaults: root.environment.defaults)
                // A new environment (developer sign-in or sign-out) starts every screen afresh.
                .id(ObjectIdentifier(root.environment))
                .onOpenURL { url in
                    // `dayledger://auth-callback` (a sign-in link) and the widget's links
                    // (`dayledger://today`, and `?transaction=<id>` for one of its rows) are
                    // handled here. Bank and Google sign-ins come back through
                    // ASWebAuthenticationSession, not through this handler.
                    // The goal widget's `dayledger://goal?id=<id>` opens that goal's page.
                    if !root.environment.account.handleOpenURL(url), !GoalLinkCenter.shared.handle(url: url),
                       NotificationRouter.shared.handle(url: url) != nil {
                        GoalLinkCenter.shared.dismiss()
                    }
                }
                // A result tapped in iPhone search (the user-activity handler), and the page a
                // search result, budget alert or renewal reminder leads to.
                .itemLinks(environment: root.environment)
                .quickActions(environment: root.environment)
                .goalLinks(environment: root.environment)
                // A transaction's page shows where the payment was made, from this environment's
                // visits (also when a notification or the widget opens the page).
                .onChange(of: ObjectIdentifier(root.environment), initial: true) { _, _ in
                    TransactionVisitLookup.shared.visits = root.environment.visitRepository
                }
        }
        .modelContainer(root.environment.modelContainer)
        .onChange(of: scenePhase) { _, phase in
            let environment = root.environment
            environment.appLock.sceneDidChange(to: phase)
            switch phase {
            case .active:
                // Every launch, not only when going to the background, so refreshes keep coming
                // even if the app is never backgrounded normally (e.g. it's killed).
                BackgroundRefresh.schedule()
                // Midnight rollover while the app was closed: update the widget straight away.
                environment.widgetPublisher.publish()
                Task { await environment.appDidBecomeActive() }
            case .background:
                BackgroundRefresh.schedule()
                BackgroundRefresh.scheduleProcessing()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskIdentifier)) {
            await root.environment.performBackgroundRefresh()
        }
    }
}

/// Owns the app's `AppEnvironment`. Debug builds replace it when the developer account signs in
/// or out, because that account runs on mock services.
@MainActor
@Observable
final class AppRoot {
    private(set) var environment: AppEnvironment

    init() {
        environment = AppEnvironment.makeDefault()
        wire()
    }

    private func wire() {
        environment.account.onDeveloperSessionChanged = { [weak self] in
            self?.rebuild()
        }
        BackgroundRefresh.processingHandler = { [weak self] in
            await self?.environment.performBackgroundProcessing()
        }
        // Don't submit the app refresh request here: SwiftUI registers the `.backgroundTask`
        // handler only once the scene exists, and submitting before that is an assertion failure.
        // It is scheduled when the app becomes active (every launch) and goes to the background.
    }

    private func rebuild() {
        environment.shutDown()
        environment = AppEnvironment.makeDefault()
        wire()
    }
}
