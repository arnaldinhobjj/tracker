import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    @Bindable var bankModel: BankConnectionViewModel
    let assistant: AssistantViewModel
    var onDataErased: () -> Void

    @State private var query = ""
    /// The section a search result asked for, scrolled to once the search has closed.
    @State private var scrollTarget: SettingsSearch.Section?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    AccountSettingsSection(environment: environment, onDataErased: onDataErased)
                        .id(SettingsSearch.Section.account)

                    BankConnectionsSection(model: bankModel)
                        .id(SettingsSearch.Section.bank)

                    LocationSettingsSection(environment: environment, settings: environment.settings)
                        .id(SettingsSearch.Section.location)

                    CalendarSettingsSection(environment: environment, settings: environment.settings, sync: environment.calendarSync)
                        .id(SettingsSearch.Section.calendar)

                    AISettingsSection(environment: environment, settings: environment.settings, assistant: assistant)
                        .id(SettingsSearch.Section.ai)

                    RetentionSettingsSection(environment: environment, settings: environment.settings)
                        .id(SettingsSearch.Section.history)

                    NotificationSettingsSection(environment: environment, settings: environment.settings)
                        .id(SettingsSearch.Section.notifications)

                    if let rules = environment.transactionRepository.rules {
                        CategoryRulesSection(rules: rules)
                            .id(SettingsSearch.Section.categories)
                    }

                    ExportSettingsSection(environment: environment)
                        .id(SettingsSearch.Section.export)

                    BackupSection(environment: environment)

                    AppLockSettingsSection(lock: environment.appLock)
                        .id(SettingsSearch.Section.lock)

                    AppIconSettingsSection(environment: environment)
                        .id(SettingsSearch.Section.appearance)

                    WalletPassSection(environment: environment)

                    BalancesWidgetSection()

                    Section("Privacy") {
                        NavigationLink {
                            PrivacyView(eraser: DataEraser(environment: environment), onErased: onDataErased)
                        } label: {
                            Label("Privacy & your data", systemImage: "hand.raised")
                        }
                    }
                    .id(SettingsSearch.Section.privacy)

                    SupportSection(environment: environment)
                        .id(SettingsSearch.Section.support)

                    Section("About") {
                        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                        LabeledContent("Bank environment", value: environment.configuration.trueLayerEnvironment.isEmpty ? "sandbox" : environment.configuration.trueLayerEnvironment)
                    }
                    .id(SettingsSearch.Section.about)
                }
                .overlay {
                    if !query.isEmpty {
                        SettingsSearchResults(query: query) { section in
                            query = ""
                            scrollTarget = section
                        }
                    }
                }
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    Task { @MainActor in
                        // Let the search field close and the form come back first.
                        try? await Task.sleep(for: .milliseconds(300))
                        withAnimation { proxy.scrollTo(target, anchor: .top) }
                        scrollTarget = nil
                    }
                }
            }
            .navigationTitle("Settings")
            .searchable(text: $query, prompt: Text("Search settings"))
            .onAppear { bankModel.reload() }
        }
    }
}
