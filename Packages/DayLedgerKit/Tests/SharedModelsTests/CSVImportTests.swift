@testable import SharedModels
import XCTest

final class CSVImportTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> DateComponents {
        DateComponents(year: year, month: month, day: day)
    }

    private func tx(_ merchant: String, _ signedPence: Int, on timestamp: Date, raw: String? = nil) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "bank", merchant: merchant, rawDescription: raw ?? merchant.uppercased(),
                        amountMinor: abs(signedPence), direction: signedPence < 0 ? .debit : .credit,
                        bankCategory: "PURCHASE", category: .shopping, timestamp: timestamp, hasTime: true, isPending: false)
    }

    // MARK: Reading the file

    func testFieldsFollowCSVQuoting() {
        let text = "\u{FEFF}Date,Description,Amount\r\n2025-01-02,\"Smith, J \"\"rent\"\"\",-500.00\r\n\r\n2025-01-03,\"Two\nlines\",3\n"
        XCTAssertEqual(CSVImport.rows(in: text), [
            ["Date", "Description", "Amount"],
            ["2025-01-02", "Smith, J \"rent\"", "-500.00"],
            ["2025-01-03", "Two\nlines", "3"],
        ])
    }

    func testSemicolonAndTabFilesAreSplitOnTheirDelimiter() {
        XCTAssertEqual(CSVImport.rows(in: "Date;Amount\n31/01/2025;-1,50"), [["Date", "Amount"], ["31/01/2025", "-1,50"]])
        XCTAssertEqual(CSVImport.rows(in: "Date\tAmount\n31/01/2025\t-1.50"), [["Date", "Amount"], ["31/01/2025", "-1.50"]])
    }

    func testALastLineWithoutABreakIsKept() {
        XCTAssertEqual(CSVImport.rows(in: "a,b\n1,"), [["a", "b"], ["1", ""]])
    }

    // MARK: Amounts

    func testAmountsInCommonBankFormatsBecomeSignedPence() {
        let cases: [(String, Int)] = [
            ("-12.50", -1_250), ("12.5", 1_250), ("£1,234.56", 123_456), ("-£5", -500), ("(3.40)", -340),
            ("12,50", 1_250), ("1.234,56", 123_456), ("3.40 DR", -340), ("3.40CR", 340), ("+7", 700),
            ("'-3.40", -340), ("GBP 10.00", 1_000), ("1,234", 123_400), (".5", 50),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(CSVImport.amountMinor(from: text), expected, text)
        }
        for text in ["", "abc", "12.345.6", "1,23,45", "£", "12 apples"] {
            XCTAssertNil(CSVImport.amountMinor(from: text), text)
        }
    }

    // MARK: Dates

    func testDatesAreReadInEachFormat() {
        XCTAssertEqual(CSVImport.DateFormat.yearMonthDay.day(from: "2025-01-31"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.yearMonthDay.day(from: "2025-01-31T09:15:00Z"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.dayMonthYear.day(from: "31/01/2025"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.dayMonthYear.day(from: "31.01.25"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.monthDayYear.day(from: "01/31/2025"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.dayMonthNameYear.day(from: "31 Jan 2025"), day(2025, 1, 31))
        XCTAssertEqual(CSVImport.DateFormat.dayMonthNameYear.day(from: "3-February-2025"), day(2025, 2, 3))
        XCTAssertNil(CSVImport.DateFormat.dayMonthYear.day(from: "31/04/2025"))
        XCTAssertNil(CSVImport.DateFormat.dayMonthYear.day(from: "01/31/2025"))
        XCTAssertNil(CSVImport.DateFormat.yearMonthDay.day(from: "Coffee"))
    }

    func testTheFormatIsTheOneThatReadsEveryDatePreferringDayFirst() {
        XCTAssertEqual(CSVImport.dateFormat(for: ["01/02/2025", "03/04/2025"]), .dayMonthYear)
        XCTAssertEqual(CSVImport.dateFormat(for: ["01/02/2025", "12/31/2025"]), .monthDayYear)
        XCTAssertEqual(CSVImport.dateFormat(for: ["2025-02-01"]), .yearMonthDay)
        XCTAssertEqual(CSVImport.dateFormat(for: ["1 Feb 2025", ""]), .dayMonthNameYear)
        XCTAssertNil(CSVImport.dateFormat(for: ["yesterday"]))
    }

    // MARK: Columns

    func testDayLedgersOwnExportIsRecognised() throws {
        let export = CSVExport.transactions([tx("Tesco", -1_250, on: date(2025, 3, 4))], timeZone: calendar.timeZone)
        let rows = CSVImport.rows(in: export)
        let mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertTrue(mapping.hasHeader)
        XCTAssertEqual(mapping.date, 0)
        XCTAssertEqual(mapping.description, 2)
        XCTAssertEqual(mapping.amounts, .signed(column: 4, spendingIsPositive: false))
        XCTAssertEqual(mapping.dateFormat, .yearMonthDay)
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.rows, [CSVImport.Row(line: 2, day: day(2025, 3, 4), description: "Tesco", amountMinor: -1_250)])
        XCTAssertEqual(read.unreadable, [])
    }

    func testTheExportsCurrencyIsKeptOnImport() throws {
        var euros = tx("Carrefour", -2_000, on: date(2025, 3, 4))
        euros.currency = "EUR"
        let export = CSVExport.transactions([euros, tx("Tesco", -1_250, on: date(2025, 3, 5))], timeZone: calendar.timeZone)
        let rows = CSVImport.rows(in: export)
        let mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertEqual(mapping.currency, 5)
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.rows.map(\.currency), ["EUR", "GBP"])
        let made = CSVImport.transactions(for: read.rows, calendar: calendar) { _, _ in .other }
        XCTAssertEqual(made.map(\.currency), ["EUR", "GBP"])
    }

    func testABadCurrencyCodeMakesTheRowUnreadable() {
        let rows = CSVImport.rows(in: "Date,Description,Amount,Currency\n2025-03-04,Shop,-1.00,EURO\n2025-03-05,Shop,-2.00,\n")
        let mapping = CSVImport.Mapping(hasHeader: true, date: 0, description: 1, amounts: .signed(column: 2, spendingIsPositive: false),
                                        dateFormat: .yearMonthDay, currency: 3)
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.unreadable, [2])
        XCTAssertEqual(read.rows.map(\.currency), ["GBP"])
    }

    func testACurrencyColumnChosenByHandIsRead() throws {
        // No header, so the guess can't find the currency column: the user picks it.
        let rows = CSVImport.rows(in: "04/03/2025,Carrefour,-20.00,eur\n05/03/2025,Tesco,-12.50,\n")
        var mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertNil(mapping.currency)
        mapping.currency = 3
        XCTAssertTrue(mapping.isValid(columnCount: 4))
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.unreadable, [])
        XCTAssertEqual(read.rows.map(\.currency), ["EUR", "GBP"])
        XCTAssertEqual(read.rows.map(\.amountMinor), [-2_000, -1_250])
    }

    func testClearingTheCurrencyColumnReadsEveryRowInPounds() throws {
        let rows = CSVImport.rows(in: "Date,Description,Amount,Currency\n2025-03-04,Carrefour,-20.00,EUR\n2025-03-05,Shop,-2.00,Oops\n")
        var mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertEqual(mapping.currency, 3)
        mapping.currency = nil
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.unreadable, [])
        XCTAssertEqual(read.rows.map(\.currency), ["GBP", "GBP"])
    }

    func testACurrencyColumnOutsideTheFileIsInvalid() {
        let mapping = CSVImport.Mapping(hasHeader: false, date: 0, description: 1, amounts: .signed(column: 2, spendingIsPositive: false),
                                        dateFormat: .yearMonthDay, currency: 3)
        XCTAssertFalse(mapping.isValid(columnCount: 3))
        XCTAssertTrue(mapping.isValid(columnCount: 4))
    }

    func testPickingTheWrongColumnAsCurrencyMakesRowsUnreadable() {
        let rows = CSVImport.rows(in: "Date,Description,Amount\n2025-03-04,Carrefour,-20.00\n")
        let mapping = CSVImport.Mapping(hasHeader: true, date: 0, description: 1, amounts: .signed(column: 2, spendingIsPositive: false),
                                        dateFormat: .yearMonthDay, currency: 1)
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.unreadable, [2])
        XCTAssertEqual(read.rows, [])
    }

    func testMoneyOutAndMoneyInColumnsAreFound() throws {
        let rows = CSVImport.rows(in: """
        Date,Transaction type,Description,Paid out,Paid in,Balance
        02/01/2025,DEB,COSTA COFFEE,3.40,,100.00
        03/01/2025,BGC,SALARY,,"2,000.00","2,100.00"
        """)
        let mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertEqual(mapping.amounts, .split(out: 3, in: 4))
        XCTAssertEqual(mapping.description, 2)
        XCTAssertEqual(mapping.dateFormat, .dayMonthYear)
        XCTAssertEqual(CSVImport.read(rows, with: mapping).rows.map(\.amountMinor), [-340, 200_000])
    }

    func testAFileWithoutAHeaderIsMappedByWhatItHolds() throws {
        let rows = CSVImport.rows(in: """
        2025-01-02,Card payment to Pret A Manger,-4.10
        2025-01-03,Gym monthly,-30.00
        """)
        let mapping = try XCTUnwrap(CSVImport.suggestedMapping(for: rows))
        XCTAssertFalse(mapping.hasHeader)
        XCTAssertEqual(mapping, CSVImport.Mapping(hasHeader: false, date: 0, description: 1,
                                                  amounts: .signed(column: 2, spendingIsPositive: false), dateFormat: .yearMonthDay))
        XCTAssertEqual(CSVImport.read(rows, with: mapping).rows.count, 2)
    }

    func testAFileWithNoAmountsHasNoSuggestion() {
        XCTAssertNil(CSVImport.suggestedMapping(for: CSVImport.rows(in: "Name,Town\nSam,Leeds")))
        XCTAssertNil(CSVImport.suggestedMapping(for: []))
    }

    func testAMappingOutsideTheFileIsInvalid() {
        let mapping = CSVImport.Mapping(hasHeader: true, date: 0, description: 1, amounts: .signed(column: 5, spendingIsPositive: false),
                                        dateFormat: .yearMonthDay)
        XCTAssertFalse(mapping.isValid(columnCount: 3))
        XCTAssertTrue(mapping.isValid(columnCount: 6))
        var none = mapping
        none.amounts = .split(out: nil, in: nil)
        XCTAssertFalse(none.isValid(columnCount: 6))
    }

    // MARK: Rows

    func testUnreadableRowsAreCountedByLine() {
        let rows = CSVImport.rows(in: """
        Date,Description,Amount
        2025-01-02,Coffee,-3.00
        not a date,Tea,-2.00
        2025-01-04,Nothing,
        2025-01-05,Zero,0.00
        2025-01-06,,-1.00
        """)
        let mapping = CSVImport.Mapping(hasHeader: true, date: 0, description: 1,
                                        amounts: .signed(column: 2, spendingIsPositive: false), dateFormat: .yearMonthDay)
        let read = CSVImport.read(rows, with: mapping)
        XCTAssertEqual(read.rows.map(\.line), [2, 6])
        XCTAssertEqual(read.rows.last?.description, "Imported payment")
        XCTAssertEqual(read.unreadable, [3, 4, 5])
    }

    func testSpendingShownAsPositiveIsFlipped() {
        let rows = [["2025-01-02", "Coffee", "3.00"], ["2025-01-03", "Refund", "-1.00"]]
        let mapping = CSVImport.Mapping(hasHeader: false, date: 0, description: 1,
                                        amounts: .signed(column: 2, spendingIsPositive: true), dateFormat: .yearMonthDay)
        XCTAssertEqual(CSVImport.read(rows, with: mapping).rows.map(\.amountMinor), [-300, 100])
    }

    func testANegativeMoneyOutIsMoneyIn() {
        let rows = [["2025-01-02", "Reversal", "-3.00", ""]]
        let mapping = CSVImport.Mapping(hasHeader: false, date: 0, description: 1, amounts: .split(out: 2, in: 3),
                                        dateFormat: .yearMonthDay)
        XCTAssertEqual(CSVImport.read(rows, with: mapping).rows.map(\.amountMinor), [300])
    }

    func testAFormulaGuardFromTheExportIsRemovedFromNames() {
        let rows = [["2025-01-02", "'=SUM", "-3.00"], ["2025-01-02", "  Joe's   Cafe ", "-3.00"]]
        let mapping = CSVImport.Mapping(hasHeader: false, date: 0, description: 1,
                                        amounts: .signed(column: 2, spendingIsPositive: false), dateFormat: .yearMonthDay)
        XCTAssertEqual(CSVImport.read(rows, with: mapping).rows.map(\.description), ["=SUM", "Joe's Cafe"])
    }

    // MARK: Matching what's already there

    private func row(_ description: String, _ pence: Int, _ components: DateComponents) -> CSVImport.Row {
        CSVImport.Row(line: 1, day: components, description: description, amountMinor: pence)
    }

    func testARowWithTheSameAmountOnTheSameDayIsAlreadyThere() {
        let existing = [tx("Tesco", -1_250, on: date(2025, 3, 4, hour: 18))]
        let plan = CSVImport.plan([row("CARD PAYMENT TO TESCO STORES 2041", -1_250, day(2025, 3, 4)),
                                   row("Different shop", -1_250, day(2025, 3, 4)),
                                   row("Tesco", -1_251, day(2025, 3, 4))],
                                  existing: existing, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.duplicates, 1)
        XCTAssertEqual(plan.new.map(\.description), ["Different shop", "Tesco"])
    }

    func testTheSameAmountInAnotherCurrencyIsNotADuplicate() {
        var euros = tx("Tesco", -1_250, on: date(2025, 3, 4))
        euros.currency = "EUR"
        let plan = CSVImport.plan([row("Tesco", -1_250, day(2025, 3, 4))],
                                  existing: [euros], keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.duplicates, 0)
        XCTAssertEqual(plan.new.count, 1)
    }

    func testACloseDayMatchesOnlyWhenTheNameDoes() {
        let existing = [tx("Costa Coffee", -340, on: date(2025, 3, 6)), tx("Pret", -500, on: date(2025, 3, 6))]
        let plan = CSVImport.plan([row("COSTA COFFEE LONDON", -340, day(2025, 3, 4)),
                                   row("Leon", -500, day(2025, 3, 5))],
                                  existing: existing, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.duplicates, 1)
        XCTAssertEqual(plan.new.map(\.description), ["Leon"])
        // Three days apart is a different payment, even with the same name.
        let later = CSVImport.plan([row("Costa", -340, day(2025, 3, 3))], existing: existing, keepingSince: nil,
                                   now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(later.duplicates, 0)
    }

    func testACloserUnrelatedPaymentDoesNotHideAMatchingOne() {
        let existing = [tx("Tesco", -340, on: date(2025, 3, 5)), tx("Coffee", -340, on: date(2025, 3, 6))]
        let plan = CSVImport.plan([row("Coffee", -340, day(2025, 3, 4))], existing: existing, keepingSince: nil,
                                  now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.duplicates, 1)
        XCTAssertEqual(plan.new, [])
    }

    func testEachStoredTransactionMatchesOneRow() {
        let existing = [tx("Coffee", -300, on: date(2025, 3, 4))]
        let plan = CSVImport.plan([row("Coffee", -300, day(2025, 3, 4)), row("Coffee", -300, day(2025, 3, 4))],
                                  existing: existing, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.duplicates, 1)
        XCTAssertEqual(plan.new.count, 1)
    }

    func testMoneyInDoesNotMatchMoneyOut() {
        let existing = [tx("Shop", 300, on: date(2025, 3, 4))]
        let plan = CSVImport.plan([row("Shop", -300, day(2025, 3, 4))], existing: existing, keepingSince: nil,
                                  now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.new.count, 1)
    }

    func testRowsBeforeTheKeptHistoryOrInTheFutureAreLeftOut() {
        let plan = CSVImport.plan([row("Old", -100, day(2024, 1, 1)), row("Kept", -100, day(2025, 1, 1)),
                                   row("Today", -100, day(2025, 6, 1)), row("Tomorrow", -100, day(2025, 6, 2))],
                                  existing: [], keepingSince: date(2024, 6, 1, hour: 15), now: date(2025, 6, 1, hour: 9),
                                  calendar: calendar)
        XCTAssertEqual(plan.new.map(\.description), ["Kept", "Today"])
        XCTAssertEqual(plan.tooOld, 1)
        XCTAssertEqual(plan.inFuture, 1)
    }

    func testImportingTheSameFileTwiceAddsNothingTheSecondTime() {
        let rows = [row("COSTA COFFEE", -340, day(2025, 3, 4)), row("COSTA COFFEE", -340, day(2025, 3, 4)),
                    row("SALARY", 200_000, day(2025, 3, 5))]
        let first = CSVImport.plan(rows, existing: [], keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        let stored = CSVImport.transactions(for: first.new, calendar: calendar) { _, _ in .other }
        let second = CSVImport.plan(rows, existing: stored, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(second.new, [])
        XCTAssertEqual(second.duplicates, 3)
    }

    // MARK: Transactions

    func testImportedTransactionsGoToTheImportedAccountWithStableIDs() throws {
        let rows = [row("CARD PAYMENT TO COSTA COFFEE 1234", -340, day(2025, 3, 4)),
                    row("CARD PAYMENT TO COSTA COFFEE 1234", -340, day(2025, 3, 4)),
                    row("SALARY", 200_000, day(2025, 3, 5))]
        var asked: [(String, TransactionDirection)] = []
        let made = CSVImport.transactions(for: rows, calendar: calendar) { merchant, direction in
            asked.append((merchant, direction))
            return direction == .credit ? .income : .eatingOut
        }
        XCTAssertEqual(made.count, 3)
        let coffee = try XCTUnwrap(made.first)
        XCTAssertEqual(coffee.accountID, CSVImport.accountID)
        XCTAssertTrue(coffee.id.hasPrefix("imported:"))
        XCTAssertEqual(coffee.merchant, "Costa Coffee")
        XCTAssertEqual(coffee.rawDescription, "CARD PAYMENT TO COSTA COFFEE 1234")
        XCTAssertEqual(coffee.amountMinor, 340)
        XCTAssertEqual(coffee.direction, .debit)
        XCTAssertEqual(coffee.category, .eatingOut)
        XCTAssertEqual(coffee.bankCategory, CSVImport.bankCategory)
        XCTAssertFalse(coffee.hasTime)
        XCTAssertFalse(coffee.isPending)
        XCTAssertEqual(coffee.timestamp, date(2025, 3, 4))
        XCTAssertEqual(made[2].direction, .credit)
        XCTAssertEqual(made[2].category, .income)
        XCTAssertEqual(asked.map(\.0), ["Costa Coffee", "Costa Coffee", "Salary"])
        // Identical rows get their own IDs, and the same rows give the same IDs again.
        XCTAssertEqual(Set(made.map(\.id)).count, 3)
        XCTAssertEqual(CSVImport.transactions(for: rows, calendar: calendar) { _, _ in .other }.map(\.id), made.map(\.id))
    }

    func testARowLikeOneImportedEarlierGetsItsOwnID() {
        let coffee = row("Coffee", -300, day(2025, 3, 4))
        let first = CSVImport.transactions(for: [coffee], calendar: calendar) { _, _ in .other }
        // A later statement has that coffee twice: one is already stored, the other is new.
        let plan = CSVImport.plan([coffee, coffee], existing: first, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(plan.new.count, 1)
        let second = CSVImport.transactions(for: plan.new, existingIDs: Set(first.map(\.id)), calendar: calendar) { _, _ in .other }
        XCTAssertEqual(second.count, 1)
        XCTAssertNotEqual(second[0].id, first[0].id)
        // And a third import of the same statement finds both.
        let third = CSVImport.plan([coffee, coffee], existing: first + second, keepingSince: nil, now: date(2025, 6, 1), calendar: calendar)
        XCTAssertEqual(third.new, [])
    }

    func testTheFingerprintIsStable() {
        XCTAssertEqual(CSVImport.fingerprint(""), "cbf29ce484222325")
        XCTAssertEqual(CSVImport.fingerprint("a"), "af63dc4c8601ec8c")
    }
}
