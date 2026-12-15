import AIKit
import CoreSpotlight
import SharedModels
import SwiftUI

extension View {
    /// At the app's root: opens the page a result in iPhone search, a budget alert or a renewal
    /// reminder leads to, as a sheet over whatever is on screen.
    func itemLinks(environment: AppEnvironment) -> some View {
        modifier(ItemLinkHost(environment: environment))
    }

    /// On a list: scrolls to the row `ItemLinkCenter` asks for (rows carry their `ItemLink` as
    /// `id`) and keeps it in `focused` for a moment, so the row can show `itemHighlight`.
    func itemFocus(_ focused: Binding<ItemLink?>, accepts: @escaping (ItemLink) -> Bool) -> some View {
        modifier(ItemFocus(focused: focused, accepts: accepts))
    }

    /// On a list row: the soft accent wash of the row a link led to.
    func itemHighlight(_ isOn: Bool) -> some View {
        listRowBackground(isOn ? Design.Palette.accentSoft : nil)
    }
}

/// True inside the page a link opened. A Budgets or Regular payments page that was already open
/// in Insights is covered by that page, and must leave the row to it.
private struct ItemLinkPageKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isItemLinkPage: Bool {
        get { self[ItemLinkPageKey.self] }
        set { self[ItemLinkPageKey.self] = newValue }
    }
}

/// Listens for results tapped in iPhone search and shows the page `ItemLinkCenter` asks for.
private struct ItemLinkHost: ViewModifier {
    /// UI tests open an item as a search result would: `-UITestOpenItem merchant:PureGym`.
    static let uiTestArgument = "-UITestOpenItem"

    let environment: AppEnvironment

    func body(content: Content) -> some View {
        let center = ItemLinkCenter.shared
        content
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
                NotificationRouter.shared.handle(searchItemIdentifier: identifier)
            }
            .sheet(item: Binding(get: { center.presented }, set: { center.presented = $0 })) { link in
                ItemLinkSheet(link: link, environment: environment)
            }
            // Other data (sample data on or off, developer sign-in): drop what was asked for before.
            .onChange(of: ObjectIdentifier(environment)) { _, _ in
                center.reset()
            }
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                guard environment.isUITesting, let flag = arguments.firstIndex(of: Self.uiTestArgument),
                      arguments.indices.contains(flag + 1) else { return }
                // A search result is tapped with the transactions already stored; the mock bank's
                // arrive with the first sync, so sync before opening the page it asks for.
                _ = await environment.transactionSync.sync()
                NotificationRouter.shared.handle(searchItemIdentifier: arguments[flag + 1])
            }
    }
}

/// The page of one item, with a way to close it.
private struct ItemLinkSheet: View {
    let link: ItemLink
    let environment: AppEnvironment
    /// Used until the Insights tab has been built and handed over its own figures.
    @State private var ownInsights: InsightsViewModel
    @State private var assistant: SpendingAssistant
    @State private var history: SpendingHistoryModel?
    @Environment(\.dismiss) private var dismiss

    init(link: ItemLink, environment: AppEnvironment) {
        self.link = link
        self.environment = environment
        _ownInsights = State(initialValue: InsightsViewModel(repository: environment.transactionRepository, settings: environment.settings))
        _assistant = State(initialValue: SpendingAssistant(
            repository: environment.transactionRepository,
            settings: environment.settings,
            provider: environment.aiProviders.first as? SpendingAIProvider,
            canUseAI: { [environment] in environment.proAccess == .available }
        ))
        let scope: SpendingHistoryModel.Scope?
        switch link {
        case .merchant(let merchant): scope = .merchant(merchant)
        case .category(let category): scope = .category(category)
        case .budget, .regularPayment: scope = nil
        }
        _history = State(initialValue: scope.map { SpendingHistoryModel(scope: $0, repository: environment.transactionRepository) })
    }

    var body: some View {
        let insights = ItemLinkCenter.shared.insights ?? ownInsights
        NavigationStack {
            page(insights)
                .environment(\.isItemLinkPage, true)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("itemLinkDone")
                    }
                }
        }
        // An alert or reminder is about this month, whichever month Insights was left on.
        .task(id: ObjectIdentifier(insights)) {
            if link.isRowInAList { insights.showCurrentMonth() }
        }
    }

    @ViewBuilder
    private func page(_ insights: InsightsViewModel) -> some View {
        switch link {
        case .budget:
            BudgetsDetailView(model: insights, assistant: assistant)
        case .regularPayment:
            RecurringPaymentsView(model: insights, reminders: environment.renewalReminders, defaults: environment.defaults)
        case .merchant, .category:
            if let history {
                SpendingHistoryView(model: history)
            }
        }
    }
}

/// Scrolls a list to the row a link asked for and holds it in `focused` while it is highlighted.
private struct ItemFocus: ViewModifier {
    /// Long enough for the page to be on screen with its rows laid out.
    static let settleDelay: Duration = .milliseconds(450)
    static let highlightTime: Duration = .seconds(2)

    @Binding var focused: ItemLink?
    let accepts: (ItemLink) -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isItemLinkPage) private var isItemLinkPage

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: ItemLinkCenter.shared.focus, initial: true) { _, link in
                    // Only the page the link opened takes the row, not the same page under it.
                    guard isItemLinkPage, let link, accepts(link) else { return }
                    // Taken: no other page, and no later visit to this one, acts on it again.
                    ItemLinkCenter.shared.focus = nil
                    focused = link
                    let binding = $focused
                    let reduce = reduceMotion
                    Task { @MainActor in
                        try? await Task.sleep(for: Self.settleDelay)
                        if reduce {
                            proxy.scrollTo(link, anchor: .center)
                        } else {
                            withAnimation { proxy.scrollTo(link, anchor: .center) }
                        }
                        try? await Task.sleep(for: Self.highlightTime)
                        guard binding.wrappedValue == link else { return }
                        withAnimation(reduce ? nil : .default) { binding.wrappedValue = nil }
                    }
                }
        }
    }
}
