import SharedModels
import SwiftUI
import UIKit

struct TodayView: View {
    @State var model: TodayViewModel
    let repository: TransactionRepository
    var connectBank: () -> Void
    /// A transaction's category was changed (refresh other screens and sync).
    var onTransactionChanged: @MainActor () -> Void = {}

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summary
                }

                if let error = model.error {
                    Section {
                        ErrorBanner(error: error) {
                            switch error.action {
                            case .reconnectBank: connectBank()
                            case .retry: Task { await model.refresh() }
                            case .none, .openSettings, .signInGoogle: break
                            }
                        }
                    }
                }

                if !model.hasConnection {
                    Section {
                        ContentUnavailableView {
                            Label("No bank connected", systemImage: "building.columns")
                        } description: {
                            Text("Connect a UK bank account to see today's spending.")
                        } actions: {
                            Button("Connect a bank", action: connectBank)
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Section("Transactions") {
                        if model.transactions.isEmpty {
                            Text("No transactions yet today.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(model.transactions) { transaction in
                                NavigationLink(value: transaction) {
                                    TransactionRow(transaction: transaction)
                                }
                                .accessibilityIdentifier("transactionRow")
                            }
                        }
                    }
                    if !model.upcoming.isEmpty {
                        Section {
                            ForEach(model.upcoming) { payment in
                                LabeledContent {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(MoneyFormatting.string(minorUnits: payment.amountMinor))
                                            .monospacedDigit()
                                        if let rise = payment.priceRiseMinor {
                                            PriceRiseLabel(riseMinor: rise)
                                        }
                                    }
                                } label: {
                                    Text(payment.merchant)
                                    Text(model.dueText(for: payment))
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("upcomingPayment")
                            }
                        } header: {
                            Text("Coming up this week")
                        } footer: {
                            Text("Regular payments DayLedger expects from your history. The amount is what you paid last time.")
                        }
                    }
                }

                Section {
                    // Value-based like the transaction rows: a view-destination link here would sit
                    // outside the stack's path, and the history's own value links wouldn't push.
                    NavigationLink(value: TodayDestination.history) {
                        Label("All transactions", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("allTransactions")
                }
            }
            .navigationTitle("Today")
            .navigationDestination(for: TodayDestination.self) { destination in
                switch destination {
                case .history:
                    HistoryView(model: HistoryViewModel(repository: repository))
                }
            }
            .navigationDestination(for: BankTransaction.self) { transaction in
                TransactionDetailView(model: TransactionDetailModel(transaction: transaction, repository: repository) {
                    model.reloadFromCache()
                    onTransactionChanged()
                })
            }
            .refreshable { await model.refresh() }
            .task { await model.onAppear() }
            .overlay(alignment: .top) {
                if model.isRefreshing && model.transactions.isEmpty {
                    ProgressView().padding()
                }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Spent today")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                // Read once, as the total's label.
                .accessibilityHidden(true)
            Text(MoneyFormatting.string(minorUnits: model.totalSpentMinor))
                // Scales with Dynamic Type; shrinks rather than wrapping a long amount.
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .accessibilityLabel("Spent today")
                .accessibilityValue(MoneyFormatting.string(minorUnits: model.totalSpentMinor))
                .accessibilityIdentifier("todayTotal")
            if let lastUpdated = model.lastUpdated {
                Text("Updated \(lastUpdated.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

struct ErrorBanner: View {
    let error: UserFacingError
    var onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(error.title, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(error.message)
                .font(.subheadline)
            switch error.action {
            case .reconnectBank:
                Button("Reconnect", action: onAction).buttonStyle(.bordered)
            case .retry:
                Button("Try again", action: onAction).buttonStyle(.bordered)
            case .openSettings:
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
            case .none, .signInGoogle:
                EmptyView()
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("errorBanner")
    }
}

/// Screens pushed from Today other than a transaction.
enum TodayDestination: Hashable {
    case history
}
