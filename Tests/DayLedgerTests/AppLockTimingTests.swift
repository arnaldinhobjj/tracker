import SwiftUI
import XCTest
@testable import DayLedger

/// Settings → Lock → Require after: Immediately, 1 minute or 5 minutes in the background.
@MainActor
final class AppLockTimingTests: XCTestCase {
    private final class FakeAuthenticator: DeviceAuthenticating {
        var requests = 0
        var succeeds = true
        func canAuthenticate() -> Bool { true }
        func authenticate(reason: String) async -> Bool {
            requests += 1
            return succeeds
        }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private var defaults: UserDefaults!
    private var clock: Clock!
    private var authenticator: FakeAuthenticator!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        clock = Clock()
        authenticator = FakeAuthenticator()
    }

    /// An unlocked lock with "Require after" set to `delay`.
    private func makeUnlockedLock(_ delay: AppLockDelay) async -> AppLock {
        let settings = AppSettings(defaults: defaults)
        settings.appLockEnabled = true
        let clock = clock!
        let lock = AppLock(settings: settings, authenticator: authenticator, defaults: defaults, now: { clock.now })
        lock.requireAfter = delay
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)
        return lock
    }

    /// Leaves the app for `seconds` the way iOS does: inactive, background, inactive, active.
    private func leave(_ lock: AppLock, for seconds: TimeInterval) {
        lock.sceneDidChange(to: .inactive)
        lock.sceneDidChange(to: .background)
        clock.advance(seconds)
        lock.sceneDidChange(to: .inactive)
        lock.sceneDidChange(to: .active)
    }

    // MARK: The rule

    func testTheRule() {
        let left = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(AppLockDelay.immediately.shouldLock(backgroundedAt: left, now: left))
        XCTAssertFalse(AppLockDelay.oneMinute.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(59)))
        XCTAssertTrue(AppLockDelay.oneMinute.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(60)), "Exactly the delay locks")
        XCTAssertFalse(AppLockDelay.fiveMinutes.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(299)))
        XCTAssertTrue(AppLockDelay.fiveMinutes.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(300)))
        XCTAssertTrue(AppLockDelay.fiveMinutes.shouldLock(backgroundedAt: left, now: left.addingTimeInterval(-10)),
                      "Turning the clock back can't keep the app open")
    }

    func testImmediatelyByDefaultAndAfterAWipe() {
        XCTAssertEqual(AppLockDelay.stored(in: defaults), .immediately)
        defaults.set(AppLockDelay.fiveMinutes.rawValue, forKey: AppLockDelay.defaultsKey)
        XCTAssertEqual(AppLockDelay.stored(in: defaults), .fiveMinutes)
        defaults.set(42, forKey: AppLockDelay.defaultsKey)
        XCTAssertEqual(AppLockDelay.stored(in: defaults), .immediately, "An unknown value falls back to the safest choice")

        let lock = AppLock(settings: AppSettings(defaults: defaults), authenticator: authenticator, defaults: defaults)
        lock.requireAfter = .oneMinute
        defaults.removeObject(forKey: AppLockDelay.defaultsKey) // What Delete all my data does.
        XCTAssertEqual(lock.requireAfter, .immediately)
    }

    // MARK: AppLock

    func testImmediatelyLocksInTheBackgroundAsBefore() async {
        let lock = await makeUnlockedLock(.immediately)
        lock.sceneDidChange(to: .background)
        XCTAssertTrue(lock.isLocked)
        XCTAssertTrue(lock.isCovered)
    }

    func testAShortTripAwayStaysUnlockedButIsCoveredInTheAppSwitcher() async {
        let lock = await makeUnlockedLock(.oneMinute)
        lock.sceneDidChange(to: .inactive)
        XCTAssertTrue(lock.isCovered, "The app switcher cover doesn't wait for the delay")
        lock.sceneDidChange(to: .background)
        XCTAssertFalse(lock.isLocked, "Not locked until the minute is up")
        XCTAssertTrue(lock.isCovered)

        clock.advance(30)
        lock.sceneDidChange(to: .inactive)
        lock.sceneDidChange(to: .active)
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(lock.isCovered)
        XCTAssertEqual(authenticator.requests, 1, "No Face ID after a short trip away (only the first unlock)")
    }

    func testLocksWhenAwayForTheDelay() async {
        let lock = await makeUnlockedLock(.fiveMinutes)
        leave(lock, for: 4 * 60)
        XCTAssertFalse(lock.isLocked)
        leave(lock, for: 5 * 60)
        XCTAssertTrue(lock.isLocked)
        XCTAssertTrue(lock.isCovered)
    }

    func testEachTripIsTimedFromItsOwnStart() async {
        let lock = await makeUnlockedLock(.oneMinute)
        leave(lock, for: 50)
        leave(lock, for: 50)
        XCTAssertFalse(lock.isLocked, "Two short trips don't add up")
    }

    func testAsksForFaceIDWhenItComesBackLocked() async {
        let lock = await makeUnlockedLock(.oneMinute)
        leave(lock, for: 61)
        XCTAssertTrue(lock.isLocked)
        // The prompt runs in a Task started by .active.
        for _ in 0..<20 where lock.isLocked { await Task.yield() }
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(authenticator.requests, 2)
    }

    func testAsksAgainAfterACancelledPromptAndATripAway() async {
        let lock = await makeUnlockedLock(.oneMinute)
        authenticator.succeeds = false
        leave(lock, for: 61)
        for _ in 0..<20 where authenticator.requests < 2 { await Task.yield() }
        XCTAssertEqual(authenticator.requests, 2, "The automatic prompt was shown and cancelled")
        XCTAssertTrue(lock.isLocked)

        authenticator.succeeds = true
        leave(lock, for: 5) // Still locked, so the delay doesn't apply.
        for _ in 0..<20 where lock.isLocked { await Task.yield() }
        XCTAssertEqual(authenticator.requests, 3, "Coming back asks again by itself, as before")
        XCTAssertFalse(lock.isLocked)
    }

    func testTurningTheLockOffForgetsATripInProgress() async {
        let lock = await makeUnlockedLock(.oneMinute)
        lock.sceneDidChange(to: .background)
        _ = await lock.setEnabled(false)
        clock.advance(120)
        lock.sceneDidChange(to: .active)
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(lock.isCovered)
    }
}
