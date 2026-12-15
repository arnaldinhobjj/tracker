import BankKit
import SharedModels
import SwiftUI
import UniformTypeIdentifiers

/// The row in Settings → Export that opens the import page.
struct ImportEntryRow: View {
    let environment: AppEnvironment

    var body: some View {
        NavigationLink {
            ImportStatementView(environment: environment)
        } label: {
            Label("Import a bank statement (CSV)", systemImage: "square.and.arrow.down")
        }
        .accessibilityIdentifier("importStatement")
    }
}

/// Settings → Import: older history from a bank statement saved as CSV. The user picks a file,
/// checks which columns hold the date, description, amount and currency (guessed from the header), sees
/// how many rows are new, and imports them under their own "Imported" account. Rows already in
/// DayLedger are skipped, so importing the same file twice adds nothing.
struct ImportStatementView: View {
    let environment: AppEnvironment

    @State private var isChoosingFile = false
    @State private var file: LoadedFile?
    @State private var mapping: CSVImport.Mapping?
    @State private var plan: CSVImport.Plan?
    @State private var unreadable: [Int] = []
    @State private var outcome: Outcome?
    @State private var error: UserFacingError?

    /// A file read into rows.
    struct LoadedFile {
        var name: String
        var rows: [[String]]
        var columnCount: Int
    }

    /// What the last import did.
    struct Outcome: Equatable {
        var added: Int
        var duplicates: Int
        var unreadable: Int
        var tooOld: Int
        var inFuture: Int
        var readsCurrency: Bool
    }

