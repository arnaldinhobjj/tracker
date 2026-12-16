import Foundation

// Wire formats for TrueLayer's Data API v1. Decoded with `.convertFromSnakeCase`.

struct TLResults<T: Decodable>: Decodable {
    let results: [T]
}

struct TLAccount: Decodable, Sendable {
    let accountId: String
    let displayName: String?
    let currency: String?
    let accountType: String?
}

struct TLCard: Decodable, Sendable {
    let accountId: String
    let displayName: String?
    let currency: String?
    let cardType: String?
}

/// `GET /accounts/{id}/balance` and `GET /cards/{id}/balance`. For a card, `current` is what is
/// owed on it.
struct TLBalance: Decodable, Sendable {
    let currency: String?
    let available: Double?
    let current: Double
    let overdraft: Double?
    let creditLimit: Double?
    let updateTimestamp: String?
}

struct TLMe: Decodable, Sendable {
    struct Provider: Decodable, Sendable {
        let displayName: String?
        let providerId: String?
    }
    let provider: Provider?
    /// When the user's consent runs out ("consent_expires_at"), as TrueLayer reports it. Banks
    /// differ, so this replaces the 90-day estimate when present.
    let consentExpiresAt: String?

    /// `consentExpiresAt` as a date, with or without fractional seconds. Nil when missing or unreadable.
    var consentExpiryDate: Date? {
        guard let consentExpiresAt else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: consentExpiresAt) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: consentExpiresAt)
    }
}

struct TLTransaction: Decodable, Sendable {
    let transactionId: String?
    let timestamp: String
    let description: String
    let transactionType: String?
    let transactionCategory: String?
    let transactionClassification: [String]?
    let merchantName: String?
    let amount: Double
    let currency: String?
    let normalisedProviderTransactionId: String?
    let providerTransactionId: String?
}

extension JSONDecoder {
    static var trueLayer: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
