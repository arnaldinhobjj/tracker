import SharedModels
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Export: the user's transactions and visits as CSV files, saved where they choose
/// (Files, iCloud Drive, another app's folder). Nothing is written until they pick a place.
struct ExportSettingsSection: View {
    let environment: AppEnvironment

    @State private var period: ExportPeriod = .everything
    @State private var document: CSVDocument?
    @State private var filename = ""
    @State private var result: UserFacingError?

    var body: some View {
        Section {
            Picker("Period", selection: $period) {
                ForEach(ExportPeriod.allCases, id: \.self) { period in
                    Text(period.title).tag(period)
                }
            }
            .accessibilityIdentifier("exportPeriod")
            Button("Export transactions (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "transactions", csv: CSVExport.transactions(transactions))
            }
            .accessibilityIdentifier("exportTransactions")
            Button("Export visits (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let visits = environment.visitRepository.allVisits().map(\.domain)
                    .filter { ExportPeriod.includes($0.arrival, in: interval) }
                export(name: "visits", csv: CSVExport.visits(visits))
            }
            .accessibilityIdentifier("exportVisits")
            Button("Export monthly summary (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "monthly summary", csv: CSVExport.monthlySummary(transactions))
            }
            .accessibilityIdentifier("exportMonthlySummary")
            Button("Export spending by merchant (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "merchants", csv: CSVExport.merchantSummary(transactions))
            }
            .accessibilityIdentifier("exportMerchantSummary")
            Button("Export yearly summary (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "yearly summary", csv: CSVExport.yearlySummary(transactions))
            }
            .accessibilityIdentifier("exportYearlySummary")
            Button("Export spending by weekday (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "weekdays", csv: CSVExport.weekdaySummary(transactions))
            }
            .accessibilityIdentifier("exportWeekdaySummary")
            Button("Export categories by month (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "categories by month", csv: CSVExport.categoriesByMonth(transactions))
            }
            .accessibilityIdentifier("exportCategoriesByMonth")
            Button("Export transactions with notes (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "notes", csv: CSVExport.notes(transactions))
            }
            .accessibilityIdentifier("exportNotes")
            Button("Export refunds (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "refunds", csv: CSVExport.refunds(transactions))
            }
            .accessibilityIdentifier("exportRefunds")
            Button("Export spending by day (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "daily", csv: CSVExport.dailyTotals(transactions))
            }
            .accessibilityIdentifier("exportDailyTotals")
            Button("Export large payments (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "large payments", csv: CSVExport.largePayments(transactions,
                                                                             minimumMinor: environment.settings.largePaymentThresholdMinor))
            }
            .accessibilityIdentifier("exportLargePayments")
            Button("Export totals by category (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "categories", csv: CSVExport.categoryTotals(transactions))
            }
            .accessibilityIdentifier("exportCategoryTotals")
            Button("Export cash withdrawals (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "cash", csv: CSVExport.cashWithdrawals(transactions))
            }
            .accessibilityIdentifier("exportCashWithdrawals")
            Button("Export income (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "income", csv: CSVExport.income(transactions))
            }
            .accessibilityIdentifier("exportIncome")
            Button("Export transfers (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "transfers", csv: CSVExport.transfers(transactions))
            }
            .accessibilityIdentifier("exportTransfers")
            Button("Export purchases under £5 (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "small-purchases", csv: CSVExport.smallPurchases(transactions))
            }
            .accessibilityIdentifier("exportSmallPurchases")
            Button("Export biggest purchases (CSV)", systemImage: "square.and.arrow.up") {
                let interval = period.interval(now: Date())
                let transactions = environment.transactionRepository.allStored().map(\.domain)
                    .filter { ExportPeriod.includes($0.timestamp, in: interval) }
                export(name: "biggest-purchases", csv: CSVExport.biggestPurchases(transactions))
            }
            .accessibilityIdentifier("exportBiggestPurchases")
            Button("Export regular payments (CSV)", systemImage: "square.and.arrow.up") {
                // The payments found today (the period doesn't apply), leaving out hidden ones.
                let now = Date()
                let start = Calendar.current.date(byAdding: .day, value: -TodayViewModel.recurringHistoryDays, to: now) ?? now
                let hidden = environment.settings.hiddenRegularPayments
                let payments = RecurringPaymentDetector.detect(in: environment.transactionRepository.transactions(from: start, to: now.addingTimeInterval(86_400)),
                                                               now: now).filter { !hidden.contains($0.id) }
                export(name: "regular payments", csv: CSVExport.recurringPayments(payments))
            }
            .accessibilityIdentifier("exportRegularPayments")
            if !environment.settings.categoryBudgets.isEmpty {
                Button("Export this month's budgets (CSV)", systemImage: "square.and.arrow.up") {
                    let month = SpendingInsights.month(containing: Date())
                    let spending = SpendingInsights.byCategory(environment.transactionRepository.transactions(from: month.start, to: month.end))
                    let rollover = BudgetRollover.carries(budgets: environment.settings.categoryBudgets, into: month) {
                        environment.transactionRepository.transactions(from: $0, to: $1)
                    }
                    let statuses = BudgetCalculator.statuses(budgets: environment.settings.categoryBudgets, spending: spending, rollover: rollover)
                    export(name: "budgets", csv: CSVExport.budgets(statuses, month: month.start))
                }
                .accessibilityIdentifier("exportBudgets")
            }
            ImportEntryRow(environment: environment)
        } header: {
            Text("Export")
        } footer: {
            Text("What's stored on this iPhone for the period you choose, as a spreadsheet file. The file isn't encrypted: keep it somewhere safe.")
        }
        .fileExporter(isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
                      document: document, contentType: .commaSeparatedText, defaultFilename: filename) { outcome in
            if case .failure(let error) = outcome {
                result = UserFacingError(title: String(localized: "Couldn't export"), message: error.localizedDescription)
            }
            document = nil
        }
        .alert(item: $result) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private func export(name: String, csv: String) {
        filename = CSVDocument.filename(name, on: Date())
        document = CSVDocument(text: csv)
    }
}

/// Which part of the history to export.
enum ExportPeriod: CaseIterable, Hashable {
    case thisMonth, lastMonth, last12Months, everything

    var title: String {
        switch self {
        case .thisMonth: String(localized: "This month")
        case .lastMonth: String(localized: "Last month")
        case .last12Months: String(localized: "Last 12 months")
        case .everything: String(localized: "Everything")
        }
    }

    /// Nil for everything. "Last 12 months" is the current month and the 11 before it.
    func interval(now: Date, calendar: Calendar = .current) -> DateInterval? {
        let current = SpendingInsights.month(containing: now, calendar: calendar)
        switch self {
        case .thisMonth: return current
        case .lastMonth: return SpendingInsights.previousMonth(before: current, calendar: calendar)
        case .last12Months:
            let start = calendar.date(byAdding: .month, value: -11, to: current.start) ?? current.start
            return DateInterval(start: start, end: current.end)
        case .everything: return nil
        }
    }

    /// Start included, end not (a payment at midnight on the 1st is in the new month).
    static func includes(_ date: Date, in interval: DateInterval?) -> Bool {
        guard let interval else { return true }
        return date >= interval.start && date < interval.end
    }
}

/// A CSV file for the system's save dialog.
struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    /// UTF-8 with a byte order mark, so Excel reads accented names correctly.
    var data: Data {
        Data(("\u{FEFF}" + text).utf8)
    }

    /// "DayLedger transactions 2024-07-03" (the system adds ".csv").
    static func filename(_ name: String, on date: Date) -> String {
        "DayLedger \(name) \(date.formatted(.iso8601.year().month().day()))"
    }
}
