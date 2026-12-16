import AIKit
import AuthenticationServices
import SharedModels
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
    @State private var widgetGuide: WidgetGuide
    @State private var showsWidgetGuide = false
    /// What's new since the last version opened, shown once after an update (see `WhatsNew`).
    @State private var whatsNew: [WhatsNew.Item] = []
    /// Read before this launch counts its own open: DayLedger was used before.
    private let openedBefore: Bool
    /// The rating sheet was requested since launch: the widget guide waits for another launch.
    /// Shared state, because the launch and becoming active can both be settling at once.
    @State private var requestedReviewThisLaunch = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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
        openedBefore = ReviewPrompter(defaults: environment.defaults).state.firstOpen != nil
        _recap = State(initialValue: MonthlyRecapModel(environment: environment))
        _widgetGuide = State(initialValue: WidgetGuide(defaults: environment.defaults, mode: WidgetGuide.mode(environment: environment)))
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
        // After a week of use, once, if no DayLedger widget is installed (see `WidgetGuidePolicy`).
        .sheet(isPresented: $showsWidgetGuide) {
            WidgetGuideView { dontShowAgain in
                widgetGuide.recordDismissal(dontShowAgain: dontShowAgain)
                showsWidgetGuide = false
            }
        }
        .sheet(isPresented: Binding(get: { !whatsNew.isEmpty }, set: { if !$0 { whatsNew = [] } })) {
            WhatsNewView(items: whatsNew) { whatsNew = [] }
        }
        .task {
            recap.reload()
            whatsNew = WhatsNewLauncher.itemsForLaunch(environment: environment, isExistingUser: openedBefore)
        }
        // A refresh that just finished may have brought in the rest of last month.
        .onChange(of: today.isRefreshing) { _, isRefreshing in
            if !isRefreshing { recap.reload() }
        }
    }

    /// The tab bar on compact width (every iPhone, iPad Slide Over and narrow Split View); a
    /// sidebar beside the chosen section on regular width (iPad). One container, so the launch
    /// and change handlers below run once, not again when the layout switches.
    private var tabs: some View {
        ZStack {
            if usesSidebar {
                SidebarView(selection: $selectedTab) { tab in
                    screen(for: tab)
                }
            } else {
                tabBar
            }
        }
        .background { AppKeyboardShortcuts(selection: $selectedTab) { Task { await today.refresh() } } }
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
                Task { await askAfterSettling() }
            }
        }
        // The launch itself: the scene can already be active when this view first appears.
        .task { await askAfterSettling() }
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

    private var usesSidebar: Bool {
        horizontalSizeClass == .regular
            || (environment.isUITesting && ProcessInfo.processInfo.arguments.contains(SidebarLayout.uiTestArgument))
    }

    private var tabBar: some View {
        TabView(selection: $selectedTab) {
            screen(for: .today)
                .tabItem { Label("Today", systemImage: "sterlingsign.circle") }
                .tag(Tab.today)

            screen(for: .insights)
                .tabItem { Label("Insights", systemImage: "chart.bar.xaxis") }
                .tag(Tab.insights)

            screen(for: .places)
                .tabItem { Label("Places", systemImage: "mappin.and.ellipse") }
                .tag(Tab.places)

            screen(for: .suggestions)
                .tabItem { Label("Suggest", systemImage: "sparkles") }
                .tag(Tab.suggestions)

            screen(for: .settings)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
    }

    /// One section's screen, the same in the tab bar and the sidebar layout.
    @ViewBuilder
    private func screen(for tab: Tab) -> some View {
        switch tab {
        case .today:
            TodayView(model: today, repository: environment.transactionRepository, connectBank: connectBank) {
                insights.reload()
                recap.reload()
                // Categories affect the widget, which visits a payment is matched to, and the account.
                Task { await environment.coordinator.request([.widget, .calendar, .cloud]) }
            }
        case .insights:
            InsightsView(model: insights, assistant: spendingAssistant, environment: environment)
                // The This month card links last month's recap once its banner has gone.
                .environment(recap)
        case .places:
            PlacesView(environment: environment)
        case .suggestions:
            AssistantView(environment: environment, model: assistant)
        case .settings:
            SettingsView(environment: environment, bankModel: bankModel, assistant: assistant, onDataErased: dataErased)
        }
    }

    private func connectBank() {
        Task {
            await bankModel.connect(using: webAuthenticationSession)
            today.reloadFromCache()
        }
    }

    /// The rating request first; the widget guide only on an open that didn't ask for a rating.
    private func askAfterSettling() async {
        await askForReviewIfGoodMoment()
        if !requestedReviewThisLaunch { await offerWidgetGuideIfDue() }
    }

    /// Shows the widget guide when `WidgetGuide` says it's time and nothing else is on screen.
    private func offerWidgetGuideIfDue() async {
        guard !showsWidgetGuide, whatsNew.isEmpty else { return }
        let isDue = await widgetGuide.shouldOffer(earliestKnownUse: reviewPrompter.state.firstOpen)
        // Launch and becoming active can both get here; only the first shows it.
        guard isDue, !showsWidgetGuide, whatsNew.isEmpty, !requestedReviewThisLaunch, scenePhase == .active, !recap.isShowingStory, !bankModel.isConnecting,
              today.error == nil, bankModel.error == nil,
              environment.accountSheet == nil, !environment.appLock.isLocked else { return }
        widgetGuide.recordShown()
        showsWidgetGuide = true
    }

    /// Counts the open and, after a good moment (see `ReviewPromptPolicy`), shows the App Store
    /// rating sheet. Waits for the screen to settle so it never lands on a refresh or an error.
    /// Returns whether it asked.
    @discardableResult
    private func askForReviewIfGoodMoment() async -> Bool {
        // Mock data (UI tests, the developer account) is nothing to rate.
        guard !environment.isUITesting, !environment.account.isDeveloperAccount else { return false }
        reviewPrompter.registerOpen()
        try? await Task.sleep(for: .seconds(3))
        guard scenePhase == .active, !today.isRefreshing, !bankModel.isConnecting, whatsNew.isEmpty,
              environment.accountSheet == nil, !environment.appLock.isLocked else { return false }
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
        guard reviewPrompter.takeMoment(context) != nil else { return false }
        requestedReviewThisLaunch = true
        requestReview()
        return true
    }

    private func dataErased() {
        bankModel.reload()
        today.reloadFromCache()
        insights.showCurrentMonth()
        recap.reload()
        selectedTab = .today
    }
}
