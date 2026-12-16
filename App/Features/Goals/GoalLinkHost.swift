import SharedModels
import SwiftUI

/// Opens a goal's page when the savings goal widget is tapped (`dayledger://goal?id=<id>`).
/// The page shows in a sheet over whatever is on screen, with anything an earlier link opened
/// closed first so it can't cover it.
@MainActor
@Observable
final class GoalLinkCenter {
    static let shared = GoalLinkCenter()

    /// The goal asked for, waiting until the app is active.
    var pendingGoalID: String?
    /// The goal whose page is on screen.
    var presentedGoalID: String?

    /// Records a goal link. False when `url` isn't one, so other handlers can take it.
    @discardableResult
    func handle(url: URL) -> Bool {
        guard let id = GoalWidgetLink.goalID(from: url) else { return false }
        pendingGoalID = id
        return true
    }

    /// Shows the pending goal's page, closing a search result's page, a quick action's sheet or a
    /// payment's page first.
    func showPending(items: ItemLinkCenter? = nil, quickActions: QuickActionCenter? = nil,
                     router: NotificationRouter? = nil) {
        guard let id = pendingGoalID else { return }
        pendingGoalID = nil
        (items ?? .shared).close()
        (quickActions ?? .shared).presented = nil
        presentedGoalID = nil
        (router ?? .shared).closePresentedTransaction { [weak self] in
            self?.presentedGoalID = id
        }
    }

    /// Another link (a spending widget tap) leads elsewhere: close the goal's page so it doesn't
    /// cover where that link goes.
    func dismiss() {
        pendingGoalID = nil
        presentedGoalID = nil
    }

    /// Other data (sample data on or off, developer sign-in): drop what was asked for before.
    func reset() {
        pendingGoalID = nil
        presentedGoalID = nil
    }
}

extension View {
    /// At the app's root: shows the goal page a goal widget tap asks for.
    func goalLinks(environment: AppEnvironment) -> some View {
        modifier(GoalLinkHost(environment: environment))
    }
}

private struct GoalLinkHost: ViewModifier {
    let environment: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let center = GoalLinkCenter.shared
        content
            .sheet(item: Binding(get: { center.presentedGoalID.map { GoalLinkPage.ID(goalID: $0) } },
                                 set: { center.presentedGoalID = $0?.goalID })) { page in
                GoalLinkPage(environment: environment, goalID: page.goalID)
            }
            .onChange(of: center.pendingGoalID) { _, pending in
                if pending != nil, scenePhase == .active { center.showPending() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { center.showPending() }
            }
            .onChange(of: ObjectIdentifier(environment)) { _, _ in
                center.reset()
            }
            .task {
                // A launch from the widget: the tap arrived before the screens existed.
                center.showPending()
            }
    }
}

/// The goal's page, as the Goals list shows it, with a way to close it.
private struct GoalLinkPage: View {
    struct ID: Identifiable, Hashable {
        let goalID: String
        var id: String { goalID }
    }

    let environment: AppEnvironment
    let goalID: String
    @State private var model: GoalsModel
    @Environment(\.dismiss) private var dismiss

    init(environment: AppEnvironment, goalID: String) {
        self.environment = environment
        self.goalID = goalID
        _model = State(initialValue: GoalsModel(environment: environment))
    }

    var body: some View {
        NavigationStack {
            GoalDetailView(model: model, goalID: goalID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("goalLinkDone")
                    }
                }
        }
        .onAppear { model.reload() }
        // A sync can change or delete the goal while its page is open.
        .onChange(of: environment.cloudSync.lastSync) { model.reload() }
    }
}