    var body: some View {
        Form {
            if SampleDataMode.isActive() {
                Section {
                    Text("Leave sample data to import your own history.")
                        .foregroundStyle(.secondary)
                }
            } else if let outcome {
                resultSection(outcome)
            } else if let file, let mapping {
                columnsSection(file: file, mapping: mapping)
                previewSection(file: file, mapping: mapping)
            } else {
                startSection
            }
        }
        .navigationTitle("Import")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let failure):
                error = UserFacingError(title: String(localized: "Couldn't open the file"), message: failure.localizedDescription)
            }
        }
        .onChange(of: mapping) { _, _ in recompute() }
        .alert(item: $error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    // MARK: Start

    private var startSection: some View {
        Section {
            Button("Choose a CSV file", systemImage: "doc.badge.plus") { isChoosingFile = true }
                .accessibilityIdentifier("importChooseFile")
        } header: {
            Text("Bank statement")
        } footer: {
            Text("Add history from before you connected your bank. Download a statement from your bank's website as a CSV file with a date, a description and an amount on each row. Payments already in DayLedger are skipped.")
        }
    }

    // MARK: Columns

    @ViewBuilder
    private func columnsSection(file: LoadedFile, mapping: CSVImport.Mapping) -> some View {
        Section {
            Toggle("First row is column names", isOn: binding(\.hasHeader, shown: mapping))
                .accessibilityIdentifier("importHasHeader")
            Picker("Date", selection: binding(\.date, shown: mapping)) { columnOptions(file) }
                .accessibilityIdentifier("importDateColumn")
            Picker("Date format", selection: binding(\.dateFormat, shown: mapping)) {
                ForEach(CSVImport.DateFormat.allCases, id: \.self) { format in
                    Text(verbatim: format.example).tag(format)
                }
            }
            .accessibilityIdentifier("importDateFormat")
            Picker("Description", selection: binding(\.description, shown: mapping)) { columnOptions(file) }
                .accessibilityIdentifier("importDescriptionColumn")
            Picker("Amounts", selection: Binding(get: { isSplit(mapping) }, set: { setSplit($0, file: file) })) {
                Text("In one column").tag(false)
                Text("Money out and in").tag(true)
            }
            .accessibilityIdentifier("importAmountStyle")
            switch mapping.amounts {
            case .signed(let column, let spendingIsPositive):
                Picker("Amount", selection: Binding(get: { column }, set: { self.mapping?.amounts = .signed(column: $0, spendingIsPositive: spendingIsPositive) })) {
                    columnOptions(file)
                }
                .accessibilityIdentifier("importAmountColumn")
                Toggle("Spending is shown as a positive number",
                       isOn: Binding(get: { spendingIsPositive }, set: { self.mapping?.amounts = .signed(column: column, spendingIsPositive: $0) }))
                    .accessibilityIdentifier("importSpendingIsPositive")
            case .split(let out, let moneyIn):
                Picker("Money out", selection: Binding(get: { out }, set: { self.mapping?.amounts = .split(out: $0, in: moneyIn) })) {
                    Text("None").tag(Int?.none)
                    columnOptions(file, optional: true)
                }
                .accessibilityIdentifier("importMoneyOutColumn")
                Picker("Money in", selection: Binding(get: { moneyIn }, set: { self.mapping?.amounts = .split(out: out, in: $0) })) {
                    Text("None").tag(Int?.none)
                    columnOptions(file, optional: true)
                }
                .accessibilityIdentifier("importMoneyInColumn")
            }
            Picker("Currency", selection: binding(\.currency, shown: mapping)) {
                Text("None (all in pounds)").tag(Int?.none)
                columnOptions(file, optional: true)
            }
            .accessibilityIdentifier("importCurrencyColumn")
        } header: {
            Text(verbatim: file.name)
        } footer: {
            Text("Check which column holds what. DayLedger guessed from the file. A currency column holds a three-letter code like GBP or EUR on each row; rows with a blank one are in pounds.")
        }
    }

    /// A column per option, named by its header (or its number) with an example from the file.
    @ViewBuilder
    private func columnOptions(_ file: LoadedFile, optional: Bool = false) -> some View {
        ForEach(0..<file.columnCount, id: \.self) { column in
            let title = columnTitle(column, in: file)
            if optional {
                Text(verbatim: title).tag(Int?.some(column))
            } else {
                Text(verbatim: title).tag(column)
            }
        }
    }

    private func columnTitle(_ column: Int, in file: LoadedFile) -> String {
        let hasHeader = mapping?.hasHeader ?? false
        let header = hasHeader ? file.rows.first.flatMap { $0.indices.contains(column) ? $0[column] : nil } : nil
        let name = header.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Column \(column + 1)")
        let example = file.rows.dropFirst(hasHeader ? 1 : 0).lazy
            .compactMap { $0.indices.contains(column) ? $0[column] : nil }
            .first { !$0.isEmpty }
        guard let example else { return name }
        return "\(name) (\(example.prefix(24)))"
    }

    /// A binding to one part of the mapping. `shown` is the mapping the view was drawn with, read
    /// if the page has already moved on (after an import) when SwiftUI asks once more.
    private func binding<Value>(_ keyPath: WritableKeyPath<CSVImport.Mapping, Value>, shown: CSVImport.Mapping) -> Binding<Value> {
        Binding(get: { (mapping ?? shown)[keyPath: keyPath] }, set: { mapping?[keyPath: keyPath] = $0 })
    }

    private func isSplit(_ mapping: CSVImport.Mapping) -> Bool {
        if case .split = mapping.amounts { return true }
        return false
    }

    private func setSplit(_ split: Bool, file: LoadedFile) {
        guard let current = mapping, split != isSplit(current) else { return }
        if split {
            mapping?.amounts = .split(out: nil, in: nil)
        } else {
            let fallback = (0..<file.columnCount).last { $0 != current.date && $0 != current.description } ?? 0
            mapping?.amounts = .signed(column: fallback, spendingIsPositive: false)
        }
    }

    // MARK: Preview

    @ViewBuilder
    private func previewSection(file: LoadedFile, mapping: CSVImport.Mapping) -> some View {
        Section {
            if !mapping.isValid(columnCount: file.columnCount) {
                Text("Choose the column with the amounts.")
                    .foregroundStyle(.secondary)
            } else if let plan {
                ForEach(Array(plan.new.prefix(3).enumerated()), id: \.offset) { _, row in
                    LabeledContent {
                        Text(verbatim: MoneyFormatting.string(minorUnits: row.amountMinor, currencyCode: row.currency))
                            .monospacedDigit()
                            .foregroundStyle(row.amountMinor > 0 ? Color.green : Color.primary)
                    } label: {
                        Text(verbatim: row.description)
                        if let date = Calendar.current.date(from: row.day) {
                            Text(date, format: .dateTime.day().month().year())
                        }
                    }
                }
                ForEach(summaryLines(new: plan.new.count, duplicates: plan.duplicates, unreadable: unreadable.count,
                                     tooOld: plan.tooOld, inFuture: plan.inFuture, isResult: false,
                                     readsCurrency: mapping.currency != nil), id: \.self) { line in
                    Text(verbatim: line).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("importSummary")
                Button {
                    importRows(plan)
                } label: {
                    Text("Import \(plan.new.count) transactions")
                }
                .disabled(plan.new.isEmpty)
                .accessibilityIdentifier("importConfirm")
            }
            Button("Choose another file") { isChoosingFile = true }
        } header: {
            Text("Preview")
        } footer: {
            Text("Imported payments are kept under \"Imported\", sorted into categories like the rest, and can be deleted with the rest of your data.")
        }
    }

    // MARK: Result

    private func resultSection(_ outcome: Outcome) -> some View {
        Section {
            ForEach(summaryLines(new: outcome.added, duplicates: outcome.duplicates, unreadable: outcome.unreadable,
                                 tooOld: outcome.tooOld, inFuture: outcome.inFuture, isResult: true,
                                 readsCurrency: outcome.readsCurrency), id: \.self) { line in
                Text(verbatim: line)
            }
            .accessibilityIdentifier("importResult")
            Button("Import another file") {
                self.outcome = nil
                isChoosingFile = true
            }
        } header: {
            Text("Imported")
        }
    }

    /// `readsCurrency`: the import reads a currency column, so a row can also be skipped for a
    /// code that isn't one (the wrong column picked, say).
    private func summaryLines(new: Int, duplicates: Int, unreadable: Int, tooOld: Int, inFuture: Int, isResult: Bool,
                              readsCurrency: Bool) -> [String] {
        var lines = [isResult ? String(localized: "Added \(new) transactions.") : String(localized: "\(new) new transactions.")]
        if duplicates > 0 { lines.append(String(localized: "Skipped \(duplicates) already in DayLedger.")) }
        if unreadable > 0 {
            lines.append(readsCurrency
                ? String(localized: "Skipped \(unreadable) rows without a date, an amount or a currency code.")
                : String(localized: "Skipped \(unreadable) rows without a date or an amount."))
        }
        if tooOld > 0 { lines.append(String(localized: "Skipped \(tooOld) older than the history you keep (Settings → History).")) }
        if inFuture > 0 { lines.append(String(localized: "Skipped \(inFuture) dated after today.")) }
        return lines
    }

    // MARK: Work

    /// Statements are small; anything this big isn't one.
    private static let maximumBytes = 20_000_000

    private func load(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= Self.maximumBytes else { throw ImportProblem.tooBig }
            // UTF-8 first; UK banks' older exports are often Windows-1252 (for "£").
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
                throw ImportProblem.notText
            }
            let rows = CSVImport.rows(in: text)
            guard rows.count <= CSVImport.maximumRows else { throw ImportProblem.tooBig }
            guard let suggested = CSVImport.suggestedMapping(for: rows) else { throw ImportProblem.noColumns }
            outcome = nil
            file = LoadedFile(name: url.lastPathComponent, rows: rows, columnCount: rows.map(\.count).max() ?? 0)
            if mapping == suggested {
                recompute()
            } else {
                mapping = suggested
            }
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't read the file"),
                                         message: (error as? ImportProblem)?.message ?? error.localizedDescription)
        }
    }

    private func recompute() {
        guard let file, let mapping, mapping.isValid(columnCount: file.columnCount) else {
            plan = nil
            unreadable = []
            return
        }
        let read = CSVImport.read(file.rows, with: mapping)
        unreadable = read.unreadable
        let now = Date()
        plan = CSVImport.plan(read.rows, existing: environment.transactionRepository.allStored().map(\.domain),
                              keepingSince: environment.settings.dataRetention.cutoff(now: now), now: now)
    }

    private func importRows(_ plan: CSVImport.Plan) {
        let existingIDs = Set(environment.transactionRepository.allStored().lazy.filter { $0.accountID == CSVImport.accountID }.map(\.id))
        let transactions = CSVImport.transactions(for: plan.new, existingIDs: existingIDs) { merchant, direction in
            TransactionCategoriser.categorise(bankCategory: CSVImport.bankCategory, classification: [], merchant: merchant, direction: direction)
        }
        do {
            try environment.transactionRepository.apply(transactions, refreshedAccountIDs: [])
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't import"), message: error.localizedDescription)
            return
        }
        outcome = Outcome(added: transactions.count, duplicates: plan.duplicates, unreadable: unreadable.count,
                          tooOld: plan.tooOld, inFuture: plan.inFuture, readsCurrency: mapping?.currency != nil)
        file = nil
        mapping = nil
        self.plan = nil
        unreadable = []
        // The widget shows the new history now; the account gets it on the next cloud pass.
        // (Not the alert step: an import isn't new spending to be told about.)
        environment.widgetPublisher.publish()
        environment.coordinator.schedule([.cloud])
    }

    private enum ImportProblem: Error {
        case tooBig, notText, noColumns

        var message: String {
            switch self {
            case .tooBig: String(localized: "The file is too big to be a bank statement.")
            case .notText: String(localized: "The file isn't text. Save the statement as CSV and try again.")
            case .noColumns: String(localized: "DayLedger couldn't find a column of dates and a column of amounts in it.")
            }
        }
    }
}
