import SharedModels
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Export: the user's transactions and visits as CSV files, saved where they choose
/// (Files, iCloud Drive, another app's folder). Nothing is written until they pick a place.
struct ExportSettingsSection: View {
    let environment: AppEnvironment

    @State private var document: CSVDocument?
    @State private var filename = ""
    @State private var result: UserFacingError?

    var body: some View {
        Section {
            Button("Export transactions (CSV)", systemImage: "square.and.arrow.up") {
                export(name: "transactions", csv: CSVExport.transactions(environment.transactionRepository.allStored().map(\.domain)))
            }
            .accessibilityIdentifier("exportTransactions")
            Button("Export visits (CSV)", systemImage: "square.and.arrow.up") {
                export(name: "visits", csv: CSVExport.visits(environment.visitRepository.allVisits().map(\.domain)))
            }
            .accessibilityIdentifier("exportVisits")
        } header: {
            Text("Export")
        } footer: {
            Text("Everything stored on this iPhone, as a spreadsheet file. The file isn't encrypted: keep it somewhere safe.")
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
