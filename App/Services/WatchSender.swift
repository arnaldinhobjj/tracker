import Foundation
import os
import SharedModels
import WatchConnectivity

/// Sends the watch its glance (today's total, left today, streak) over WatchConnectivity.
///
/// Only `WidgetPublisher` calls it, after it has written the real widget snapshot, so sample data,
/// UI tests and the developer account (which have no widget store) never reach the watch. It uses
/// the application context: the system keeps only the latest one and delivers it when the watch
/// app next runs, so nothing queues up while the watch is away.
final class WatchSender: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchSender()

    private let lock = OSAllocatedUnfairLock<State>(initialState: State())
    /// Every flush runs here, one at a time and in order, so an older glance read by one flush can
    /// never be sent after a newer one (for example a clear racing the activation callback).
    private let queue = DispatchQueue(label: "app.dayledger.watch-sender")

    private struct State {
        var activated = false
        /// The latest glance, kept until the session is ready (`.some(nil)`: clear the watch).
        var latest: WatchGlance??
    }

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    /// Sends `glance` (nil clears the watch) when it differs from what the watch last got.
    func send(_ glance: WatchGlance?) {
        guard let session else { return }
        let ready = lock.withLock { state -> Bool in
            state.latest = .some(glance)
            return state.activated
        }
        if ready {
            queue.async { [self] in flush(WCSession.default) }
        } else if session.delegate == nil || session.delegate === self {
            session.delegate = self
            session.activate()
        }
    }

    /// Only on `queue`.
    private func flush(_ session: WCSession) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        guard let latest = lock.withLock({ $0.latest }) else { return }
        // Skip a context the watch already has: each update wakes it.
        if let current = WatchGlance.fromApplicationContext(session.applicationContext) {
            switch (current, latest) {
            case (nil, nil): return
            case let (old?, new?) where old.hasSameContent(as: new): return
            default: break
            }
        }
        try? session.updateApplicationContext(WatchGlance.applicationContext(for: latest))
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        lock.withLock { $0.activated = true }
        queue.async { [self] in flush(WCSession.default) }
    }

    /// The watch app was installed (or the user paired another watch): send it what it missed.
    func sessionWatchStateDidChange(_ session: WCSession) {
        queue.async { [self] in flush(WCSession.default) }
    }

    /// A payment added on the watch while the iPhone was reachable: save it and say how it went.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let reply = ReplyBox(send: replyHandler)
        guard let request = WatchPaymentRequest(message: message) else {
            reply.send(WatchPaymentReply.invalid.message)
            return
        }
        Task { @MainActor in
            let outcome = WatchSender.receivePayment?(request) ?? .failed
            reply.send(outcome.message)
        }
    }

    /// A payment queued on the watch while the iPhone wasn't reachable (also the copy of one that
    /// was sent as a message: the id keeps it from being saved twice).
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let request = WatchPaymentRequest(message: userInfo) else { return }
        Task { @MainActor in _ = WatchSender.receivePayment?(request) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        lock.withLock { $0.activated = false }
    }

    /// Switching to another watch: start again so the new one gets the glance.
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}

/// WatchConnectivity's reply handler, called once from the main actor.
private struct ReplyBox: @unchecked Sendable {
    let send: ([String: Any]) -> Void
}

extension WatchSender {
    /// Saves a payment added on the watch (set by `WatchPaymentReceiver.start(in:)`). Nil in UI
    /// tests, sample data and the developer account: the watch is then told it failed.
    @MainActor static var receivePayment: (@MainActor (WatchPaymentRequest) -> WatchPaymentReply)?

    /// Starts the session at launch, so a payment from the watch arrives even before a glance is
    /// sent. Does nothing where WatchConnectivity isn't supported (iPad).
    func activate() {
        guard let session, session.delegate == nil || session.delegate === self else { return }
        session.delegate = self
        if session.activationState != .activated { session.activate() }
    }

    /// Whether Require Face ID is on: the watch then shows no merchants. Set by `start(in:)`.
    @MainActor static var hidesMerchants: @MainActor () -> Bool = { false }

    /// Wires the Face ID setting in. Called once at launch.
    @MainActor static func start(in environment: AppEnvironment) {
        hidesMerchants = { [settings = environment.settings] in settings.appLockEnabled }
    }

    /// The glance for `snapshot`, with the second page's budgets and latest payments (from the
    /// last `recentDays` days), merchants renamed as on the iPhone.
    @MainActor static func glance(snapshot: WidgetSnapshot, now: Date, repository: TransactionRepository) -> WatchGlance {
        let start = now.addingTimeInterval(-Double(recentDays) * 86_400)
        let recent = repository.transactions(from: start, to: now.addingTimeInterval(3_600))
        let names = Dictionary(recent.map { ($0.merchant, MerchantRenameStore.displayName(for: $0.merchant)) },
                               uniquingKeysWith: { first, _ in first })
        let hides = hidesMerchants()
        return WatchGlance(snapshot: snapshot, now: now)
            .withDetails(budgets: snapshot.budgets?.statuses ?? [], month: snapshot.budgets?.month, recent: recent,
                         hidesMerchants: hides, displayName: { names[$0] ?? $0 })
            .withAddChoices(recent: recent, offered: ManualPaymentDraft.categories, hidesMerchants: hides,
                            displayName: { names[$0] ?? $0 })
    }

    /// How far back the latest payments are looked for.
    static let recentDays = 30
}
