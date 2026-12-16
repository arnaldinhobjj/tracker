import SharedModels
import WidgetKit

struct SpendEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// Reads the snapshot the app wrote to the App Group. The widget does no networking:
/// the app refreshes the data and calls `WidgetCenter.reloadTimelines` when it changes.
struct SpendProvider: TimelineProvider {
    private var store: WidgetSnapshotStore? {
        let groupID = (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? ""
        return WidgetSnapshotStore(appGroupID: groupID)
    }

    func placeholder(in context: Context) -> SpendEntry {
        // The full placeholder, so the large size's gallery preview shows budgets and payments too.
        SpendEntry(date: Date(), snapshot: .largePlaceholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendEntry) -> Void) {
        // The large size names budgets: load the user's own categories or theirs read as Other.
        WidgetCategories.load()
        let snapshot = context.isPreview ? .largePlaceholder : store?.load()
        completion(SpendEntry(date: Date(), snapshot: snapshot?.displayedWithBudgets(at: Date())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendEntry>) -> Void) {
        WidgetCategories.load()
        let now = Date()
        let calendar = Calendar.current
        let snapshot = store?.load()
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        // Two entries: now, and an empty day at midnight so yesterday's total never lingers. When
        // midnight is the 1st, its entry also starts the new month's budgets (nothing spent, the
        // set amounts plus any rollover), without waiting for the app.
        let entries = [
            SpendEntry(date: now, snapshot: snapshot?.displayedWithBudgets(at: now)),
            SpendEntry(date: midnight, snapshot: snapshot?.displayedWithBudgets(at: midnight)),
        ]
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}
