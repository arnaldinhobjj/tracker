import XCTest
@testable import BankKit
import SharedModels

final class CategorisationAndSpendingTests: XCTestCase {
    func testMerchantBeatsGenericClassification() {
        let category = TransactionCategoriser.categorise(bankCategory: "PURCHASE", classification: ["Food & Dining"], merchant: "Costa Coffee", direction: .debit)
        XCTAssertEqual(category, .coffee)
    }

    func testClassificationUsedForUnknownMerchant() {
        let category = TransactionCategoriser.categorise(bankCategory: "PURCHASE", classification: ["Shopping", "Groceries"], merchant: "Joe's Corner Shop", direction: .debit)
        XCTAssertEqual(category, .groceries)
    }

    func testTransfersAndCash() {
        XCTAssertEqual(TransactionCategoriser.categorise(bankCategory: "TRANSFER", classification: [], merchant: "J Smith", direction: .debit), .transfer)
        XCTAssertEqual(TransactionCategoriser.categorise(bankCategory: "ATM", classification: [], merchant: "Link ATM", direction: .debit), .cash)
        XCTAssertEqual(TransactionCategoriser.categorise(bankCategory: "DIRECT_DEBIT", classification: [], merchant: "Unknown Ltd", direction: .debit), .bills)
    }

    func testSubscriptionsCarAndHome() {
        func sort(_ merchant: String, _ bank: String = "PURCHASE", _ classification: [String] = []) -> SpendCategory {
            TransactionCategoriser.categorise(bankCategory: bank, classification: classification, merchant: merchant, direction: .debit)
        }
        XCTAssertEqual(sort("NETFLIX.COM"), .subscriptions)
        XCTAssertEqual(sort("Spotify UK"), .subscriptions)
        XCTAssertEqual(sort("Amazon Prime*AB12"), .subscriptions, "Before Amazon (shopping)")
        XCTAssertEqual(sort("Amazon.co.uk"), .shopping)
        XCTAssertEqual(sort("APPLE.COM/BILL"), .subscriptions)
        XCTAssertEqual(sort("Shell Kings Cross"), .car)
        XCTAssertEqual(sort("TESCO PFS 1234"), .car, "Tesco's petrol station, before Tesco (groceries)")
        XCTAssertEqual(sort("Tesco Stores"), .groceries)
        XCTAssertEqual(sort("RingGo Parking"), .car)
        XCTAssertEqual(sort("Kwik Fit"), .car)
        XCTAssertEqual(sort("Unknown Garage", "PURCHASE", ["Auto & Transport", "Gas & Fuel"]), .car)
        XCTAssertEqual(sort("TfL Travel Charge"), .transport)
        XCTAssertEqual(sort("Octopus Energy", "DIRECT_DEBIT"), .home)
        XCTAssertEqual(sort("Camden Council Tax", "DIRECT_DEBIT"), .home)
        XCTAssertEqual(sort("B&Q"), .home)
        XCTAssertEqual(sort("IKEA"), .home)
        XCTAssertEqual(sort("Lettings Ltd", "STANDING_ORDER", ["Home", "Rent"]), .home)
        XCTAssertNotEqual(sort("Novotel London"), .home, "\"ovo\" is in the name, but it isn't an energy supplier")
        XCTAssertEqual(sort("Vodafone", "DIRECT_DEBIT"), .bills, "Phone and internet stay in Bills")
        XCTAssertEqual(sort("Odeon"), .entertainment)
    }

