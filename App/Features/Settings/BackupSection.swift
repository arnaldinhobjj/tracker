import SharedModels
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings → Backup: save everything the user made in DayLedger as one file, and restore it on a
/// new iPhone or after reinstalling, without an account (`LocalBackup`). Restoring shows what the
/// file holds first, then merges it by ID, so nothing is added twice.
struct BackupSection: View {
    let environment: AppEnvironment

    @State private var shareURL: ShareableFile?
    @State private var isImporting = false
    @State private var pending: PendingBackup?
    @State private var message: UserFacingError?

    var body: some View {
        Section {
            Button("Save a backup", systemImage: "externaldrive.badge.plus") { save() }
                .accessibilityIdentifier("saveBackup")
            Button("Restore from a backup", systemImage: "arrow.counterclockwise") { isImporting = true }
                .accessibilityIdentifier("restoreBackup")
        } header: {
            Text("Backup")
        } footer: {
            Text("A backup is one file with your payments and your changes to them, budgets, goals, rules, your own categories and merchant names. It isn't encrypted: anyone with the file can read it, so keep it somewhere safe. Receipt photos aren't included.")
        }
        .sheet(item: $shareURL, onDismiss: removeSharedFile) { file in
            ShareSheet(url: file.url)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { outcome in
            switch outcome {
            case .success(let url): read(url)
            case .failure(let error):
                message = UserFacingError(title: String(localized: "Couldn't open the backup"), message: error.localizedDescription)
            }
        }
        .sheet(item: $pending) { pending in
            RestoreBackupSheet(backup: pending.backup, onRestore: { restore(pending.backup) }, onCancel: { self.pending = nil })
        }
        .alert(item: $message) { message in
            Alert(title: Text(message.title), message: Text(message.message))
        }
    }

    // MARK: Saving

    private func save() {
        let now = Date()
        let backup = BackupService(environment: environment).makeBackup(now: now)
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(LocalBackup.fileName(at: now))
            try backup.encoded().write(to: url, options: [.atomic, .completeFileProtection])
            shareURL = ShareableFile(url: url)
        } catch {
            message = UserFacingError(title: String(localized: "Couldn't save the backup"), message: error.localizedDescription)
        }
    }

    /// The temporary copy goes once it has been shared or saved.
    private func removeSharedFile() {
        if let url = shareURL?.url { try? FileManager.default.removeItem(at: url) }
        shareURL = nil
    }

    // MARK: Restoring

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            pending = PendingBackup(backup: try LocalBackup.decoded(from: Data(contentsOf: url)))
        } catch LocalBackup.ReadError.newerVersion {
            message = UserFacingError(title: String(localized: "Update DayLedger first"),
                                      message: String(localized: "This backup was made by a newer version of DayLedger."))
        } catch {
            message = UserFacingError(title: String(localized: "Not a DayLedger backup"),
                                      message: String(localized: "Choose a file saved with Save a backup."))
        }
    }

    private func restore(_ backup: LocalBackup) {
        pending = nil
        do {
            let report = try BackupService(environment: environment).restore(backup)
            message = UserFacingError(title: String(localized: "Backup restored"), message: report.summary)
        } catch {
            message = UserFacingError(title: String(localized: "Couldn't restore the backup"), message: error.localizedDescription)
        }
    }
}

/// A backup read from a file, waiting for the user to restore it.
private struct PendingBackup: Identifiable {
    let id = UUID()
    let backup: LocalBackup
}

private struct ShareableFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// What the chosen backup holds, before anything is changed.
private struct RestoreBackupSheet: View {
    let backup: LocalBackup
    let onRestore: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let contents = backup.contents
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Made", value: backup.createdAt.formatted(date: .long, time: .shortened))
                    LabeledContent("Payments", value: contents.payments.formatted())
                        .accessibilityIdentifier("backupPayments")
                    if contents.manualPayments > 0 {
                        LabeledContent("Added by hand", value: contents.manualPayments.formatted())
                    }
                    LabeledContent("Budgets", value: contents.budgets.formatted())
                    LabeledContent("Savings goals", value: contents.goals.formatted())
                    LabeledContent("Category rules", value: contents.rules.formatted())
                    LabeledContent("Your categories", value: contents.categories.formatted())
                    LabeledContent("Merchant names", value: contents.merchantRenames.formatted())
                } footer: {
                    Text("Only what isn't on this iPhone yet is added. Payments you already have keep your changes, and gain the backup's where they have none.")
                }
            }
            .navigationTitle("Restore backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Restore", action: onRestore)
                        .accessibilityIdentifier("confirmRestore")
                }
            }
        }
    }
}

