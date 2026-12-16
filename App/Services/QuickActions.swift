import Observation
import SharedModels
import SwiftUI
import UIKit

/// The Home Screen quick actions (touch and hold DayLedger's icon): Today, Add to a goal and
/// Search. They are set from the app at launch (`UIApplication.shortcutItems`), so they show
/// once DayLedger has been opened, and they only open screens: nothing is read, sent or synced.
enum QuickAction: String, CaseIterable, Sendable {
    case today = "app.dayledger.quick.today"
    case addToGoal = "app.dayledger.quick.add-to-goal"
    case search = "app.dayledger.quick.search"

    /// The action a tapped shortcut stands for. Nil for anything that isn't DayLedger's.
    init?(shortcutType type: String) {
        self.init(rawValue: type)
    }

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .addToGoal: return String(localized: "Add to a goal")
        case .search: return String(localized: "Search")
        }
    }

    var subtitle: String? {
        switch self {
        case .today: return String(localized: "What you've spent today")
        case .addToGoal: return String(localized: "Put money aside")
        case .search: return String(localized: "Find a payment")
        }
    }

    /// An SF Symbol.
    var systemImage: String {
        switch self {
        case .today: return "sun.max"
        case .addToGoal: return "target"
        case .search: return "magnifyingglass"
        }
    }

    /// The tab that is shown under the screen the action opens.
    var tab: RootView.Tab {
        switch self {
        case .today, .search: return .today
        case .addToGoal: return .insights
        }
    }

    /// The sheet the action opens over its tab. Nil: the tab is the whole destination.
    var sheet: QuickActionSheet? {
        switch self {
        case .today: return nil
        case .addToGoal: return .addToGoal
        case .search: return .search
        }
    }

    /// In the order they appear on the Home Screen menu (top to bottom).
    static let menuOrder: [QuickAction] = [.today, .addToGoal, .search]

    var shortcutItem: UIApplicationShortcutItem {
        UIApplicationShortcutItem(type: rawValue,
                                  localizedTitle: title,
                                  localizedSubtitle: subtitle,
                                  icon: UIApplicationShortcutIcon(systemImageName: systemImage),
                                  userInfo: nil)
    }
}

/// The screens a quick action shows over the app.
enum QuickActionSheet: String, Identifiable, Sendable {
    case addToGoal
    case search
    /// Add a payment by hand, over Today. Not on the Home Screen menu: the Control Centre's
    /// "Add payment" control asks for it (`AddPaymentRoute`).
    case addPayment

    var id: String { rawValue }
}

/// What to do with the goals when "Add to a goal" is tapped. Pure, so it can be unit tested.
enum AddToGoalStep: Equatable {
    /// No goals yet: the goals list, which offers to add the first one.
    case createFirstGoal
    /// One goal that still needs money: straight to adding money to it.
    case addMoney(goalID: String)
    /// Pick which goal, from the goals still short of their target (or all, when every goal
    /// has been reached).
    case pick(goalIDs: [String])

    /// - Parameter goals: The goals being saved for (`GoalsOverview.goals`): goals marked as done
    ///   (`CompletedGoals`) must be left out, so they are never offered here.
    init(goals: [SavingsGoal]) {
        guard !goals.isEmpty else {
            self = .createFirstGoal
            return
        }
        let open = goals.filter { $0.remainingMinor > 0 }
        let candidates = open.isEmpty ? goals : open
        if candidates.count == 1, let only = candidates.first {
            self = .addMoney(goalID: only.id)
        } else {
            self = .pick(goalIDs: candidates.map(\.id))
        }
    }
}

/// Holds the quick action that was tapped until the app's screens are up to show it.
@MainActor
@Observable
final class QuickActionCenter {
    static let shared = QuickActionCenter()

    /// The action waiting to be shown.
    var pending: QuickAction?
    /// A sheet asked for from elsewhere (the Control Centre's "Add payment"), waiting to be shown
    /// over Today the same way.
    var pendingSheet: QuickActionSheet?
    /// The sheet on screen.
    var presented: QuickActionSheet?

    /// Records a tapped shortcut. Returns false when it isn't one of DayLedger's.
    @discardableResult
    func perform(shortcutType type: String) -> Bool {
        guard let action = QuickAction(shortcutType: type) else { return false }
        pending = action
        return true
    }

    /// Shows the pending action: its tab through `AppNavigation`, and its sheet. Something an
    /// earlier link, notification or widget tap opened is closed first, so it can't cover it.
    func showPending(navigation: AppNavigation? = nil, items: ItemLinkCenter? = nil, router: NotificationRouter? = nil) {
        let navigation = navigation ?? .shared
        let items = items ?? .shared
        if let sheet = pendingSheet {
            pendingSheet = nil
            pending = nil
            navigation.requestedTab = .today
            items.close()
            // A payment's page a widget row or notification opened is presented by UIKit, apart
            // from SwiftUI's sheets: close it first, or the form couldn't show over it.
            (router ?? .shared).closePresentedTransaction { [weak self] in
                self?.presented = sheet
            }
            return
        }
        guard let action = pending else { return }
        pending = nil
        if action == .today {
            // The same as the widget's link: Today, with anything on top of it closed.
            NotificationRouter.shared.handle(url: URL(string: "dayledger://today")!)
        } else {
            navigation.requestedTab = action.tab
            items.close()
        }
        presented = action.sheet
    }

    /// Asks for `sheet` over Today; it shows once the app is active (`QuickActionHost`).
    func request(sheet: QuickActionSheet) {
        pendingSheet = sheet
    }

    /// Other data (sample data on or off, developer sign-in): drop what was asked for before.
    func reset() {
        pending = nil
        pendingSheet = nil
        presented = nil
    }

