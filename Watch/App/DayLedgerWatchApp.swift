import SwiftUI
import WatchKit

/// DayLedger on Apple Watch: today's total, what's left to spend today and the under-budget
/// streak, as the iPhone last sent them. No bank access, network or sign-in on the watch.
@main
struct DayLedgerWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            WatchTodayView(model: WatchModel.shared)
        }
    }
}

/// Starts listening to the iPhone at launch, and handles the background wake the system gives the
/// app when the iPhone sends new figures (so complications update without opening the app).
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        WatchReceiver.shared.start()
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let connectivity = task as? WKWatchConnectivityRefreshBackgroundTask {
                WatchReceiver.shared.start()
                let pending = PendingTask(task: connectivity)
                WatchReceiver.shared.whenDelivered {
                    DispatchQueue.main.async { pending.task.setTaskCompletedWithSnapshot(false) }
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

/// A background task to complete once the iPhone's data has arrived. The system hands it over on
/// the main thread and it is completed there too.
private struct PendingTask: @unchecked Sendable {
    let task: WKWatchConnectivityRefreshBackgroundTask
}
