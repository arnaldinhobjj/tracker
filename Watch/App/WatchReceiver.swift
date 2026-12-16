import Foundation
import os
import WatchConnectivity
import WidgetKit

/// Receives the glance the iPhone sends (WatchConnectivity application context), keeps it in the
/// App Group for the complications, and hands it to the app's model.
final class WatchReceiver: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchReceiver()

    private let store = WatchGlanceStore.shared
    private let waiting = OSAllocatedUnfairLock<[@Sendable () -> Void]>(initialState: [])

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.delegate == nil else { return }
        session.delegate = self
        session.activate()
    }

    /// Runs `done` once the iPhone's pending data has been read (straight away if there is none).
    ///
    /// The check and the registration happen under the same lock as `finishWaiting`'s check and
    /// drain, so a delivery finishing in between can't leave `done` waiting for ever.
    func whenDelivered(_ done: @escaping @Sendable () -> Void) {
        let session = WCSession.default
        let runNow = waiting.withLockUnchecked { list -> Bool in
            if session.activationState == .activated, !session.hasContentPending { return true }
            list.append(done)
            return false
        }
        if runNow { done() }
    }

    private func finishWaiting(_ session: WCSession) {
        let done = waiting.withLockUnchecked { list -> [@Sendable () -> Void] in
            guard !session.hasContentPending else { return [] }
            defer { list.removeAll() }
            return list
        }
        done.forEach { $0() }
    }

    private func receive(_ context: [String: Any]) {
        // Not a context this version understands: keep showing what it has.
        guard let received = WatchGlance.fromApplicationContext(context) else { return }
        store?.save(received)
        WidgetCenter.shared.reloadAllTimelines()
        Task { @MainActor in WatchModel.shared.update(received) }
    }

    // MARK: - Payments added on the watch

    /// Sends a payment to the iPhone. With the iPhone reachable it's saved straight away and the
    /// iPhone's answer comes back; otherwise (or if that fails) it's queued and the iPhone saves it
    /// when it next receives it, and the result is nil.
    @MainActor
    func send(_ request: WatchPaymentRequest) async -> WatchPaymentReply? {
        start()
        let session = WCSession.default
        if session.activationState == .activated, session.isReachable {
            let reply: WatchPaymentReply? = await withCheckedContinuation { continuation in
                session.sendMessage(request.message, replyHandler: { message in
                    continuation.resume(returning: WatchPaymentReply(message: message) ?? .failed)
                }, errorHandler: { _ in
                    continuation.resume(returning: nil)
                })
            }
            if let reply { return reply }
        }
        // The iPhone ignores a payment it already saved (same id), so queueing a copy is safe.
        session.transferUserInfo(request.message)
        return nil
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated, !session.receivedApplicationContext.isEmpty {
            receive(session.receivedApplicationContext)
        }
        finishWaiting(session)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
        finishWaiting(session)
    }
}
