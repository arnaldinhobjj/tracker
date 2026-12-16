import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    @Bindable var bankModel: BankConnectionViewModel
    let assistant: AssistantViewModel
    var onDataErased: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                AccountSettingsSection(environment: environment, onDataErased: onDataErased)

                BankConnectionsSection(model: bankModel)

                LocationSettingsSection(environment: environment, settings: environment.settings)

                CalendarSettingsSection(environment: environment, settings: environment.settings, sync: environment.calendarSync)

                AISettingsSection(environment: environment, settings: environment.settings, assistant: assistant)

                RetentionSettingsSection(environment: environment, settings: environment.settings)

                NotificationSettingsSection(environment: environment, settings: environment.settings)

                if let rules = environment.transactionRepository.rules {
                    CategoryRulesSection(rules: rules)
                }

                ExportSettingsSection(environment: environment)

                AppLockSettingsSection(lock: environment.appLock)

                AppIconSettingsSection(environment: environment)

                WalletPassSection(environment: environment)

                Section("Privacy") {
                    NavigationLink {
                        PrivacyView(eraser: DataEraser(environment: environment), onErased: onDataErased)
                    } label: {
                        Label("Privacy & your data", systemImage: "hand.raised")
                    }
                }

                SupportSection(environment: environment)

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                    LabeledContent("Bank environment", value: environment.configuration.trueLayerEnvironment.isEmpty ? "sandbox" : environment.configuration.trueLayerEnvironment)
                }
            }
            .navigationTitle("Settings")
            .onAppear { bankModel.reload() }
        }
    }
}
