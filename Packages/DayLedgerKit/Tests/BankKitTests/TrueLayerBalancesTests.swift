import XCTest
@testable import BankKit
import Networking
import SecureStore
import SharedModels

final class TrueLayerBalancesTests: XCTestCase {
    let configuration = TrueLayerConfiguration(clientID: "sandbox-dayledger-123")

    private func makeService(_ http: StubHTTPClient, connections: [BankConnection]) throws -> TrueLayerBankService {
        let secure = InMemorySecureStore()
        let store = BankConnectionStore(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)
        for connection in connections {
            store.upsert(connection)
            try secure.setValue(OAuthTokens(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture),
                                for: SecureStoreKey.trueLayerTokens(connectionID: connection.id))
        }
        return TrueLayerBankService(
            configuration: configuration,
            exchanger: DirectTrueLayerTokenExchanger(configuration: configuration, clientSecret: "s", http: http),
            secureStore: secure, connectionStore: store, http: http)
    }

    func testReadsAccountAndCardBalances() async throws {
        let http = StubHTTPClient()
        http.on("/data/v1/accounts", body: #"{"results":[{"account_id":"acc1","display_name":"Current"},{"account_id":"acc2","display_name":"  "}]}"#)
        http.on("/data/v1/cards", body: #"{"results":[{"account_id":"card1","display_name":"Visa","card_type":"CREDIT"}]}"#)
        http.on("/accounts/acc1/balance", body: #"{"results":[{"currency":"GBP","available":1200.5,"current":1150.25,"overdraft":500,"update_timestamp":"2024-03-06T09:14:00Z"}]}"#)
        http.on("/accounts/acc2/balance", body: #"{"results":[{"currency":"GBP","current":-20.1}]}"#)
        http.on("/cards/card1/balance", body: #"{"results":[{"currency":"GBP","available":2687.6,"current":312.4,"credit_limit":3000,"update_timestamp":"2024-03-06T09:14:00Z"}]}"#)
        let service = try makeService(http, connections: [BankConnection(id: "c1", providerName: "Monzo", connectedAt: Date())])

        let result = await service.fetchBalances()
        XCTAssertTrue(result.failures.isEmpty, "\(result.failures)")
        XCTAssertEqual(result.refreshedConnectionIDs, ["c1"])
        let byID = Dictionary(uniqueKeysWithValues: result.balances.map { ($0.accountID, $0) })
        XCTAssertEqual(byID["acc1"]?.currentMinor, 115_025)
        XCTAssertEqual(byID["acc1"]?.availableMinor, 120_050)
        XCTAssertEqual(byID["acc1"]?.name, "Current")
        XCTAssertEqual(byID["acc1"]?.providerName, "Monzo")
        XCTAssertEqual(byID["acc1"]?.updatedAt, try XCTUnwrap(TrueLayerDateParser.parse("2024-03-06T09:14:00Z")).date)
        // Overdrawn, and unnamed.
        XCTAssertEqual(byID["acc2"]?.currentMinor, -2_010)
        XCTAssertEqual(byID["acc2"]?.netMinor, -2_010)
        XCTAssertEqual(byID["acc2"]?.name, "Account")
        // A card's current balance is what is owed: it counts against the total.
        XCTAssertEqual(byID["card1"]?.kind, .card)
        XCTAssertEqual(byID["card1"]?.currentMinor, 31_240)
        XCTAssertEqual(byID["card1"]?.netMinor, -31_240)
        XCTAssertEqual(byID["card1"]?.creditLimitMinor, 300_000)
    }

    func testBanksWithoutCardsOrBalancesReportWhatTheyHave() async throws {
        let http = StubHTTPClient()
        http.on("/data/v1/accounts", body: #"{"results":[{"account_id":"acc1","display_name":"Current"}]}"#)
        http.on("/data/v1/cards", status: 501, body: #"{"error":"endpoint_not_supported"}"#)
        http.on("/accounts/acc1/balance", status: 501, body: #"{"error":"endpoint_not_supported"}"#)
        let service = try makeService(http, connections: [BankConnection(id: "c1", providerName: "Monzo", connectedAt: Date())])

        let result = await service.fetchBalances()
        XCTAssertTrue(result.failures.isEmpty, "\(result.failures)")
        XCTAssertEqual(result.refreshedConnectionIDs, ["c1"])
        XCTAssertTrue(result.balances.isEmpty)
    }

    func testAFailingBankKeepsItsBalancesAndSkipsBanksToReconnect() async throws {
        let http = StubHTTPClient()
        http.on("/data/v1/accounts", status: 500, body: #"{"error":"provider_error"}"#)
        let service = try makeService(http, connections: [
            BankConnection(id: "c1", providerName: "Monzo", connectedAt: Date()),
            BankConnection(id: "c2", providerName: "Barclays", connectedAt: Date(), needsReconnect: true),
        ])

        let result = await service.fetchBalances()
        XCTAssertTrue(result.refreshedConnectionIDs.isEmpty)
        XCTAssertEqual(result.failures.map(\.connection.id), ["c1"])
        // The bank waiting to be reconnected isn't asked at all.
        XCTAssertEqual(http.requests.count, 1)
    }

    func testMockBanksReportBalances() async {
        let mock = MockBankService(connected: true)
        let mockResult = await mock.fetchBalances()
        XCTAssertEqual(mockResult.balances.map(\.accountID), ["mock-current"])
        XCTAssertEqual(mockResult.refreshedConnectionIDs, ["mock"])

        let sample = MockBankService.sampleData()
        let sampleResult = await sample.fetchBalances()
        XCTAssertEqual(sampleResult.balances.reduce(0) { $0 + $1.netMinor }, 184_217 + 425_000 - 31_240)

        let disconnected = MockBankService(connected: false)
        let none = await disconnected.fetchBalances()
        XCTAssertTrue(none.balances.isEmpty)
        XCTAssertTrue(none.refreshedConnectionIDs.isEmpty)
    }
}
