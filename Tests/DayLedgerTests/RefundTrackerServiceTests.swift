import SharedModels
import XCTest
@testable import DayLedger

/// "Waiting for a refund": the reminder, a refund settling it, and where the reminder leads.
@MainActor
final class RefundTrackerServiceTests: XCTestCase {
    private final class RecordingScheduler: NotificationScheduling {
        var grants = true
        var scheduled: [String: Date] = [:]
        var cancelled: [String] = []

        func requestAuthorization() async -> Bool { grants }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled[id] = date }
        func deliver(id: String, title: String, body: String) async {}
        func cancel(id: String) { cancelled.append(id); scheduled[id] = nil }
    }

    private let suiteName = "RefundTrackerServiceTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let start = Date(timeIntervalSince1970: 1_797_336_000)
    private var now = Date(timeIntervalSince1970: 1_797_336_000)
    private var stored: [BankTransaction] = []
    private let scheduler = RecordingScheduler()

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }

    private func transaction(_ id: String, _ minor: Int, _ direction: TransactionDirection, on date: Date) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc", merchant: "ASOS", rawDescription: "ASOS", amountMinor: minor, direction: direction,
                        bankCategory: "PURCHASE", category: .shopping, timestamp: date, hasTime: true, isPending: false)
    }

    private func makeService(isSampleData: Bool = false) -> RefundTrackerService {
        RefundTrackerService(defaults: defaults,
                             transactions: { [unowned self] from, to in stored.filter { $0.timestamp >= from && $0.timestamp < to } },
                             scheduler: scheduler, isSampleData: isSampleData, now: { [unowned self] in now })
    }

    func testMarkingSchedulesOneReminderFourteenDaysLater() async throws {
        let payment = transaction("p1", 6_000, .debit, on: day(0))
        stored = [payment]
        now = day(1)
        let service = makeService()
        await service.expect(payment, expectedMinor: nil)
        let item = try XCTUnwrap(service.item(for: "p1"))
        XCTAssertEqual(scheduler.scheduled[RefundTrackerService.notificationID(for: item)], day(15))
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: RefundTrackerService.notificationID(for: item)), .reminder)
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: RefundTrackerService.notificationID(for: item)),
                       .transaction(key: LargePaymentAlertService.key(payment)))
        // Kept across launches.
        XCTAssertEqual(makeService().item(for: "p1"), item)
    }

    func testARefundCancelsTheReminder() async throws {
        let payment = transaction("p1", 6_000, .debit, on: day(0))
        stored = [payment]
        let service = makeService()
        await service.expect(payment, expectedMinor: 2_000)
        let id = RefundTrackerService.notificationID(for: try XCTUnwrap(service.item(for: "p1")))
        stored.append(transaction("r1", 2_000, .credit, on: day(5)))
        now = day(6)
        service.check()
        XCTAssertEqual(service.item(for: "p1")?.refundID, "r1")
        XCTAssertTrue(scheduler.cancelled.contains(id))
        XCTAssertTrue(service.refunds.outstanding.isEmpty)
    }

    func testARefundAlreadyThereSettlesItWithoutAReminder() async {
        let payment = transaction("p1", 6_000, .debit, on: day(0))
        stored = [payment, transaction("r1", 6_000, .credit, on: day(2))]
        now = day(3)
        let service = makeService()
        await service.expect(payment, expectedMinor: nil)
        XCTAssertNotNil(service.item(for: "p1")?.receivedAt)
        XCTAssertTrue(scheduler.scheduled.isEmpty)
    }

    func testStoppingCancelsAndSampleDataNeverSchedules() async throws {
        let payment = transaction("p1", 6_000, .debit, on: day(0))
        stored = [payment]
        let service = makeService()
        await service.expect(payment, expectedMinor: nil)
        let id = RefundTrackerService.notificationID(for: try XCTUnwrap(service.item(for: "p1")))
        service.stopWaiting(paymentID: "p1")
        XCTAssertNil(service.item(for: "p1"))
        XCTAssertNil(scheduler.scheduled[id])

        let sample = makeService(isSampleData: true)
        await sample.expect(payment, expectedMinor: nil)
        XCTAssertNotNil(sample.item(for: "p1"), "Still shown as waiting")
        XCTAssertTrue(scheduler.scheduled.isEmpty, "But no reminder for sample data")
    }

    func testReminderSaysHowMuchAndFromWhom() {
        let item = ExpectedRefunds.Item(id: "p1", merchant: "ASOS", paymentMinor: 6_000, expectedMinor: 2_000, paymentDate: day(0),
                                        markedAt: day(0), paymentKey: "k")
        let (title, body) = RefundTrackerService.reminderText(for: item, displayName: { $0 == "ASOS" ? "Asos" : $0 })
        XCTAssertEqual(title, "Still waiting for a refund?")
        XCTAssertTrue(body.contains("£20.00 from Asos"), body)
    }
}