    func testOnlyAutomaticCategoriesMoveIntoTheNewOnes() {
        func tx(_ merchant: String, _ category: SpendCategory, user: SpendCategory? = nil, bank: String = "PURCHASE") -> BankTransaction {
            BankTransaction(id: merchant, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: 1_000,
                            direction: .debit, bankCategory: bank, category: user ?? category, timestamp: Date(), hasTime: true,
                            isPending: false, userCategory: user)
        }
        XCTAssertEqual(TransactionCategoriser.newerCategory(for: tx("Netflix", .entertainment)), .subscriptions)
        XCTAssertEqual(TransactionCategoriser.newerCategory(for: tx("Shell", .transport)), .car)
        XCTAssertEqual(TransactionCategoriser.newerCategory(for: tx("British Gas", .bills, bank: "DIRECT_DEBIT")), .home)
        XCTAssertNil(TransactionCategoriser.newerCategory(for: tx("Netflix", .entertainment, user: .entertainment)), "The user's choice")
        XCTAssertNil(TransactionCategoriser.newerCategory(for: tx("Dishoom", .eatingOut)), "Not a new category: left alone")
        XCTAssertNil(TransactionCategoriser.newerCategory(for: tx("Netflix", .subscriptions)), "Already there")
    }

    func testOlderVersionsReadNewCategoriesAsOther() {
        XCTAssertEqual(SpendCategory(rawValue: "subscriptions"), .subscriptions)
        XCTAssertEqual(SpendCategory.home.displayName, "Home")
        XCTAssertTrue(SpendCategory.addedInVersion2.isSubset(of: Set(SpendCategory.allCases)))
    }

    func testRefundKeepsPurchaseCategory() {
        XCTAssertEqual(TransactionCategoriser.categorise(bankCategory: "PURCHASE", classification: [], merchant: "Amazon", direction: .credit), .shopping)
    }

    func testNetSpendSubtractsRefundsAndIgnoresTransfersAndIncome() {
        let day = londonDate(2024, 3, 6, 12)
        func tx(_ pence: Int, _ direction: TransactionDirection, _ bank: String, _ category: SpendCategory, hour: Int = 10, dayOffset: Int = 0) -> BankTransaction {
            BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "m", rawDescription: "m", amountMinor: pence,
                            direction: direction, bankCategory: bank, category: category,
                            timestamp: londonDate(2024, 3, 6 + dayOffset, hour), hasTime: true, isPending: false)
        }
        let transactions = [
            tx(340, .debit, "PURCHASE", .coffee),
            tx(1_000, .debit, "PURCHASE", .shopping),
            tx(250, .credit, "PURCHASE", .shopping),       // refund
            tx(50_000, .debit, "TRANSFER", .transfer),     // to savings
            tx(200_000, .credit, "CREDIT", .income),       // salary
            tx(999, .debit, "PURCHASE", .other, dayOffset: -1), // yesterday
        ]
        XCTAssertEqual(SpendingCalculator.netSpendMinor(transactions, on: day, calendar: .london), 1_090)
    }

    func testMoneyConversionAvoidsFloatingPointErrors() {
        XCTAssertEqual(MoneyFormatting.minorUnits(fromMajor: -3.4), 340)
        XCTAssertEqual(MoneyFormatting.minorUnits(fromMajor: 0.1 + 0.2), 30)
        XCTAssertEqual(MoneyFormatting.minorUnits(fromMajor: 1234.56), 123_456)
        XCTAssertEqual(MoneyFormatting.string(minorUnits: 340), "£3.40")
    }

    func testMerchantNormaliser() {
        XCTAssertEqual(MerchantNameNormaliser.displayName(from: "SQ *JOE'S COFFEE 1234 LONDON GB"), "Joe's Coffee")
        XCTAssertEqual(MerchantNameNormaliser.displayName(from: "TESCO STORES 3412 ON 12 MAR"), "Tesco Stores")
        XCTAssertGreaterThanOrEqual(MerchantNameNormaliser.similarity("COSTA COFFEE 4312", "Costa Coffee"), 0.99)
        XCTAssertGreaterThanOrEqual(MerchantNameNormaliser.similarity("SAINSBURYS S/MKTS", "Sainsbury's Local"), 0.5)
        XCTAssertEqual(MerchantNameNormaliser.similarity("Pret A Manger", "Costa Coffee"), 0)
    }
}