    /// Puts DayLedger's quick actions on its Home Screen icon.
    static func install(on application: UIApplication) {
        application.shortcutItems = QuickAction.menuOrder.map(\.shortcutItem)
    }
}

// MARK: - Receiving the tap

/// Receives quick actions: one that launched the app arrives with the scene's connection
/// options, one tapped while it was running goes to the scene delegate.
@MainActor
final class QuickActionAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        QuickActionCenter.install(on: application)
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            QuickActionCenter.shared.perform(shortcutType: item.type)
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }
}

/// Only handles quick actions; SwiftUI still runs the scene and its window.
@MainActor
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(QuickActionCenter.shared.perform(shortcutType: shortcutItem.type))
    }
}

// MARK: - Showing it

extension View {
    /// At the app's root: shows the screen a Home Screen quick action asks for.
    func quickActions(environment: AppEnvironment) -> some View {
        modifier(QuickActionHost(environment: environment))
    }
}

private struct QuickActionHost: ViewModifier {
    /// UI tests tap a quick action this way: `-UITestQuickAction search`.
    static let uiTestArgument = "-UITestQuickAction"

    let environment: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let center = QuickActionCenter.shared
        content
            .sheet(item: Binding(get: { center.presented }, set: { center.presented = $0 })) { sheet in
                QuickActionSheetView(sheet: sheet, environment: environment)
            }
            // A tap while the app was in the background is shown once it is active again.
            .onChange(of: center.pending) { _, pending in
                if pending != nil, scenePhase == .active { center.showPending() }
            }
            .onChange(of: center.pendingSheet) { _, sheet in
                if sheet != nil, scenePhase == .active { center.showPending() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { center.showPending() }
            }
            .onChange(of: ObjectIdentifier(environment)) { _, _ in
                center.reset()
            }
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                if environment.isUITesting, let flag = arguments.firstIndex(of: Self.uiTestArgument),
                   arguments.indices.contains(flag + 1),
                   let action = QuickAction.allCases.first(where: { "\($0)" == arguments[flag + 1] }) {
                    center.pending = action
                } else if environment.isUITesting, let flag = arguments.firstIndex(of: Self.uiTestArgument),
                          arguments.indices.contains(flag + 1), arguments[flag + 1] == "addPayment" {
                    // The Control Centre's "Add payment" control.
                    AddPaymentRoute.open(center: center)
                }
                // A launch from a quick action: the tap arrived before the screens existed.
                center.showPending()
            }
    }
}

/// The screen a quick action opened, with a way to close it.
private struct QuickActionSheetView: View {
    let sheet: QuickActionSheet
    let environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    /// A payment was changed from Search, or added by hand. Today, Insights and the recap sit under this sheet and
    /// don't reappear when it closes, so they are reloaded the way `RootView` reloads them after
    /// the weekly review (also a sheet over them); the widget, calendar and cloud are updated too.
    private func transactionChanged() {
        WeeklyReviewLauncher.shared.noteSavedChanges()
        environment.coordinator.schedule([.widget, .calendar, .cloud])
    }

    var body: some View {
        if sheet == .addPayment {
            // The form has its own navigation bar, with Cancel and Add.
            AddTransactionView(repository: environment.transactionRepository) {
                transactionChanged()
            }
        } else {
            navigationSheet
        }
    }

    private var navigationSheet: some View {
        NavigationStack {
            Group {
                switch sheet {
                case .addToGoal:
                    QuickAddToGoalView(environment: environment)
                case .addPayment:
                    EmptyView()
                case .search:
                    HistoryView(model: HistoryViewModel(repository: environment.transactionRepository)) {
                        // A category changed from the search: the same as an edit on Today.
                        transactionChanged()
                    }
                    // The history's rows link by value; on Today the stack's root declares this.
                    .navigationDestination(for: BankTransaction.self) { transaction in
                        TransactionDetailView(model: TransactionDetailModel(transaction: transaction,
                                                                            repository: environment.transactionRepository) {
                            transactionChanged()
                        })
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("quickActionDone")
                }
            }
        }
    }
}

/// "Add to a goal": straight to the amount when there is one goal, a short list to pick from
/// when there are several, and the goals list (to add the first one) when there are none.
private struct QuickAddToGoalView: View {
    let environment: AppEnvironment
    @State private var model: GoalsModel
    @State private var addingTo: SavingsGoal?
    /// The single goal's sheet opens by itself only once.
    @State private var hasOpenedOnlyGoal = false

    init(environment: AppEnvironment) {
        self.environment = environment
        _model = State(initialValue: GoalsModel(environment: environment))
    }

    var body: some View {
        let step = AddToGoalStep(goals: model.overview.goals)
        Group {
            switch step {
            case .createFirstGoal:
                GoalsListView(environment: environment)
            case .addMoney, .pick:
                List {
                    Section {
                        ForEach(model.overview.goals.filter { goal in stepIDs(step).contains(goal.id) }) { goal in
                            Button {
                                addingTo = goal
                            } label: {
                                GoalRow(goal: goal)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("quickGoalRow")
                        }
                    } footer: {
                        Text("Choose the goal to put money aside for.")
                    }
                }
                .navigationTitle("Add to a goal")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .sheet(item: $addingTo, onDismiss: { model.reload() }) { goal in
            AddMoneyView(model: model, goal: goal)
        }
        .onAppear {
            model.reload()
            if case .addMoney(let id) = AddToGoalStep(goals: model.overview.goals), !hasOpenedOnlyGoal {
                hasOpenedOnlyGoal = true
                addingTo = model.goal(id: id)
            }
        }
    }

    private func stepIDs(_ step: AddToGoalStep) -> [String] {
        switch step {
        case .createFirstGoal: return []
        case .addMoney(let id): return [id]
        case .pick(let ids): return ids
        }
    }
}
