import PassKit
import SharedModels
import SwiftUI

/// Settings → Apple Wallet: add the DayLedger pass, choosing what it shows. Needs an account and
/// the backend; otherwise the section says why it can't be added.
struct WalletPassSection: View {
    let environment: AppEnvironment

    @State private var choice = WalletPassChoice.budget.rawValue
    @State private var goals: [SavingsGoal] = []
    @State private var isOn = false
    @State private var shown: WalletPassContent?
    @State private var pass: PKPass?
    @State private var isWorking = false
    @State private var message: String?

    private var service: WalletPassService? { WalletPassService.current }

    var body: some View {
        Section {
            Picker("The pass shows", selection: $choice) {
                Text("Budget used this month").tag(WalletPassChoice.budget.rawValue)
                ForEach(goals) { goal in
                    Text(goal.name).tag(WalletPassChoice.goal(id: goal.id).rawValue)
                }
            }
            .accessibilityIdentifier("walletPass.choice")

            if isOn, let shown {
                LabeledContent("On your pass now", value: "\(shown.percent)%")
            }

            if let service, service.canAddPasses, environment.account.isSignedIn {
                AddPassButton { Task { await add(using: service) } }
                    .frame(height: 48)
                    .disabled(isWorking)
                    .accessibilityIdentifier("walletPass.add")
                if isOn {
                    Button("Stop updating the pass", role: .destructive) {
                        service.stopUpdating()
                        isOn = false
                    }
                }
            } else {
                Group {
                    if environment.account.isSignedIn || environment.isUITesting {
                        Text("Apple Wallet passes aren't available yet.")
                    } else {
                        Text("Sign in to DayLedger to add a pass to Apple Wallet.")
                    }
                }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("walletPass.unavailable")
            }

            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Apple Wallet")
        } footer: {
            Text("The pass shows a percentage only, never an amount or a goal's name, and updates after DayLedger refreshes your spending. Remove it in Wallet at any time.")
        }
        .onAppear(perform: load)
        .onChange(of: choice) { _, _ in
            // A different choice needs the pass added again (it replaces the old one).
            message = nil
        }
        .sheet(item: Binding(get: { pass.map(IdentifiedPass.init) }, set: { pass = $0?.pass })) { item in
            AddPassesSheet(pass: item.pass) {
                if let choice = WalletPassChoice(rawValue: choice) { service?.didAddPass(showing: choice) }
                pass = nil
                load()
            }
            .ignoresSafeArea()
        }
    }

    private func load() {
        guard let service else { return }
        goals = service.goalChoices()
        isOn = service.settings.isOn
        if let saved = service.settings.choice { choice = saved.rawValue }
        // A goal that's done or deleted can't be picked any more.
        if case .goal(let id)? = WalletPassChoice(rawValue: choice), !goals.contains(where: { $0.id == id }) {
            choice = WalletPassChoice.budget.rawValue
        }
        shown = service.settings.lastSent
        if isOn { Task { await service.sendUpdate(); shown = service.settings.lastSent } }
    }

    private func add(using service: WalletPassService) async {
        guard let choice = WalletPassChoice(rawValue: choice) else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            message = nil
            pass = try await service.makePass(for: choice)
        } catch let error as WalletPassError {
            message = error.localizedDescription
        } catch {
            message = String(localized: "The pass couldn't be made. Check your connection and try again.")
        }
    }
}

private struct IdentifiedPass: Identifiable {
    let pass: PKPass
    var id: String { pass.serialNumber }
}

/// Wallet's own "Add to Apple Wallet" button.
private struct AddPassButton: UIViewRepresentable {
    let action: @MainActor @Sendable () -> Void

    func makeUIView(context: Context) -> PKAddPassButton {
        let button = PKAddPassButton(addPassButtonStyle: .black)
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: PKAddPassButton, context: Context) {
        context.coordinator.action = action
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    final class Coordinator: NSObject {
        var action: @MainActor @Sendable () -> Void
        init(action: @escaping @MainActor @Sendable () -> Void) { self.action = action }

        @objc nonisolated func tapped() {
            // Buttons send their actions on the main thread.
            let action = self.action
            MainActor.assumeIsolated { action() }
        }
    }
}

/// Wallet's sheet for adding the pass.
private struct AddPassesSheet: UIViewControllerRepresentable {
    let pass: PKPass
    let onFinish: @MainActor @Sendable () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        guard let controller = PKAddPassesViewController(pass: pass) else { return UIViewController() }
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, PKAddPassesViewControllerDelegate {
        let onFinish: @MainActor @Sendable () -> Void
        init(onFinish: @escaping @MainActor @Sendable () -> Void) { self.onFinish = onFinish }

        nonisolated func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) {
            // Wallet calls its delegate on the main thread. Copy the closure out so the
            // main-actor block doesn't capture the non-Sendable coordinator.
            let onFinish = self.onFinish
            MainActor.assumeIsolated { onFinish() }
        }
    }
}
