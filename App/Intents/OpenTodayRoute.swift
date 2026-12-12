import Foundation
import SharedModels

/// The app's half of `OpenTodayIntent` (Widget/OpenTodayIntent.swift, compiled into the app too):
/// goes to Today the same way the widgets' `dayledger://today` link does.
@MainActor
enum OpenTodayRoute {
    static func open() {
        NotificationRouter.shared.handle(url: TransactionLink.todayURL)
    }
}
