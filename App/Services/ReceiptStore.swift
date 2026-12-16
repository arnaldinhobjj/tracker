import Foundation
import Observation
import SharedModels
import UIKit

/// Receipt photos for payments: one per payment, a compressed JPEG in Application Support on this
/// iPhone. Never synced and left out of iCloud and computer backups. A receipt goes when its payment
/// does (checked at launch and after each bank sync) and with "Delete all my data". Sample data keeps
/// its receipts in a temporary folder that's emptied at launch.
@MainActor
@Observable
final class ReceiptStore {
    /// The running app's instance (set by `start(in:)`).
    static var current: ReceiptStore?

    /// The longest side of a saved photo, in pixels, and its JPEG quality.
    nonisolated static let maxPixelSize: CGFloat = 2_000
    nonisolated static let jpegQuality: CGFloat = 0.6

    /// Bumped on every change so views showing a receipt redraw.
    private(set) var revision = 0

    @ObservationIgnored let directory: URL
    @ObservationIgnored private let fileManager = FileManager.default

    init(directory: URL) {
        self.directory = directory
    }

    /// Creates the running app's instance and has it drop receipts of payments that no longer exist,
    /// now and after every bank sync (keeping whatever else listens).
    static func start(in environment: AppEnvironment) {
        let directory: URL
        if environment.isUITesting {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("UITestReceipts", isDirectory: true)
            try? FileManager.default.removeItem(at: directory)
        } else {
            directory = URL.applicationSupportDirectory.appendingPathComponent("Receipts", isDirectory: true)
        }
        let store = ReceiptStore(directory: directory)
        current = store
        let repository = environment.transactionRepository
        store.removeOrphans { repository.transaction(id: $0) != nil }
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [store] in
            synced?()
            store.removeOrphans { repository.transaction(id: $0) != nil }
        }
    }

    // MARK: Reading

    func hasReceipt(for transactionID: String) -> Bool {
        _ = revision
        return fileManager.fileExists(atPath: fileURL(for: transactionID).path)
    }

    func image(for transactionID: String) -> UIImage? {
        _ = revision
        return UIImage(contentsOfFile: fileURL(for: transactionID).path)
    }

    /// The payments that have a receipt.
    var transactionIDs: [String] {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap(Self.transactionID(fromFileName:))
    }

    // MARK: Changing

    /// Saves `image` as the payment's receipt, replacing any it had.
    func save(_ image: UIImage, for transactionID: String) throws {
        guard let data = Self.jpegData(for: image) else { throw CocoaError(.fileWriteUnknown) }
        try save(data, for: transactionID)
    }

    func save(_ jpeg: Data, for transactionID: String) throws {
        try prepareDirectory()
        try jpeg.write(to: fileURL(for: transactionID), options: [.atomic, .completeFileProtection])
        revision += 1
    }

    func delete(for transactionID: String) {
        try? fileManager.removeItem(at: fileURL(for: transactionID))
        revision += 1
    }

    /// Every receipt ("Delete all my data", or a different account signing in).
    func deleteAll() {
        try? fileManager.removeItem(at: directory)
        revision += 1
    }

    /// Deletes the receipts of payments for which `exists` is false.
    func removeOrphans(exists: (String) -> Bool) {
        var removed = false
        for id in transactionIDs where !exists(id) {
            try? fileManager.removeItem(at: fileURL(for: id))
            removed = true
        }
        if removed { revision += 1 }
    }

    // MARK: Files

    /// The folder is created on the first save, left out of backups.
    private func prepareDirectory() throws {
        guard !fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    private func fileURL(for transactionID: String) -> URL {
        directory.appendingPathComponent(Self.fileName(for: transactionID))
    }

    /// Bank ids can hold any character, so the name is the id in URL-safe base64.
    nonisolated static func fileName(for transactionID: String) -> String {
        let encoded = Data(transactionID.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return encoded + ".jpg"
    }

    nonisolated static func transactionID(fromFileName name: String) -> String? {
        guard name.hasSuffix(".jpg") else { return nil }
        var encoded = String(name.dropLast(4))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while encoded.count % 4 != 0 { encoded += "=" }
        guard let data = Data(base64Encoded: encoded) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The photo scaled so its longest side is at most `maxPixelSize`, as a JPEG.
    nonisolated static func jpegData(for image: UIImage) -> Data? {
        let size = image.size
        let longest = max(size.width * image.scale, size.height * image.scale)
        guard longest > 0 else { return nil }
        let factor = min(1, maxPixelSize / longest)
        let target = CGSize(width: (size.width * image.scale * factor).rounded(),
                            height: (size.height * image.scale * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return scaled.jpegData(compressionQuality: jpegQuality)
    }
}
