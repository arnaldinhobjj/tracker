import Foundation
import Observation
import SharedModels

/// The names the user gave merchants, for the screens. Rows and the payment page read
/// `displayName(for:)`, so a rename shows everywhere at once; search reads the same names through
/// `MerchantRenames.current`. Kept in the app's defaults, so "Delete all my data" removes them
/// (`reload()` then drops the copy in memory).
///
/// Each change is noted with its time (`MerchantRenameLog`), so cloud sync can merge the names
/// between the user's devices; widgets, the watch, exports, Spotlight and notifications show them
/// too.
@MainActor
@Observable
final class MerchantRenameStore {
    /// The running app's instance (set by `start(in:)`).
    static var current: MerchantRenameStore?

    private(set) var renames: MerchantRenames

    @ObservationIgnored private let defaults: UserDefaults
    /// After a rename here: sync it and redraw the widgets (set by `start(in:)`).
    @ObservationIgnored var onRename: () -> Void = {}

    init(defaults: UserDefaults) {
        self.defaults = defaults
        renames = MerchantRenames.read(from: defaults)
        MerchantRenames.use(renames)
    }

    /// Creates the running app's instance from the app's defaults.
    static func start(in environment: AppEnvironment) {
        let store = MerchantRenameStore(defaults: environment.defaults)
        let coordinator = environment.coordinator
        store.onRename = { coordinator.schedule([.widget, .cloud]) }
        current = store
    }

    /// The user's name for the merchant, or the bank's.
    func displayName(for merchant: String) -> String {
        renames.displayName(for: merchant)
    }

    func customName(for merchant: String) -> String? {
        renames.customName(for: merchant)
    }

    /// Renames every payment from this merchant; an empty name puts the bank's name back.
    func rename(_ merchant: String, to name: String?, now: Date = Date()) {
        var updated = renames
        updated.rename(merchant, to: name)
        guard updated != renames else { return }
        renames = updated
        updated.write(to: defaults)
        MerchantRenames.use(updated)
        var log = MerchantRenameLog.read(from: defaults)
        log.record(merchant, in: updated, at: now)
        log.write(to: defaults)
        onRename()
    }

    /// Reads the names again (after the defaults were wiped).
    func reload() {
        renames = MerchantRenames.read(from: defaults)
        MerchantRenames.use(renames)
    }

    /// The name to show for a merchant, from wherever a view is.
    static func displayName(for merchant: String) -> String {
        current?.displayName(for: merchant) ?? merchant
    }
}
