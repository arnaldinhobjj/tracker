import Foundation
@testable import SharedModels
import XCTest

final class CustomCategorySyncTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suiteName = "CustomCategorySyncTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        CustomCategories.load(from: defaults)
    }

    override func tearDown() {
        // The list is shared by the whole process: leave it empty for other tests.
        CustomCategories.replace(with: [])
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func pets(_ name: String = "Pets") -> CustomCategory {
        CustomCategory(id: "custom-pets", name: name, symbolName: "pawprint", colorHex: 0x30A46C)
    }

    private func gym() -> CustomCategory {
        CustomCategory(id: "custom-gym", name: "Gym", symbolName: "dumbbell", colorHex: 0x0090FF)
    }

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    // MARK: Local changes are noted

    func testEditingTheListNotesAddsRenamesAndDeletes() {
        CustomCategories.replace(with: [pets(), gym()], at: at(0))
        var state = CustomCategories.syncState
        XCTAssertEqual(state.dirty(in: CustomCategories.all).map(\.id), ["custom-pets", "custom-gym"], "New categories are sent")

        CustomCategories.updateSyncState { $0.markSynced(["custom-pets", "custom-gym"], at: at(1)) }
        XCTAssertTrue(CustomCategories.syncState.dirty(in: CustomCategories.all).isEmpty)

        CustomCategories.replace(with: [pets("Dog"), gym()], at: at(2))
        state = CustomCategories.syncState
        XCTAssertEqual(state.dirty(in: CustomCategories.all).map(\.id), ["custom-pets"], "Only the renamed one is sent again")

        CustomCategories.replace(with: [pets("Dog")], at: at(3))
        state = CustomCategories.syncState
        XCTAssertEqual(state.deletions, ["custom-gym": at(3)], "The deletion waits to be sent")
        XCTAssertNil(state.entries["custom-gym"])
    }

    func testAddingACategoryBackCancelsItsQueuedDeletion() {
        let state = CustomCategorySyncState()
            .recording(from: [pets()], to: [], at: at(0))
            .recording(from: [], to: [pets()], at: at(1))
        XCTAssertTrue(state.deletions.isEmpty)
        XCTAssertTrue(state.isDirty("custom-pets"))
    }

    func testCategoriesMadeBeforeSyncAreSentOnce() {
        var state = CustomCategorySyncState()
        XCTAssertTrue(state.isDirty("custom-pets"), "No notes yet: never sent")
        state.markSynced(["custom-pets"], at: at(5))
        XCTAssertFalse(state.isDirty("custom-pets"))
    }

    func testAChangeDuringTheUploadStaysDirty() {
        var state = CustomCategorySyncState().recording(from: [], to: [pets()], at: at(0))
        let uploadStarted = at(1)
        state = state.recording(from: [pets()], to: [pets("Dog")], at: at(2))
        state.markSynced(["custom-pets"], at: uploadStarted)
        XCTAssertTrue(state.isDirty("custom-pets"))
    }

    func testOnlyDeletionsThatWerentMadeAgainAreCleared() {
        var state = CustomCategorySyncState(deletions: ["custom-a": at(0), "custom-b": at(1)])
        let sent = state.deletions
        state.deletions["custom-b"] = at(9)
        state.clearDeletions(sent)
        XCTAssertEqual(state.deletions, ["custom-b": at(9)])
    }

    func testResettingMakesEverythingDirty() {
        var state = CustomCategorySyncState()
        state.markSynced(["custom-pets"], at: at(0))
        state.resetSync()
        XCTAssertTrue(state.isDirty("custom-pets"))
    }

    // MARK: Changes from the account

    func testPulledCategoriesAreAddedRenamedAndDeleted() {
        var state = CustomCategorySyncState()
        state.markSynced(["custom-pets", "custom-gym"], at: at(0))
        let applied = state.applying([
            .init(id: "custom-pets", category: pets("Dog"), updatedAt: at(10)),
            .init(id: "custom-gym", category: nil, updatedAt: at(10)),
            .init(id: "custom-new", category: CustomCategory(id: "ignored", name: "  Kids  ", symbolName: "stroller", colorHex: 0xE5484D),
                  updatedAt: at(10)),
        ], to: [pets(), gym()], now: at(20))

        XCTAssertTrue(applied.changed)
        XCTAssertEqual(applied.categories.map(\.id), ["custom-pets", "custom-new"], "Renamed in place; deleted gone; new at the end")
        XCTAssertEqual(applied.categories.map(\.name), ["Dog", "Kids"], "Names are cleaned like the app's own")
        XCTAssertNil(applied.state.entries["custom-gym"])
        XCTAssertFalse(applied.state.isDirty("custom-new"), "What came from the account isn't sent back")
        XCTAssertFalse(applied.state.isDirty("custom-pets"))
    }

    func testANewerLocalEditSurvivesAnOlderRemoteVersion() {
        let state = CustomCategorySyncState().recording(from: [], to: [pets("Dog")], at: at(30))
        let applied = state.applying([.init(id: "custom-pets", category: pets("Cat"), updatedAt: at(10))], to: [pets("Dog")], now: at(40))
        XCTAssertFalse(applied.changed)
        XCTAssertEqual(applied.categories.map(\.name), ["Dog"])
        XCTAssertTrue(applied.state.isDirty("custom-pets"), "Still to be sent")

        let later = state.applying([.init(id: "custom-pets", category: pets("Cat"), updatedAt: at(31))], to: [pets("Dog")], now: at(40))
        XCTAssertEqual(later.categories.map(\.name), ["Cat"], "The later change wins")
    }

    func testAPulledCopyDoesntBringBackACategoryDeletedHere() {
        let state = CustomCategorySyncState().recording(from: [pets()], to: [], at: at(0))
        let applied = state.applying([.init(id: "custom-pets", category: pets(), updatedAt: at(-5))], to: [], now: at(1))
        XCTAssertTrue(applied.categories.isEmpty)
        XCTAssertFalse(applied.changed)
    }

    func testRowsThatArentUserCategoriesAreIgnored() {
        let applied = CustomCategorySyncState().applying([
            .init(id: "groceries", category: pets(), updatedAt: at(0)),
            .init(id: "custom-blank", category: CustomCategory(id: "custom-blank", name: "   ", symbolName: "tag", colorHex: 0), updatedAt: at(0)),
        ], to: [], now: at(1))
        XCTAssertTrue(applied.categories.isEmpty)
    }

    func testApplyingFromSyncUsesTheListWithoutNotingItToSend() {
        var state = CustomCategorySyncState()
        state.markSynced(["custom-pets"], at: at(0))
        let notified = Flag()
        let observer = NotificationCenter.default.addObserver(forName: CustomCategories.didChangeNotification, object: nil, queue: nil) { _ in
            notified.set()
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        CustomCategories.applyFromSync([pets()], state: state)

        XCTAssertTrue(notified.isSet)
        XCTAssertEqual(SpendCategory(rawValue: "custom-pets")?.displayName, "Pets")
        XCTAssertTrue(CustomCategories.syncState.dirty(in: CustomCategories.all).isEmpty)
        XCTAssertEqual(CustomCategories.decode(defaults.data(forKey: CustomCategories.storageKey)), [pets()], "Stored for the next launch")
    }

    func testTheWidgetSeesTheAppsLatestList() {
        CustomCategories.replace(with: [pets()])
        let other = UserDefaults(suiteName: "\(suiteName!).other")!
        defer { other.removePersistentDomain(forName: "\(suiteName!).other") }
        CustomCategories.loadIfNeeded(from: other)
        XCTAssertEqual(CustomCategories.all, [pets()], "Already loaded: still read from where it was loaded")

        // The app (another process) renamed it in the shared defaults.
        defaults.set(CustomCategories.encode([pets("Dog")]), forKey: CustomCategories.storageKey)
        CustomCategories.loadIfNeeded(from: other)
        XCTAssertEqual(CustomCategories.all.map(\.name), ["Dog"], "Read again on the next request")
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

final class CategoryOptionsTests: XCTestCase {
    func testMatchingPutsNamesThatStartWithTheTextFirst() {
        let names = ["Eating out", "Coffee", "Pets", "Café treats", "Groceries"]
        XCTAssertEqual(CategoryOptions.matching("caf", in: names, name: { $0 }), ["Café treats"], "Accents and case are ignored")
        XCTAssertEqual(CategoryOptions.matching("e", in: ["Pets", "Eating out"], name: { $0 }), ["Eating out", "Pets"])
        XCTAssertEqual(CategoryOptions.matching("  ", in: names, name: { $0 }), names)
        XCTAssertTrue(CategoryOptions.matching("zzz", in: names, name: { $0 }).isEmpty)
    }
}
