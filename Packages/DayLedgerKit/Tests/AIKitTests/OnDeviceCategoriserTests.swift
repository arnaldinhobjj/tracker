import XCTest
@testable import AIKit
import SharedModels

final class OnDeviceCategoriserTests: XCTestCase {
    override func tearDown() {
        CustomCategories.replace(with: [])
        super.tearDown()
    }

    func testAnswerMustNameOneCategoryFromTheList() {
        let choices: [SpendCategory] = [.groceries, .shopping, .transport]
        XCTAssertEqual(OnDeviceCategoryPrompt.category(from: "Groceries", among: choices), .groceries)
        XCTAssertEqual(OnDeviceCategoryPrompt.category(from: " \"transport.\" ", among: choices), .transport)
        XCTAssertEqual(OnDeviceCategoryPrompt.category(from: "It's Shopping", among: choices), .shopping)
        XCTAssertNil(OnDeviceCategoryPrompt.category(from: "Unsure", among: choices))
        XCTAssertNil(OnDeviceCategoryPrompt.category(from: "", among: choices))
        XCTAssertNil(OnDeviceCategoryPrompt.category(from: "Groceries or Transport", among: choices))
        // Not in the list it was given.
        XCTAssertNil(OnDeviceCategoryPrompt.category(from: "Groceries", among: [.transport]))
    }

    func testPromptListsTheChoicesAndCutsLongText() {
        let prompt = OnDeviceCategoryPrompt.prompt(merchant: String(repeating: "m", count: 200),
                                                   statement: "CARD PAYMENT TESCO", choices: [.groceries, .transport])
        XCTAssertTrue(prompt.contains(SpendCategory.groceries.displayName))
        XCTAssertTrue(prompt.contains("CARD PAYMENT TESCO"))
        XCTAssertFalse(prompt.contains(String(repeating: "m", count: 81)))
    }

    func testChoicesIncludeTheUsersOwnCategories() {
        let pets = CustomCategory(name: "Pets", symbolName: "pawprint", colorHex: 0x336699)
        CustomCategories.replace(with: [pets])
        XCTAssertTrue(OnDeviceCategoriser.choices.contains(pets.category))
        XCTAssertFalse(OnDeviceCategoriser.choices.contains(.transfer))
        XCTAssertFalse(OnDeviceCategoriser.choices.contains(.income))
    }

    func testCloudSortingOffersCustomCategoriesWithinTheBackendLimits() {
        let pets = CustomCategory(name: "Pets", symbolName: "pawprint", colorHex: 0x336699)
        let long = CustomCategory(name: String(repeating: "x", count: 41), symbolName: "star", colorHex: 0x112233)
        let many = (0..<30).map { CustomCategory(name: "C\($0)", symbolName: "star", colorHex: 0x445566) }
        CustomCategories.replace(with: [pets, long] + many)
        let sortable = SpendingAnswerParser.sortableCategories
        XCTAssertLessThanOrEqual(sortable.count, SpendingAnswerParser.maxSortableCategories)
        XCTAssertTrue(sortable.contains(pets.category))
        XCTAssertFalse(sortable.contains(long.category))
        XCTAssertFalse(sortable.contains(.other))
    }
}
