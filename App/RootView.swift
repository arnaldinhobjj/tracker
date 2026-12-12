import AIKit
import AuthenticationServices
import StoreKit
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
    @State private var reviewPrompter: ReviewPrompter
    @State private var recap: MonthlyRecapModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.requestReview) private var requestReview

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
        _reviewPrompter = State(initialValue: ReviewPrompter(defaults: environment.defaults))
        _recap = State(initialValue: MonthlyRecapModel(environment: environment))
    }

    var body: some View {
        VStack(spacing: 0) {
            // On every tab while the app is showing sample data (nothing otherwise).
            SampleDataBanner()
            // "Your recap is ready", from the 1st to the 7th (nothing otherwise).
            MonthlyRecapBanner(model: recap)
            tabs
        }
        .monthlyRecapStory(recap)
        .task { recap.reload() }
        // A refresh that just finished may have brought in the rest of last month.
        .onChange(of: today.isRefreshing) { _, isRefreshing in
            if !isRefreshing { recap.reload() }
        }
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            TodayView(model: today, repository: environment.transactionRepository, connectBank: connectBank) {
                insights.reload()
                recap.reload()
                // Categories affect the widget, which visits a payment is matched to, and the account.
                Task { await environment.coordinator.request([.widget, .calendar, .cloud]) }
            }
                .tabItem { Label("Today", systemImage: "sterlingsign.circle") }
                .tag(Tab.today)

            InsightsView(model: insights, assistant: spendingAssistant, environment: environment)
                // The way back to last month's recap once its banner has gone.
                .safeAreaInset(edge: .bottom, spacing: 0) { MonthlyRecapEntry(model: recap) }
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
            spendingAssistant.onTransactionsChanged = { [today, insights, recap, environment] in
                today.reloadFromCache()
                insights.reload()
                recap.reload()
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
                // A new month may have started while the app was away.
                recap.reload()
                Task { await askForReviewIfGoodMoment() }
            }
        }
        // The launch itself: the scene can already be active when this view first appears.
        .task { await askForReviewIfGoodMoment() }
        .onChange(of: environment.cloudSync.lastSync) { _, _ in
            // Pulled changes from another device.
            today.reloadFromCache()
            insights.reload()
            recap.reload()
        }
        .onChange(of: WeeklyReviewLauncher.shared.savedChanges) { _, _ in
            // A category changed in the weekly review, which covers these screens as a sheet.
            today.reloadFromCache()
            insights.reload()
            recap.reload()
        }
        .onChange(of: bankModel.connections) { _, _ in
            today.reloadFromCache()
            insights.reload()
            recap.reload()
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

    /// Counts the open and, after a good moment (see `ReviewPromptPolicy`), shows the App Store
    /// rating sheet. Waits for the screen to settle so it never lands on a refresh or an error.
    private func askForReviewIfGoodMoment() async {
        // Mock data (UI tests, the developer account) is nothing to rate.
        guard !environment.isUITesting, !environment.account.isDeveloperAccount else { return }
        reviewPrompter.registerOpen()
        try? await Task.sleep(for: .seconds(3))
        guard scenePhase == .active, !today.isRefreshing, !bankModel.isConnecting,
              environment.accountSheet == nil, !environment.appLock.isLocked else { return }
        let showsError = today.error != nil || bankModel.error != nil
            || environment.cloudSync.error != nil || environment.calendarSync.error != nil
        let context = ReviewPromptContext(
            hasConnectedBank: !bankModel.connections.isEmpty,
            isShowingError: showsError,
            finishedMonth: ReviewPromptPolicy.finishedMonth(
                budgets: environment.settings.categoryBudgets, now: Date(), calendar: .current,
                transactions: { [repository = environment.transactionRepository] in repository.transactions(from: $0, to: $1) }
            )
        )
        if reviewPrompter.takeMoment(context) != nil {
            requestReview()
        }
    }

    private func dataErased() {
        bankModel.reload()
        today.reloadFromCache()
        insights.showCurrentMonth()
        recap.reload()
        selectedTab = .today
    }
}
