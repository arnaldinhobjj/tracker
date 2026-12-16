import Foundation

/// Settings → Backup: everything the user made or changed in DayLedger, as one JSON file they keep
/// themselves, for a new iPhone or after deleting the app, without an account. The file isn't
/// encrypted.
///
/// It holds payments (bank and manual, with the user's category, note, Count in spending and
/// split), budgets, savings goals, merchant category rules, the user's own categories and merchant
/// renames. Categories are kept as their raw text, so a backup made with categories this device
/// doesn't know yet still reads them correctly once `plan` has added them.
///
/// Restoring merges by ID and never makes duplicates (`plan(against:)`): what the device lacks is
/// added, and a payment it already has only gains the edits it has none of.
public struct LocalBackup: Codable, Equatable, Sendable {
    public static let format = "DayLedger backup"
    /// Bumped when a change means older versions of the app can't read the file.
    public static let currentVersion = 1
    /// The account manual payments belong to (the app's `ManualPayment.accountID`).
    public static let manualAccountID = "manual"

    /// A payment as the backup keeps it.
    public struct Payment: Codable, Equatable, Sendable {
        public var id: String
        public var accountID: String
        public var merchant: String
        public var rawDescription: String
        public var amountMinor: Int
        public var currency: String
        public var direction: TransactionDirection
        public var bankCategory: String
        /// The category shown (raw value).
        public var categoryRaw: String
        /// The category the user chose (raw value). Nil: automatic.
        public var userCategoryRaw: String?
        public var note: String?
        public var isExcludedFromSpending: Bool
        public var timestamp: Date
        public var hasTime: Bool
        public var isPending: Bool
        public var split: TransactionSplit?

        public init(_ transaction: BankTransaction, split: TransactionSplit? = nil) {
            id = transaction.id
            accountID = transaction.accountID
            merchant = transaction.merchant
            rawDescription = transaction.rawDescription
            amountMinor = transaction.amountMinor
            currency = transaction.currency
            direction = transaction.direction
            bankCategory = transaction.bankCategory
            categoryRaw = transaction.category.rawValue
            userCategoryRaw = transaction.userCategory?.rawValue
            note = transaction.note
            isExcludedFromSpending = transaction.isExcludedFromSpending
            timestamp = transaction.timestamp
            hasTime = transaction.hasTime
            isPending = transaction.isPending
            self.split = split?.parts.isEmpty == false ? split : nil
        }

        /// The payment, its categories read against the categories in use now (one that's
        /// unknown reads as Other).
        public var transaction: BankTransaction {
            BankTransaction(id: id, accountID: accountID, merchant: merchant, rawDescription: rawDescription,
                            amountMinor: amountMinor, currency: currency, direction: direction,
                            bankCategory: bankCategory, category: SpendCategory(rawValue: categoryRaw) ?? .other,
                            timestamp: timestamp, hasTime: hasTime, isPending: isPending,
                            userCategory: userCategoryRaw.map { SpendCategory(rawValue: $0) ?? .other },
                            note: note, isExcludedFromSpending: isExcludedFromSpending)
        }

        /// Added by hand (the app's `ManualPayment.accountID`).
        public var isManual: Bool { accountID == LocalBackup.manualAccountID }
    }

    /// "Always put this merchant in this category".
    public struct Rule: Codable, Equatable, Sendable {
        public var merchant: String
        public var categoryRaw: String

        public init(merchant: String, categoryRaw: String) {
            self.merchant = merchant
            self.categoryRaw = categoryRaw
        }

