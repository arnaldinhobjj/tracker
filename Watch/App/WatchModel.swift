import Foundation
import Observation

/// The glance the watch app shows: the last one the iPhone sent, or nothing yet.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel(store: WatchGlanceStore.shared)

    private(set) var glance: WatchGlance?

    init(store: WatchGlanceStore?) {
        glance = store?.load()
    }

    func update(_ glance: WatchGlance?) {
        self.glance = glance
    }
}
