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
                SampleDataBanner()

                Section {
                    summary
                    if let budgets = model.budgetSummary {
                        Button {
                            AppNavigation.shared.requestedTab = .insights
                        } label: {
                            BudgetSummaryRow(summary: budgets, perDayMinor: model.budgetPerDayMinor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("todayBudgets")
                        .accessibilityHint("Opens Insights")
                    }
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
                            SampleDataTryButton()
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
            if model.pendingSpentMinor > 0 {
                Text("\(MoneyFormatting.string(minorUnits: model.pendingSpentMinor)) still pending")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayPending")
            }
            if let yesterday = model.yesterdayMinor {
                Text("Yesterday \(MoneyFormatting.string(minorUnits: max(0, yesterday)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayYesterday")
            }
            if let week = model.weekSoFarMinor {
                Text("This week \(MoneyFormatting.string(minorUnits: max(0, week)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayWeek")
            }
            if model.purchaseCountToday > 1 {
                Text("\(model.purchaseCountToday) purchases")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayPurchaseCount")
            }
            // Only adds something when some merchant was paid more than once.
            if model.merchantCountToday > 1, model.merchantCountToday < model.purchaseCountToday {
                Text("At \(model.merchantCountToday) different merchants")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayMerchantCount")
            }
            if let biggest = model.biggestPurchaseToday {
                Text("Biggest: \(biggest.merchant) (\(MoneyFormatting.string(minorUnits: biggest.amountMinor)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("todayBiggest")
            }
            if let smallest = model.smallestPurchaseToday {
                Text("Smallest: \(smallest.merchant) (\(MoneyFormatting.string(minorUnits: smallest.amountMinor)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("todaySmallest")
            }
            if let average = model.averagePurchaseToday {
                Text("Average purchase \(MoneyFormatting.string(minorUnits: average))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayAveragePurchase")
            }
            if let top = model.topCategoryToday {
                Text("Mostly \(top.category.displayName) (\(MoneyFormatting.string(minorUnits: top.amountMinor)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("todayTopCategory")
            }
            if model.refundsToday.count > 0 {
                Text("\(MoneyFormatting.string(minorUnits: model.refundsToday.totalMinor)) back in refunds")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayRefunds")
            }
            if let first = model.firstPurchaseToday {
                Text("First purchase at \(first.timestamp.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayFirstPurchase")
            }
            if let last = model.lastPurchaseToday {
                Text("Last purchase at \(last.timestamp.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayLastPurchase")
            }
            if let comparison = comparisonText {
                Text(comparison)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todayComparison")
            }
            if let lastUpdated = model.lastUpdated {
                Text("Updated \(lastUpdated.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

extension TodayView {
    /// "A typical day is about £18 · £12 by now last Tuesday".
    var comparisonText: String? {
        var parts: [String] = []
        if let typical = model.typicalDayMinor, typical > 0 {
            parts.append(String(localized: "A typical day is about \(MoneyFormatting.string(minorUnits: typical))"))
        }
        if let lastWeek = model.sameTimeLastWeekMinor {
            parts.append(String(localized: "\(MoneyFormatting.string(minorUnits: max(0, lastWeek))) by now last week"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// "£120 left of £400 in budgets this month", with how many are close to or over.
struct BudgetSummaryRow: View {
    let summary: BudgetSummary
    /// What's left per day for the rest of the month.
    var perDayMinor: Int?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.pie")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                if let perDayMinor {
                    Text("About \(MoneyFormatting.string(minorUnits: perDayMinor)) a day for the rest of the month")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(summary.overCount > 0 ? Color.red : Color.orange)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        let limit = MoneyFormatting.string(minorUnits: summary.limitMinor)
        if summary.remainingMinor >= 0 {
            return String(localized: "\(MoneyFormatting.string(minorUnits: summary.remainingMinor)) left of \(limit) in budgets this month")
        }
        return String(localized: "\(MoneyFormatting.string(minorUnits: -summary.remainingMinor)) over \(limit) in budgets this month")
    }

    private var detail: String? {
        switch (summary.overCount, summary.nearLimitCount) {
        case (0, 0): return nil
        case (0, let near): return near == 1 ? String(localized: "1 budget nearly used") : String(localized: "\(near) budgets nearly used")
        case (let over, 0): return over == 1 ? String(localized: "1 budget over") : String(localized: "\(over) budgets over")
        case (let over, let near): return String(localized: "\(over) over, \(near) nearly used")
        }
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
