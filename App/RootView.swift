import AIKit
import AuthenticationServices
import SwiftUI

struct RootView: View {
    enum Tab: Hashable { case today, insights, places, suggestions, settings }

    let environment: AppEnvironment
    @State private var today: TodayViewModel
    @State private var insights: InsightsViewModel
    @State private var spendingAssistant: SpendingAssistant
    @State private var bankModel: BankConnectionViewModel
    @State private var assistant: AssistantViewModel
    @State private var selectedTab = Tab.today
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    init(environment: AppEnvironment) {
        self.environment = environment
        _today = State(initialValue: TodayViewModel(
            repository: environment.transactionRepository,
            bank: environment.bankService,
            sync: environment.transactionSync,
            hiddenRegularPayments: { [settings = environment.settings] in settings.hiddenRegularPayments },
            budgets: { [settings = environment.settings] in settings.categoryBudgets }
        ))
        _insights = State(initialValue: InsightsViewModel(repository: environment.transactionRepository, settings: environment.settings))
        _spendingAssistant = State(initialValue: SpendingAssistant(
            repository: environment.transactionRepository,
            settings: environment.settings,
            provider: environment.aiProviders.first as? SpendingAIProvider,
            canUseAI: { [environment] in environment.proAccess == .available }
        ))
        _bankModel = State(initialValue: BankConnectionViewModel(bank: environment.bankService, sync: environment.transactionSync))
        _assistant = State(initialValue: AssistantViewModel(environment: environment))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView(model: today, repository: environment.transactionRepository, connectBank: connectBank) {
                insights.reload()
                // Categories affect the widget, which visits a payment is matched to, and the account.
                Task { await environment.coordinator.request([.widget, .calendar, .cloud]) }
            }
                .tabItem { Label("Today", systemImage: "sterlingsign.circle") }
                .tag(Tab.today)

            InsightsView(model: insights, assistant: spendingAssistant, environment: environment)
                .tabItem { Label("Insights", systemImage: "chart.bar.xaxis") }
                .tag(Tab.insights)

            PlacesView(environment: environment)
                .tabItem { Label("Places", systemImage: "mappin.and.ellipse") }
                .tag(Tab.places)

            AssistantView(environment: environment, model: assistant)
                .tabItem { Label("Suggest", systemImage: "sparkles") }
                .tag(Tab.suggestions)

            SettingsView(environment: environment, bankModel: bankModel, assistant: assistant, onDataErased: dataErased)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .onAppear {
            spendingAssistant.onTransactionsChanged = { [today, insights, environment] in
                today.reloadFromCache()
                insights.reload()
                Task { await environment.coordinator.request([.widget, .calendar, .cloud]) }
            }
        }
        // Siri, Shortcuts or a notification asked for a tab.
        .onChange(of: AppNavigation.shared.requestedTab, initial: true) { _, tab in
            guard let tab else { return }
            selectedTab = tab
            AppNavigation.shared.requestedTab = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await today.onAppear() }
            }
        }
        .onChange(of: environment.cloudSync.lastSync) { _, _ in
            // Pulled changes from another device.
            today.reloadFromCache()
            insights.reload()
        }
        .onChange(of: bankModel.connections) { _, _ in
            today.reloadFromCache()
            insights.reload()
            environment.widgetPublisher.publish()
        }
        .alert(item: $bankModel.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private func connectBank() {
        Task {
            await bankModel.connect(using: webAuthenticationSession)
            today.reloadFromCache()
        }
    }

    private func dataErased() {
        bankModel.reload()
        today.reloadFromCache()
        insights.showCurrentMonth()
        selectedTab = .today
    }
}
