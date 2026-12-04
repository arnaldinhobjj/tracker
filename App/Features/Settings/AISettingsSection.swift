import AIKit
import SwiftUI

/// Opt-in DayLedger AI (DayLedger Pro), run on the DayLedger backend: event suggestions from your
/// routine (Suggest tab) and questions, a monthly review and suggestions about your spending (Insights).
struct AISettingsSection: View {
    let environment: AppEnvironment
    @Bindable var settings: AppSettings
    let assistant: AssistantViewModel

    @State private var previewJSON: String?

    private var provider: AIProvider? { environment.aiProviders.first }
    /// AI suggestions are a Pro feature. The toggle can still be turned off without Pro.
    private var isPro: Bool { environment.proAccess == .available }

    var body: some View {
        Section {
            Toggle("DayLedger AI", isOn: $settings.aiAssistantEnabled)
                .accessibilityIdentifier("aiToggle")
                .disabled(!isPro && !settings.aiAssistantEnabled)
            if !isPro {
                Button("DayLedger AI needs DayLedger Pro") { environment.requestPro() }
                    .disabled(environment.proAccess == .unavailable)
            }

            if settings.aiAssistantEnabled, let provider {
                LabeledContent("Provider", value: provider.displayName)
                Button("Preview what Suggest sends") {
                    Task {
                        let (summary, _) = await assistant.buildSummary()
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                        previewJSON = (try? encoder.encode(summary)).map { String(decoding: $0, as: UTF8.self) }
                    }
                }
            }
        } header: {
            Text("DayLedger AI")
        } footer: {
            Text("Optional, part of DayLedger Pro. Only when you ask (Suggest, or DayLedger AI in Insights), an anonymised summary goes through DayLedger's server to Anthropic's Claude: monthly totals per category, budgets, named places and usual times, or merchant names you choose to sort. Never bank credentials, account details, coordinates, addresses, individual transactions or event titles. DayLedger stores neither the summary nor the answer, only a daily request count. Nothing changes until you approve it.")
        }
        .sheet(isPresented: Binding(get: { previewJSON != nil }, set: { if !$0 { previewJSON = nil } })) {
            NavigationStack {
                ScrollView {
                    Text(previewJSON ?? "")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding()
                }
                .navigationTitle("Data sent to AI")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { previewJSON = nil } }
                }
            }
        }
    }
}
