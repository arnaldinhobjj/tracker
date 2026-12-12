import AccountKit
import Networking
import XCTest
@testable import DayLedger

/// Records what would be sent.
private final class RecordingSender: UsageSending, @unchecked Sendable {
    private let lock = NSLock()
    private var storedReports: [UsageReport] = []
    private var storedForgotten: [String] = []
    private var failing = false

    var reports: [UsageReport] { lock.withLock { storedReports } }
    var forgotten: [String] { lock.withLock { storedForgotten } }

    func setFailing(_ value: Bool) { lock.withLock { failing = value } }

    func send(_ report: UsageReport) async throws {
        try lock.withLock {
            if failing { throw NetworkError.offline }
            storedReports.append(report)
        }
    }

    func forget(installID: String) async throws {
        try lock.withLock {
            if failing { throw NetworkError.offline }
            storedForgotten.append(installID)
        }
    }
}

@MainActor
final class UsageCountsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var sender: RecordingSender!
    private var today = Date(timeIntervalSince1970: 1_797_000_000) // 2026-12-11 UTC

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "usagecounts.\(UUID().uuidString)")!
        sender = RecordingSender()
    }

    private func makeCounts() -> UsageCounts {
        UsageCounts(defaults: defaults, sender: sender, appVersion: "1.4", now: { [unowned self] in today })
    }

    private func day(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: "\(string)T12:00:00Z")!
    }

    func testOffByDefaultAndNothingIsSent() async {
        let counts = makeCounts()
        XCTAssertFalse(counts.isEnabled)
        XCTAssertNil(counts.installID, "No install number exists until the user opts in")

        counts.note(.onboardingReached)
        counts.note(.paywallShown)
        await counts.flush()

        XCTAssertTrue(sender.reports.isEmpty)
        XCTAssertTrue(sender.forgotten.isEmpty)
    }

    func testOptingInSendsEachNotedStepOnceWithOnlyStepDayVersionAndInstallNumber() async throws {
        let counts = makeCounts()
        counts.note(.onboardingReached, on: day("2026-12-01"))
        counts.note(.bankConnected, on: day("2026-12-03"))

        await counts.setEnabled(true)

        let installID = try XCTUnwrap(counts.installID)
        XCTAssertNotNil(UUID(uuidString: installID))
        XCTAssertEqual(sender.reports, [
            UsageReport(installID: installID, appVersion: "1.4", events: [
                .init(step: "onboarding_reached", day: "2026-12-01"),
                .init(step: "bank_connected", day: "2026-12-03"),
            ]),
        ])

        // Nothing new: nothing more is sent.
        counts.note(.bankConnected)
        await counts.flush()
        XCTAssertEqual(sender.reports.count, 1)

        // A new step is sent on its own.
        counts.note(.paywallShown)
        await counts.flush()
        XCTAssertEqual(sender.reports.count, 2)
        XCTAssertEqual(sender.reports.last?.events, [.init(step: "paywall_shown", day: "2026-12-11")])
    }

    func testTheUploadIsExactlyTheDocumentedJSON() async throws {
        let report = UsageReport(installID: "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d", appVersion: "1.4",
                                 events: [.init(step: "trial_started", day: "2026-12-11")])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as? [String: Any])

        XCTAssertEqual(Set(json.keys), ["install_id", "app_version", "events"])
        let events = try XCTUnwrap(json["events"] as? [[String: String]])
        XCTAssertEqual(events, [["step": "trial_started", "day": "2026-12-11"]])
    }

    func testOnlyTheFiveStepsExist() {
        XCTAssertEqual(UsageStep.allCases.map(\.rawValue), [
            "onboarding_reached", "bank_connected", "paywall_shown", "trial_started", "subscription_started",
        ])
    }

    func testAStepKeepsTheDayItWasFirstReached() {
        let counts = makeCounts()
        counts.note(.paywallShown, on: day("2026-12-02"))
        counts.note(.paywallShown, on: day("2026-12-09"))
        XCTAssertEqual(counts.notedDays, ["paywall_shown": "2026-12-02"])
    }

    func testTheDayIsTheUTCDayWithNoTime() {
        XCTAssertEqual(UsageCounts.day(Date(timeIntervalSince1970: 1_797_033_599)), "2026-12-11")
        XCTAssertEqual(UsageCounts.day(Date(timeIntervalSince1970: 1_797_033_600)), "2026-12-12")
    }

    func testAFailedUploadIsRetried() async {
        let counts = makeCounts()
        counts.note(.onboardingReached)
        sender.setFailing(true)
        await counts.setEnabled(true)
        XCTAssertTrue(sender.reports.isEmpty)
        XCTAssertTrue(counts.sentSteps.isEmpty)

        sender.setFailing(false)
        await counts.flush()
        XCTAssertEqual(sender.reports.first?.events.map(\.step), ["onboarding_reached"])
        XCTAssertEqual(counts.sentSteps, ["onboarding_reached"])
    }

    func testOptingOutStopsSendingForgetsTheInstallNumberAndDeletesWhatWasSent() async throws {
        let counts = makeCounts()
        counts.note(.onboardingReached)
        await counts.setEnabled(true)
        let installID = try XCTUnwrap(counts.installID)

        await counts.setEnabled(false)

        XCTAssertFalse(counts.isEnabled)
        XCTAssertNil(counts.installID)
        XCTAssertEqual(sender.forgotten, [installID])
        XCTAssertTrue(counts.pendingForgets.isEmpty)

        counts.note(.paywallShown)
        await counts.flush()
        XCTAssertEqual(sender.reports.count, 1, "Nothing is sent after opting out")

        // Opting in again uses a new number, unrelated to the first.
        await counts.setEnabled(true)
        XCTAssertNotEqual(counts.installID, installID)
    }

    func testADeletionThatFailedIsRetriedEvenWhileOff() async throws {
        let counts = makeCounts()
        await counts.setEnabled(true)
        let installID = try XCTUnwrap(counts.installID)

        sender.setFailing(true)
        await counts.setEnabled(false)
        XCTAssertEqual(counts.pendingForgets, [installID])

        sender.setFailing(false)
        await counts.flush()
        XCTAssertEqual(sender.forgotten, [installID])
        XCTAssertTrue(counts.pendingForgets.isEmpty)
    }

    /// What "Delete all my data" and the other wipes do to the preferences.
    private func wipePreferencesKeepingDeletionsOwed() {
        let owed = UsageCounts.deletionsOwed(in: defaults)
        for key in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: key) }
        UsageCounts.keepDeletionsOwed(owed, in: defaults)
    }

    func testWipingPreferencesWhileOnStillDeletesWhatWasSent() async throws {
        let counts = makeCounts()
        counts.note(.onboardingReached)
        await counts.setEnabled(true)
        let installID = try XCTUnwrap(counts.installID)

        wipePreferencesKeepingDeletionsOwed()
        XCTAssertFalse(counts.isEnabled)
        XCTAssertNil(counts.installID)
        XCTAssertEqual(counts.pendingForgets, [installID])

        await counts.flush()
        XCTAssertEqual(sender.forgotten, [installID])
        XCTAssertTrue(counts.pendingForgets.isEmpty)
    }

    func testWipingPreferencesKeepsADeletionThatHasNotGotThrough() async throws {
        let counts = makeCounts()
        await counts.setEnabled(true)
        let installID = try XCTUnwrap(counts.installID)
        sender.setFailing(true)
        await counts.setEnabled(false) // Opted out offline: the deletion is still owed.

        wipePreferencesKeepingDeletionsOwed()
        XCTAssertEqual(counts.pendingForgets, [installID])

        sender.setFailing(false)
        await counts.flush()
        XCTAssertEqual(sender.forgotten, [installID])
    }

    func testWipingPreferencesWithCountsNeverOnLeavesNothingBehind() {
        _ = makeCounts()
        wipePreferencesKeepingDeletionsOwed()
        XCTAssertTrue(UsageCounts.deletionsOwed(in: defaults).isEmpty)
        XCTAssertNil(defaults.object(forKey: UsageCounts.Keys.pendingForgets))
    }

    func testWithoutABackendNothingIsSentEvenWhenOn() async {
        let counts = UsageCounts(defaults: defaults, sender: nil, appVersion: "1.4")
        counts.note(.onboardingReached)
        await counts.setEnabled(true)
        XCTAssertTrue(counts.isEnabled)
        XCTAssertTrue(sender.reports.isEmpty)
    }

    // MARK: Deriving steps from the app's state

    func testBankConnectionUsesTheDayItWasConnected() {
        let counts = makeCounts()
        counts.observe(UsageSignals())
        XCTAssertTrue(counts.notedDays.isEmpty)

        counts.observe(UsageSignals(firstBankConnection: day("2026-11-20")))
        XCTAssertEqual(counts.notedDays, ["bank_connected": "2026-11-20"])
    }

    func testPaywallShown() {
        let counts = makeCounts()
        counts.observe(UsageSignals(paywallShown: true))
        XCTAssertEqual(counts.notedDays, ["paywall_shown": "2026-12-11"])
    }

    func testAnExistingSubscriptionIsNotCountedAsStarted() {
        let counts = makeCounts()
        counts.observe(UsageSignals(subscription: .trial))
        counts.observe(UsageSignals(subscription: .active))
        XCTAssertTrue(counts.notedDays.isEmpty, "Only a purchase made in the app counts")
    }

    func testATrialBoughtInTheAppThenConvertingCountsBothSteps() {
        let counts = makeCounts()
        counts.observe(UsageSignals(paywallShown: true, isPurchasing: true))
        counts.observe(UsageSignals(paywallShown: true, subscription: .trial, isPurchasing: true))
        XCTAssertEqual(counts.notedDays["trial_started"], "2026-12-11")
        XCTAssertNil(counts.notedDays["subscription_started"])

        // A week later, in a new session, the trial has become a paid subscription.
        today = day("2026-12-18")
        let later = makeCounts()
        later.observe(UsageSignals(subscription: .active))
        XCTAssertEqual(later.notedDays["subscription_started"], "2026-12-18")
        XCTAssertEqual(later.notedDays["trial_started"], "2026-12-11")
    }

    func testASubscriptionBoughtWithoutATrial() {
        let counts = makeCounts()
        counts.observe(UsageSignals(isPurchasing: true))
        counts.observe(UsageSignals(subscription: .active))
        XCTAssertEqual(counts.notedDays, ["subscription_started": "2026-12-11"])
    }

    // MARK: The request

    func testTheRequestCarriesTheAnonKeyAndNeverAUserSession() async throws {
        let http = StubHTTPClient()
        http.on("/functions/v1/usage", body: #"{"stored":1}"#)
        http.on("/functions/v1/usage", body: #"{"forgotten":true}"#)
        let backend = BackendUsageSender(endpoint: URL(string: "https://example.supabase.co/functions/v1/usage")!,
                                         anonKey: "anon-key", http: http)

        try await backend.send(UsageReport(installID: "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d", appVersion: "1.4",
                                           events: [.init(step: "paywall_shown", day: "2026-12-11")]))
        try await backend.forget(installID: "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d")

        XCTAssertEqual(http.requests.count, 2)
        for request in http.requests {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer anon-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "anon-key")
        }
        let forget = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(http.requests[1].httpBody)) as? [String: Any])
        XCTAssertEqual(forget["install_id"] as? String, "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d")
        XCTAssertEqual(forget["forget"] as? Bool, true)
    }
}
