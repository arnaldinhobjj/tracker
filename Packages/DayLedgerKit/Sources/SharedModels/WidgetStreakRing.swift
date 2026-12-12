import Foundation

extension WidgetSnapshot.Streak {
    /// How far the current run is towards the best one, from 0 to 1, for the streak widget's ring.
    /// A full ring means the run equals the record. Zero while there is no record yet.
    public var progressTowardsBest: Double {
        guard bestDays > 0 else { return 0 }
        return min(max(Double(currentDays) / Double(bestDays), 0), 1)
    }
}

extension TransactionLink {
    /// `dayledger://today`: opens the app on Today. Used by the widgets and the Control Centre control.
    public static var todayURL: URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = todayHost
        // The scheme and host are fixed, valid values, so this always makes a URL.
        return components.url ?? URL(fileURLWithPath: "/")
    }
}
