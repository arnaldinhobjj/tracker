import Foundation

/// Keeps the last glance the iPhone sent, as JSON in the watch's App Group container, where the
/// watch app writes it and the complications read it.
///
/// The watch has its own App Group container (it doesn't share the iPhone's), so the iPhone's
/// widget snapshot file never reaches it: only the small glance sent over WatchConnectivity does.
struct WatchGlanceStore: Sendable {
    let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Nil when the App Group isn't available (unsigned simulator builds).
    init?(appGroupID: String, fileManager: FileManager = .default) {
        guard !appGroupID.isEmpty,
              let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else { return nil }
        self.init(fileURL: container.appendingPathComponent("watch-glance.json"))
    }

    /// The store for this bundle's App Group (`DLAppGroupID` in Info.plist).
    static var shared: WatchGlanceStore? {
        WatchGlanceStore(appGroupID: (Bundle.main.object(forInfoDictionaryKey: "DLAppGroupID") as? String) ?? "")
    }

    func load() -> WatchGlance? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(WatchGlance.self, from: data)
    }

    func save(_ glance: WatchGlance?) {
        guard let glance else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        guard let data = try? JSONEncoder().encode(glance) else { return }
        // Readable after first unlock, so complications can show it while the watch is locked.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
