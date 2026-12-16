import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class SubscriptionChangeAlertServiceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)

    private func payment(_ merchant: String, amount: Int, previous: Int? = nil, occurrences: Int = 5,
                         daysAgo: Double = 1, firstPaidDaysAgo: Double = 200) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: .monthly, amountMinor: amount, occurrences: occurrences,
                         lastPaid: now.addingTimeInterval(-daysAgo * 86_400), nextExpected: now.addingTimeInterval(29 * 86_400),
                         previousAmountMinor: previous, firstPaid: now.addingTimeInterval(-firstPaidDaysAgo * 86_400))
    }

    private final class Scheduler: NotificationScheduling {
        var granted = true
        var delivered: [(id: String, title: String, body: String)] = []
        func requestAuthorization() async -> Bool { granted }
        func permissionIsUndecided() async -> Bool { false }
        func schedule(id: String, title: String, body: String, at date: Date) async {}
        func deliver(id: String, title: String, body: String) async { delivered.append((id, title, body)) }
        func cancel(id: String) {}
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "SubscriptionChangeAlertServiceTests.\(UUID().uuidString)")!
    }

    func testARiseAndANewPaymentAreFoundRecentOnesOnly() {
        let changes = RegularPaymentChange.changes(in: [
            payment("Netflix", amount: 1_299, previous: 1_099),
            payment("Spotify", amount: 1_199, previous: 1_179),                 // 20p: too small
            payment("Gym", amount: 3_000, previous: 2_500, daysAgo: 20),        // An old charge
            payment("Disney+", amount: 799, occurrences: 2, firstPaidDaysAgo: 32),
            payment("Hidden", amount: 999, previous: 500),
            payment("Phone", amount: 2_000),
        ], hidden: ["hidden|monthly"], now: now)
        XCTAssertEqual(changes.map(\.payment.merchant), ["Netflix", "Disney+"])
        XCTAssertEqual(changes.first?.kind, .priceRise(riseMinor: 200))
        XCTAssertEqual(changes.last?.kind, .new)
    }

    func testTheWordingNamesTheMerchantAndAmounts() {
        let rise = RegularPaymentChange(payment: payment("Netflix", amount: 1_299, previous: 1_099), kind: .priceRise(riseMinor: 200))
        let text = rise.text { $0 == "Netflix" ? "Netflix UK" : $0 }
        XCTAssertTrue(text.title.contains("Netflix UK"))
        XCTAssertTrue(text.body.contains("£12.99") && text.body.contains("£10.99"), text.body)
    }

    func testTheNotificationOpensThePaymentsPage() {
        let rise = RegularPaymentChange(payment: payment("Netflix", amount: 1_299, previous: 1_099), kind: .priceRise(riseMinor: 200))
        let new = RegularPaymentChange(payment: payment("Disney+", amount: 799), kind: .new)
        XCTAssertEqual(SubscriptionChangeAlertService.paymentID(fromNotificationID: SubscriptionChangeAlertService.notificationID(rise)),
                       "netflix|monthly")
        XCTAssertEqual(NotificationRoute.destination(forNotificationID: SubscriptionChangeAlertService.notificationID(new)),
                       .regularPayments(paymentID: "disney+|monthly"))
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: SubscriptionChangeAlertService.notificationID(new)), .alert)
        XCTAssertNil(SubscriptionChangeAlertService.paymentID(fromNotificationID: "app.dayledger.other"))
    }

    func testOffAtFirstAndTurningOnDoesntAlertAboutWhatsAlreadyThere() async {
        let scheduler = Scheduler()
        var payments = [payment("Netflix", amount: 1_299, previous: 1_099)]
        let service = SubscriptionChangeAlertService(payments: { _ in payments }, hidden: { [] }, scheduler: scheduler,
                                                     defaults: makeDefaults(), isSampleData: false, now: { self.now })
        XCTAssertFalse(service.settings.isEnabled)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty, "Off until switched on")

        await service.setEnabled(true)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty, "Netflix's rise was there before the switch")

        payments.append(payment("Disney+", amount: 799, occurrences: 2, firstPaidDaysAgo: 32))
        await service.check()
        await service.check()
        XCTAssertEqual(scheduler.delivered.map(\.id), [SubscriptionChangeAlertService.notificationPrefix + "new|disney+|monthly"],
                       "Sent once")
    }

    func testNothingForSampleDataOrWithoutPermission() async {
        let scheduler = Scheduler()
        scheduler.granted = false
        let refused = SubscriptionChangeAlertService(payments: { _ in [] }, hidden: { [] }, scheduler: scheduler,
                                                     defaults: makeDefaults(), isSampleData: false, now: { self.now })
        let isOn = await refused.setEnabled(true)
        XCTAssertFalse(isOn)

        let sample = SubscriptionChangeAlertService(payments: { _ in [self.payment("Netflix", amount: 1_299, previous: 1_099)] },
                                                    hidden: { [] }, scheduler: Scheduler(), defaults: makeDefaults(),
                                                    isSampleData: true, now: { self.now })
        sample.settings.isEnabled = true
        await sample.check()
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }
}