/// The system share sheet for one file.
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Builds a backup from what's on this iPhone, and merges one back in.
@MainActor
struct BackupService {
    let environment: AppEnvironment

    struct Report: Equatable {
        var payments = 0
        var editedPayments = 0
        var budgets = 0
        var goals = 0
        var rules = 0
        var categories = 0
        var merchantRenames = 0

        var summary: String {
            let added = payments + budgets + goals + rules + categories + merchantRenames
            guard added + editedPayments > 0 else { return String(localized: "Everything in the backup was already on this iPhone.") }
            var parts: [String] = []
            if payments > 0 { parts.append(String(localized: "\(payments) payments")) }
            if editedPayments > 0 { parts.append(String(localized: "changes to \(editedPayments) payments")) }
            if budgets > 0 { parts.append(String(localized: "\(budgets) budgets")) }
            if goals > 0 { parts.append(String(localized: "\(goals) goals")) }
            if rules > 0 { parts.append(String(localized: "\(rules) rules")) }
            if categories > 0 { parts.append(String(localized: "\(categories) categories")) }
            if merchantRenames > 0 { parts.append(String(localized: "\(merchantRenames) merchant names")) }
            let list = parts.formatted(.list(type: .and))
            return String(localized: "Added \(list).")
        }
    }

    func makeBackup(now: Date) -> LocalBackup {
        LocalBackup(createdAt: now,
                    payments: environment.transactionRepository.backupPayments(),
                    budgets: BudgetCalculator.encode(environment.settings.categoryBudgets),
                    goals: environment.cloudSync.goals.goals(),
                    rules: environment.settings.merchantCategoryRules.map { .init(merchant: $0.merchant, categoryRaw: $0.category.rawValue) },
                    categories: CustomCategories.all,
                    merchantRenames: MerchantRenames.read(from: environment.defaults).names)
    }

    func restore(_ backup: LocalBackup, now: Date = Date()) throws -> Report {
        let settings = environment.settings
        let repository = environment.transactionRepository
        let paymentIDs = repository.existingIDs(in: backup.payments.map(\.id))
        let renames = MerchantRenames.read(from: environment.defaults)
        let existing = LocalBackup.Existing(
            paymentIDs: paymentIDs,
            budgetCategories: Set(settings.categoryBudgets.keys.map(\.rawValue)),
            goalIDs: Set(environment.cloudSync.goals.goals().map(\.id)),
            ruleKeys: Set(settings.merchantCategoryRules.map(\.id)),
            categories: CustomCategories.all,
            renameKeys: Set(renames.names.keys))
        let plan = backup.plan(against: existing)
        var report = Report()

        // Categories first: the payments, budgets and rules below read them.
        if plan.addsCategories {
            report.categories = plan.categories.count - CustomCategories.all.count
            CustomCategories.replace(with: plan.categories, at: now)
        }
        let restored = try repository.restore(newPayments: plan.newPayments, paymentsWithEdits: plan.paymentsWithEdits, now: now)
        report.payments = restored.added
        report.editedPayments = restored.edited
        if !plan.budgets.isEmpty {
            var budgets = settings.categoryBudgets
            for (raw, minor) in plan.budgets {
                guard let category = SpendCategory(rawValue: raw), budgets[category] == nil else { continue }
                budgets[category] = minor
                report.budgets += 1
            }
            settings.categoryBudgets = budgets
        }
        report.goals = try environment.cloudSync.goals.restore(plan.goals, now: now)
        if !plan.rules.isEmpty {
            var rules = settings.merchantCategoryRules
            for rule in plan.rules {
                guard let category = SpendCategory(rawValue: rule.categoryRaw) else { continue }
                rules.append(MerchantCategoryRule(merchant: rule.merchant, category: category))
                report.rules += 1
            }
            settings.merchantCategoryRules = rules
        }
        if !plan.merchantRenames.isEmpty {
            var names = renames.names
            names.merge(plan.merchantRenames) { current, _ in current }
            MerchantRenames(names: names).write(to: environment.defaults)
            MerchantRenameStore.current?.reload()
            report.merchantRenames = plan.merchantRenames.count
        }
        // The widget shows the restored history now; the account gets it on the next cloud pass.
        // (Not the alert step: restored payments aren't new spending to be told about.)
        environment.widgetPublisher.publish()
        environment.coordinator.schedule([.cloud])
        return report
    }
}
