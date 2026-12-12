import Foundation
import SharedModels

extension TrueLayerBankService {
    /// Reads the balance of every account and card of every connected bank. A bank that fails is
    /// reported in `failures` and keeps its last known balances; its reconnect state is left to the
    /// transaction sync, which reads the same consent.
    public func fetchBalances() async -> BankBalancesResult {
        var result = BankBalancesResult()
        let fetchedAt = Date()
        for connection in connectionStore.all() where !connection.needsReconnect {
            do {
                result.balances += try await balances(of: connection, fetchedAt: fetchedAt)
                result.refreshedConnectionIDs.insert(connection.id)
            } catch let error as BankError {
                result.failures.append(BankConnectionFailure(connection: connection, error: Self.named(error, connection)))
            } catch {
                result.failures.append(BankConnectionFailure(connection: connection, error: .providerError(String(describing: error))))
            }
        }
        return result
    }

    private func balances(of connection: BankConnection, fetchedAt: Date) async throws -> [AccountBalance] {
        let client = dataClient(for: connection.id)
        let accounts = try await client.accounts()
        let cards = try await client.cards()
        var balances: [AccountBalance] = []
        for account in accounts {
            if let balance = try await client.balance(accountID: account.accountId, kind: .account),
               let mapped = Self.map(balance, accountID: account.accountId, name: account.displayName, kind: .account,
                                     connection: connection, fetchedAt: fetchedAt) {
                balances.append(mapped)
            }
        }
        for card in cards {
            if let balance = try await client.balance(accountID: card.accountId, kind: .card),
               let mapped = Self.map(balance, accountID: card.accountId, name: card.displayName, kind: .card,
                                     connection: connection, fetchedAt: fetchedAt) {
                balances.append(mapped)
            }
        }
        return balances
    }

    /// A TrueLayer balance as DayLedger keeps it. Nil when the amount is not a number.
    static func map(_ dto: TLBalance, accountID: String, name: String?, kind: BalanceAccountKind,
                    connection: BankConnection, fetchedAt: Date) -> AccountBalance? {
        guard dto.current.isFinite else { return nil }
        let fallbackName = kind == .card ? "Card" : "Account"
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return AccountBalance(
            accountID: accountID,
            connectionID: connection.id,
            name: trimmed.isEmpty ? fallbackName : trimmed,
            providerName: connection.providerName,
            kind: kind,
            currency: dto.currency ?? "GBP",
            currentMinor: AccountBalance.minorUnits(fromMajor: dto.current),
            availableMinor: dto.available.flatMap { $0.isFinite ? AccountBalance.minorUnits(fromMajor: $0) : nil },
            creditLimitMinor: dto.creditLimit.flatMap { $0.isFinite ? AccountBalance.minorUnits(fromMajor: $0) : nil },
            updatedAt: dto.updateTimestamp.flatMap { TrueLayerDateParser.parse($0)?.date } ?? fetchedAt
        )
    }
}
