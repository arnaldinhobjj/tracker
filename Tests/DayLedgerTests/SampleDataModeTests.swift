import BankKit
import SharedModels
import XCTest
@testable import DayLedger

/// "Try with sample data" runs apart from real data and leaves nothing behind.
@MainActor
final class SampleDataModeTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""
    private var savedOnChange: (@MainActor () -> Void)?
    private var changes = 0

    override func setUp() async throws {
        suiteName = "sampledata.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        savedOnChange = SampleDataMode.onChange
        changes = 0
        SampleDataMode.onChange = { [weak self] in self?.changes += 1 }
    }

    override func tearDown() async throws {
        SampleDataMode.onChange = savedOnChange
        SampleDataMode.eraseSettings()
        UserDefaults.standard.removeObject(forKey: SampleDataMode.activeKey)
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    /// Building an environment registers its own rebuild hook; count again after that.
    private func makeEnvironment(now: Date = Date()) -> AppEnvironment {
        let environment = SampleDataMode.makeEnvironment(configuration: AppConfiguration.fromBundle(), now: { now })
        SampleDataMode.onChange = { [weak self] in self?.changes += 1 }
        return environment
    }

    func testOffByDefault() {
        XCTAssertFalse(SampleDataMode.isActive(defaults: defaults))
        XCTAssertFalse(SampleDataMode.leaveIfActive(defaults: defaults))
        XCTAssertEqual(changes, 0, "Leaving when it isn't on does nothing")
    }

    func testEnterAndLeaveRebuildTheAppOnceEach() {
        SampleDataMode.enter(defaults: defaults)
        XCTAssertTrue(SampleDataMode.isActive(defaults: defaults))
        XCTAssertEqual(changes, 1)

        SampleDataMode.enter(defaults: defaults)
        XCTAssertEqual(changes, 1, "Already on")

        XCTAssertTrue(SampleDataMode.leaveIfActive(defaults: defaults))
        XCTAssertFalse(SampleDataMode.isActive(defaults: defaults))
        XCTAssertEqual(changes, 2)

        SampleDataMode.leave(defaults: defaults)
        XCTAssertEqual(changes, 2, "Already off")
    }

    func testSampleDataSendsNoNotifications() {
        XCTAssertTrue(makeEnvironment().notificationScheduler is SilentNotificationScheduler,
                      "A reminder for a made-up payment would outlive the sample data")
    }

    func testEnvironmentIsFilledWithSampleDataOnly() async {
        let environment = makeEnvironment()

        let seeded = environment.transactionRepository.allStored().map(\.domain)
        XCTAssertGreaterThan(seeded.count, 150)
        XCTAssertTrue(seeded.allSatisfy(SampleData.isSample))
        XCTAssertEqual(environment.bankService.connections().map(\.providerName), ["Sample Bank"])
        XCTAssertEqual(environment.settings.categoryBudgets, SampleData.budgets)

        // A bank refresh finds the same rows again: nothing doubles up, nothing real appears.
        let outcome = await environment.transactionSync.sync()
        XCTAssertTrue(outcome.failures.isEmpty)
        XCTAssertNil(outcome.storageError)
        let afterSync = environment.transactionRepository.allStored().map(\.domain)
        XCTAssertEqual(Set(afterSync.map(\.id)), Set(seeded.map(\.id)))
        XCTAssertTrue(afterSync.allSatisfy(SampleData.isSample))
    }

    func testEnvironmentIsCutOffFromBackendWidgetAndAccount() {
        let environment = makeEnvironment()

        // The same switch that keeps UI tests off the widget's App Group store, the real
        // calendars and the backend.
        XCTAssertTrue(environment.isUITesting)
        XCTAssertNil(environment.cloudREST, "No backend, so nothing can be uploaded")
        XCTAssertFalse(environment.account.isSignedIn)
        XCTAssertFalse(environment.cloudSync.syncsAccount)
        XCTAssertFalse(environment.settings.locationLoggingEnabled)
        XCTAssertFalse(environment.settings.calendarWritingEnabled)
    }

    func testTodayShowsSampleSpending() {
        let environment = makeEnvironment()
        let today = TodayViewModel(repository: environment.transactionRepository, bank: environment.bankService,
                                   sync: environment.transactionSync)
        today.reloadFromCache()

        XCTAssertTrue(today.hasConnection)
        XCTAssertGreaterThanOrEqual(today.transactions.count, 4)
        XCTAssertGreaterThan(today.totalSpentMinor, 0)
    }

    func testSettingsChangedWhileTryingAreErasedOnLeaving() {
        SampleDataMode.enter(defaults: defaults)
        let environment = makeEnvironment()
        environment.settings.categoryBudgets = [.coffee: 1_234]
        XCTAssertNotNil(UserDefaults.standard.persistentDomain(forName: SampleDataMode.settingsSuite)?["settings.categoryBudgets"])

        SampleDataMode.leave(defaults: defaults)

        XCTAssertNil(UserDefaults.standard.persistentDomain(forName: SampleDataMode.settingsSuite)?["settings.categoryBudgets"])
    }

    func testDisconnectingTheSampleBankLeavesSampleData() async {
        let environment = makeEnvironment()
        UserDefaults.standard.set(true, forKey: SampleDataMode.activeKey)
        let model = BankConnectionViewModel(bank: environment.bankService, sync: environment.transactionSync)
        guard let connection = model.connections.first else { return XCTFail("The sample bank is connected") }

        await model.disconnect(connection)

        XCTAssertFalse(SampleDataMode.isActive())
        XCTAssertEqual(changes, 1)
    }
}