        /// "Pure Gym" and " pure  gym" are the same merchant (as the app's rules compare them).
        public var key: String {
            merchant.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    public var format: String
    public var version: Int
    public var createdAt: Date
    public var payments: [Payment]
    /// Category raw value → monthly budget in minor units.
    public var budgets: [String: Int]
    public var goals: [SavingsGoal]
    public var rules: [Rule]
    public var categories: [CustomCategory]
    /// Merchant key (`MerchantRenames.key(for:)`) → the user's name.
    public var merchantRenames: [String: String]

    public init(createdAt: Date, payments: [Payment], budgets: [String: Int], goals: [SavingsGoal],
                rules: [Rule], categories: [CustomCategory], merchantRenames: [String: String]) {
        format = Self.format
        version = Self.currentVersion
        self.createdAt = createdAt
        self.payments = payments
        self.budgets = budgets
        self.goals = goals
        self.rules = rules
        self.categories = categories
        self.merchantRenames = merchantRenames
    }

    // MARK: File

    public enum ReadError: Error, Equatable {
        /// Not a DayLedger backup (or a damaged one).
        case notABackup
        /// Made by a newer version of DayLedger.
        case newerVersion
    }

    /// A name for the file, with the day it was made: "DayLedger backup 2026-12-16.json".
    public static func fileName(at date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "DayLedger backup %04d-%02d-%02d.json", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decoded(from data: Data) throws -> LocalBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        struct Header: Decodable {
            var format: String
            var version: Int
        }
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else {
            throw ReadError.notABackup
        }
        guard header.version <= currentVersion else { throw ReadError.newerVersion }
        guard let backup = try? decoder.decode(LocalBackup.self, from: data) else { throw ReadError.notABackup }
        return backup
    }

    // MARK: What it holds

    public struct Contents: Equatable, Sendable {
        public var payments = 0
        public var manualPayments = 0
        public var budgets = 0
        public var goals = 0
        public var rules = 0
        public var categories = 0
        public var merchantRenames = 0

        public init() {}

        public var isEmpty: Bool {
            payments + budgets + goals + rules + categories + merchantRenames == 0
        }
    }

    public var contents: Contents {
        var contents = Contents()
        contents.payments = payments.count
        contents.manualPayments = payments.filter(\.isManual).count
        contents.budgets = budgets.count
        contents.goals = goals.count
        contents.rules = rules.count
        contents.categories = categories.count
        contents.merchantRenames = merchantRenames.count
        return contents
    }

    // MARK: Restoring

    /// What this device has already, by ID.
    public struct Existing: Sendable {
        public var paymentIDs: Set<String>
        public var budgetCategories: Set<String>
        public var goalIDs: Set<String>
        public var ruleKeys: Set<String>
        public var categories: [CustomCategory]
        public var renameKeys: Set<String>

        public init(paymentIDs: Set<String> = [], budgetCategories: Set<String> = [], goalIDs: Set<String> = [],
                    ruleKeys: Set<String> = [], categories: [CustomCategory] = [], renameKeys: Set<String> = []) {
            self.paymentIDs = paymentIDs
            self.budgetCategories = budgetCategories
            self.goalIDs = goalIDs
            self.ruleKeys = ruleKeys
            self.categories = categories
            self.renameKeys = renameKeys
        }
    }

    /// What a restore adds. Apply `categories` first, so the payments, budgets and rules that use
    /// them read them.
    public struct Plan: Equatable, Sendable {
        /// Payments the device doesn't have.
        public var newPayments: [Payment] = []
        /// Payments it has: the user's edits in the backup, for any the device's copy has none of.
        public var paymentsWithEdits: [Payment] = []
        public var budgets: [String: Int] = [:]
        public var goals: [SavingsGoal] = []
        public var rules: [Rule] = []
        /// The device's categories followed by the backup's new ones (up to the maximum).
        public var categories: [CustomCategory] = []
        public var addsCategories = false
        public var merchantRenames: [String: String] = [:]

        public var isEmpty: Bool {
            newPayments.isEmpty && paymentsWithEdits.isEmpty && budgets.isEmpty && goals.isEmpty
                && rules.isEmpty && !addsCategories && merchantRenames.isEmpty
        }
    }

    public func plan(against existing: Existing) -> Plan {
        var plan = Plan()
        for payment in payments {
            if existing.paymentIDs.contains(payment.id) {
                if payment.hasUserEdits { plan.paymentsWithEdits.append(payment) }
            } else {
                plan.newPayments.append(payment)
            }
        }
        plan.budgets = budgets.filter { !existing.budgetCategories.contains($0.key) && $0.value > 0 }
        plan.goals = goals.filter { !existing.goalIDs.contains($0.id) }
        var ruleKeys = existing.ruleKeys
        for rule in rules where !rule.key.isEmpty && !ruleKeys.contains(rule.key) {
            ruleKeys.insert(rule.key)
            plan.rules.append(rule)
        }
        var categories = existing.categories
        for category in self.categories where !categories.contains(where: { $0.id == category.id })
            && categories.count < CustomCategories.maximumCount {
            categories.append(category)
            plan.addsCategories = true
        }
        plan.categories = categories
        plan.merchantRenames = merchantRenames.filter { !existing.renameKeys.contains($0.key) }
        return plan
    }
}

public extension LocalBackup.Payment {
    /// The user changed something on it: a category, a note, Count in spending or a split.
    var hasUserEdits: Bool {
        userCategoryRaw != nil || !(note ?? "").isEmpty || isExcludedFromSpending || split != nil
    }
}
