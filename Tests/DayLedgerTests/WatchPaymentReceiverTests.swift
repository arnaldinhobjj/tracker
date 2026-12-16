import SharedModels
import XCTest
@testable import DayLedger

/// Cash payments from the watch: saved once even when they arrive twice, and the watch hears why
/// one wasn't.
@MainActor
final class WatchPaymentReceiverTests: XCTestCase {
    private let suiteName = "WatchPaymentReceiverTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let now = Date(timeIntervalSince1970: 1_797_336_000)

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func request(id: String = "w1", amountMinor: Int = 450) -> WatchPaymentRequest {
        WatchPaymentRequest(id: id, amountMinor: amountMinor, merchant: "Market stall", categoryID: "cash", date: now)
    }

    private func saved(_ request: WatchPaymentRequest) -> AddPaymentOutcome {
        .added(BankTransaction(id: "manual:\(request.id)", accountID: ManualPayment.accountID, merchant: request.merchant,
                               rawDescription: request.merchant, amountMinor: request.amountMinor, direction: .debit,
                               bankCategory: ManualPayment.bankCategory, category: .cash, timestamp: request.date,
                               hasTime: true, isPending: false))
    }

    func testSavedOnceWhenSentTwice() {
        var adds: [WatchPaymentRequest] = []
        let receiver = WatchPaymentReceiver(defaults: defaults) { [unowned self] in
            adds.append($0)
            return saved($0)
        }
        XCTAssertEqual(receiver.receive(request()), .added)
        XCTAssertEqual(receiver.receive(request()), .duplicate, "The queued copy of a message")
        XCTAssertEqual(receiver.receive(request(id: "w2")), .added)
        XCTAssertEqual(adds.map(\.id), ["w1", "w2"])
        XCTAssertEqual(adds.first?.categoryID, "cash")
        XCTAssertEqual(adds.first?.date, now, "Dated when it was added on the watch")
    }

    func testWhyAPaymentWasntSaved() {
        XCTAssertEqual(WatchPaymentReceiver(defaults: defaults) { _ in .noBank }.receive(request()), .noBank)
        XCTAssertEqual(WatchPaymentReceiver(defaults: defaults) { _ in .failed }.receive(request()), .failed)
        XCTAssertEqual(WatchPaymentReceiver(defaults: defaults) { _ in nil }.receive(request()), .failed, "Nothing to save with")
        var called = false
        let receiver = WatchPaymentReceiver(defaults: defaults) { _ in called = true; return .noBank }
        XCTAssertEqual(receiver.receive(request(amountMinor: 0)), .invalid)
        XCTAssertFalse(called, "An invalid payment isn't passed on")
        // Not saved, so a retry goes through.
        XCTAssertEqual(WatchPaymentReceiver(defaults: defaults) { [unowned self] in saved($0) }.receive(request()), .added)
    }

    func testOnlyTheLatestIDsAreKept() {
        let receiver = WatchPaymentReceiver(defaults: defaults) { [unowned self] in saved($0) }
        for index in 0...WatchPaymentReceiver.keptIDs {
            XCTAssertEqual(receiver.receive(request(id: "w\(index)")), .added)
        }
        XCTAssertEqual(defaults.stringArray(forKey: WatchPaymentReceiver.receivedKey)?.count, WatchPaymentReceiver.keptIDs)
    }
}
