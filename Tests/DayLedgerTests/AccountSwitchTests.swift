import BankKit
import SecureStore
import SharedModels
import XCTest
@testable import DayLedger

/// A different person signing in on the same iPhone must not inherit the previous account's data.
@MainActor
final class AccountSwitchTests: XCTestCase {
    private func makeEnvironment() -> AppEnvironment {
        AppEnvironment(
            configuration: AppConfiguration.fromBundle(),
            modelContainer: PersistenceController.makeContainer(appGroupID: "", inMemory: true),
            defaults: UserDefaults(suiteName: "accountswitch.\(UUID().uuidString)")!,
            secureStore: InMemorySecureStore(),
            bankService: MockBankService(connected: true),
            isUITesting: true
        )
    }

    private func seed(_ environment: AppEnvironment) throws {
        let transactions = MockBankService.sampleTransactions(for: Date())
        try environment.transactionRepository.apply(transactions, refreshedAccountIDs: ["mock-current"])
        try environment.secureStore.set("bank-token", for: SecureStoreKey.trueLayerTokens(connectionID: "mock"))
        try environment.secureStore.set("ai-key", for: SecureStoreKey.aiAPIKey(provider: "anthropic"))
        try environment.secureStore.set("new-session", for: SecureStoreKey.supabaseSession)
    }

    func testFirstAccountOnDeviceKeepsData() async throws {
        let environment = makeEnvironment()
        try seed(environment)

        let wiped = await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: UUID())

        XCTAssertFalse(wiped)
        XCTAssertFalse(environment.transactionRepository.allStored().isEmpty)
        XCTAssertEqual(try environment.secureStore.string(for: SecureStoreKey.aiAPIKey(provider: "anthropic")), "ai-key")
    }

    func testSameAccountAgainKeepsData() async throws {
        let environment = makeEnvironment()
        let user = UUID()
        await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: user)
        try seed(environment)

        let wiped = await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: user)

        XCTAssertFalse(wiped)
        XCTAssertFalse(environment.transactionRepository.allStored().isEmpty)
    }

    func testDifferentAccountWipesPreviousDataButKeepsNewSession() async throws {
        let environment = makeEnvironment()
        await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: UUID())
        try seed(environment)
        try environment.cloudSync.goals.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000))
        try environment.cloudSync.goals.delete(id: "g1")
        try environment.cloudSync.goals.save(SavingsGoal(id: "g2", name: "Car", targetMinor: 900_000))
        environment.defaults.set(true, forKey: "some.preference")
        let newUser = UUID()

        let wiped = await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: newUser)

        XCTAssertTrue(wiped)
        XCTAssertTrue(environment.transactionRepository.allStored().isEmpty)
        XCTAssertTrue(environment.cloudSync.goals.goals().isEmpty, "The previous person's goals are not left for the new account")
        XCTAssertTrue(environment.cloudSync.pendingGoalDeletions().isEmpty, "Nor are their queued goal deletions")
        XCTAssertNil(try environment.secureStore.string(for: SecureStoreKey.trueLayerTokens(connectionID: "mock")))
        XCTAssertNil(try environment.secureStore.string(for: SecureStoreKey.aiAPIKey(provider: "anthropic")))
        XCTAssertEqual(try environment.secureStore.string(for: SecureStoreKey.supabaseSession), "new-session")
        XCTAssertNil(environment.defaults.object(forKey: "some.preference"))
        XCTAssertEqual(environment.defaults.string(forKey: DataEraser.lastAccountKey), newUser.uuidString)
    }

    func testDifferentAccountForgetsThePreviousPersonsCategoriesStraightAway() async throws {
        let environment = makeEnvironment()
        defer { CustomCategories.replace(with: []) }
        await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: UUID())
        let mine = try XCTUnwrap(CustomCategories.adding(name: "Climbing", symbolName: "figure.climbing",
                                                         colorHex: 0x3366CC, to: []))
        CustomCategories.replace(with: mine)
        XCTAssertEqual(CustomCategories.all.count, 1)

        let wiped = await DataEraser(environment: environment).wipeIfDifferentAccount(newUserID: UUID())

        XCTAssertTrue(wiped)
        XCTAssertTrue(CustomCategories.all.isEmpty, "Not left in memory until the next launch")
    }
}
