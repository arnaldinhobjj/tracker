import AccountKit
import XCTest
@testable import DayLedger

/// Records what would be sent.
private final class ReportRecorder: UsageSending, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [UsageReport] = []

    var reports: [UsageReport] { lock.withLock { stored } }

    func send(_ report: UsageReport) async throws {
        lock.withLock { stored.append(report) }
    }

    func forget(installID: String) async throws {}
}

@MainActor
final class ExperimentsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var sender: ReportRecorder!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "experiments.\(UUID().uuidString)")!
        sender = ReportRecorder()
    }

    // MARK: Assignment

    func testTheVariantIsDrawnOnceAndKept() {
        var draws = 0
        let experiments = Experiments(defaults: defaults, pick: { draws += 1; return .b })
        XCTAssertEqual(experiments.paywallVariant, .b)
        XCTAssertEqual(experiments.paywallVariant, .b)
        XCTAssertEqual(draws, 1)

        // A later launch reads the stored variant and never draws again.
        let relaunched = Experiments(defaults: defaults, pick: { XCTFail("Drew again"); return .a })
        XCTAssertEqual(relaunched.paywallVariant, .b)
        XCTAssertEqual(defaults.string(forKey: Experiments.Keys.paywall), "b")
    }

    func testWipedPreferencesDrawAgain() {
        XCTAssertEqual(Experiments(defaults: defaults, pick: { .a }).paywallVariant, .a)
        defaults.removeObject(forKey: Experiments.Keys.paywall)
        XCTAssertEqual(Experiments(defaults: defaults, pick: { .b }).paywallVariant, .b)
    }

    func testTheRandomDrawGivesBothVariants() {
        var seen = Set<PaywallVariant>()
        for _ in 0..<200 {
            let fresh = UserDefaults(suiteName: "experiments.draw.\(UUID().uuidString)")!
            seen.insert(Experiments(defaults: fresh).paywallVariant)
            if seen.count == 2 { break }
        }
        XCTAssertEqual(seen, [.a, .b])
    }

    func testUITestsAndSampleDataAlwaysSeeAAndRecordNothing() {
        let experiments = Experiments.make(defaults: defaults, isUITesting: true)
        XCTAssertEqual(experiments.paywallVariant, .a)
        XCTAssertNil(experiments.recordedPaywallVariant)
        XCTAssertNil(defaults.string(forKey: Experiments.Keys.paywall), "No place in the experiment is taken")
    }

    func testARealInstallRecordsItsVariant() {
        let experiments = Experiments(defaults: defaults, pick: { .b })
        XCTAssertEqual(experiments.recordedPaywallVariant, .b)
    }

    // MARK: What each variant shows

    func testVariantAIsTheOriginalPaywall() {
        XCTAssertEqual(PaywallVariant.a.headline, "DayLedger Pro")
        XCTAssertEqual(PaywallVariant.a.planOrder([.monthly, .yearly]), [.yearly, .monthly])
    }

    func testVariantBHasItsOwnHeadlineAndListsMonthlyFirst() {
        XCTAssertNotEqual(PaywallVariant.b.headline, PaywallVariant.a.headline)
        XCTAssertNotEqual(PaywallVariant.b.subtitle, PaywallVariant.a.subtitle)
        XCTAssertEqual(PaywallVariant.b.planOrder([.monthly, .yearly]), [.monthly, .yearly])
    }

    func testPlanOrderLeavesOutPlansNotOnSale() {
        XCTAssertEqual(PaywallVariant.a.planOrder([.monthly]), [.monthly])
        XCTAssertEqual(PaywallVariant.b.planOrder([.yearly]), [.yearly])
        XCTAssertEqual(PaywallVariant.b.planOrder([]), [])
    }

    // MARK: Recording through the usage counts

    private func makeCounts(variant: PaywallVariant?) -> UsageCounts {
        UsageCounts(defaults: defaults, sender: sender, appVersion: "1.4",
                    now: { Date(timeIntervalSince1970: 1_797_000_000) }, // 2026-12-11 UTC
                    paywallVariant: { variant })
    }

    func testPaywallShownAndTrialStartedCarryTheVariantOtherStepsDont() async throws {
        let counts = makeCounts(variant: .b)
        counts.note(.onboardingReached)
        counts.note(.paywallShown)
        counts.note(.trialStarted)
        counts.note(.subscriptionStarted)
        await counts.setEnabled(true)

        let events = try XCTUnwrap(sender.reports.first?.events)
        XCTAssertEqual(events, [
            .init(step: "onboarding_reached", day: "2026-12-11"),
            .init(step: "paywall_shown", day: "2026-12-11", variant: "b"),
            .init(step: "trial_started", day: "2026-12-11", variant: "b"),
            .init(step: "subscription_started", day: "2026-12-11"),
        ])
    }

    func testNoVariantIsSentWhileTheCountsAreOff() async {
        let counts = makeCounts(variant: .a)
        counts.note(.paywallShown)
        counts.note(.trialStarted)
        await counts.flush()

        XCTAssertTrue(sender.reports.isEmpty)
        // Kept on this device only, ready in case the user opts in later.
        XCTAssertEqual(counts.notedVariants, ["paywall_shown": "a", "trial_started": "a"])
    }

    func testAnInstallOutsideTheExperimentSendsNoVariant() async throws {
        let counts = makeCounts(variant: nil)
        counts.note(.paywallShown)
        await counts.setEnabled(true)

        XCTAssertEqual(sender.reports.first?.events, [.init(step: "paywall_shown", day: "2026-12-11")])
        XCTAssertTrue(counts.notedVariants.isEmpty)
    }

    func testTheVariantKeyIsInTheJSONOnlyWhenThereIsOne() throws {
        let report = UsageReport(installID: "0b8f6f0e-1c1d-4f6e-9a57-0d7f3a1c2b3d", appVersion: "1.4", events: [
            .init(step: "paywall_shown", day: "2026-12-11", variant: "b"),
            .init(step: "bank_connected", day: "2026-12-11"),
        ])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as? [String: Any])
        let events = try XCTUnwrap(json["events"] as? [[String: String]])
        XCTAssertEqual(events, [
            ["step": "paywall_shown", "day": "2026-12-11", "variant": "b"],
            ["step": "bank_connected", "day": "2026-12-11"],
        ])
    }

    func testATrialCountsOnlyWhenThePaywallWasShownWithAVariant() async throws {
        // The paywall was first shown before the experiment existed (no variant on record).
        makeCounts(variant: nil).note(.paywallShown)

        // After the update the install is in variant B and starts a trial.
        let counts = makeCounts(variant: .b)
        counts.note(.paywallShown)
        counts.note(.trialStarted)
        await counts.setEnabled(true)

        XCTAssertTrue(counts.notedVariants.isEmpty)
        XCTAssertEqual(sender.reports.first?.events, [
            .init(step: "paywall_shown", day: "2026-12-11"),
            .init(step: "trial_started", day: "2026-12-11"),
        ])
    }

    func testATrialTakesTheVariantThePaywallWasShownWith() {
        makeCounts(variant: .a).note(.paywallShown)
        let counts = makeCounts(variant: .b) // e.g. drawn again after a partial wipe
        counts.note(.trialStarted)
        XCTAssertEqual(counts.notedVariants, ["paywall_shown": "a", "trial_started": "a"])
    }

    func testTheVariantNotedWithAStepIsKeptEvenIfTheInstallsVariantChanges() {
        let experiments = Experiments(defaults: defaults, pick: { .a })
        let counts = UsageCounts(defaults: defaults, sender: sender, appVersion: "1.4",
                                 now: { Date(timeIntervalSince1970: 1_797_000_000) },
                                 paywallVariant: { experiments.recordedPaywallVariant })
        counts.note(.paywallShown)
        defaults.set("b", forKey: Experiments.Keys.paywall) // e.g. drawn again after a wipe
        counts.note(.paywallShown)
        XCTAssertEqual(counts.notedVariants, ["paywall_shown": "a"])
    }
}
