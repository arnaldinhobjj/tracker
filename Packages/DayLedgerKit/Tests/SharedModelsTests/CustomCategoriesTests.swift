import Foundation
@testable import SharedModels
import XCTest

final class CustomCategoriesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "CustomCategoriesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        CustomCategories.load(from: defaults)
    }

    override func tearDown() {
        // The list is shared by the whole process: leave it empty for other tests.
        CustomCategories.replace(with: [])
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func pets() -> CustomCategory {
        CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)
    }

    // MARK: Built-in categories keep working

    func testBuiltInCategoriesReadAndWriteTheSameRawValuesAsBefore() throws {
        XCTAssertEqual(SpendCategory.allCases.count, 16)
        XCTAssertEqual(SpendCategory.allCases.first, .groceries)
        XCTAssertEqual(SpendCategory.allCases.last, .other)
        XCTAssertEqual(SpendCategory(rawValue: "eatingOut"), .eatingOut)
        XCTAssertEqual(SpendCategory.eatingOut.displayName, "Eating out")
        XCTAssertEqual(SpendCategory.health.symbolName, "heart")
        XCTAssertNil(SpendCategory.health.colorHex)
        XCTAssertNil(SpendCategory(rawValue: "somethingNew"))

        let data = try JSONEncoder().encode([SpendCategory.coffee, .home])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"["coffee","home"]"#)
        XCTAssertEqual(try JSONDecoder().decode([SpendCategory].self, from: data), [.coffee, .home])
        // Like the enum this used to be, an unknown built-in value can't be read.
        XCTAssertThrowsError(try JSONDecoder().decode([SpendCategory].self, from: Data(#"["somethingNew"]"#.utf8)))
    }

    func testInPersonCategoriesAreUnchanged() {
        let inPerson = SpendCategory.builtIn.filter(\.isTypicallyInPerson)
        XCTAssertEqual(inPerson, [.groceries, .eatingOut, .coffee, .shopping, .health, .cash])
        CustomCategories.replace(with: [pets()])
        XCTAssertFalse(pets().category.isTypicallyInPerson)
    }

    // MARK: The user's own categories

    func testACustomCategoryIsListedBeforeCashAndCanBeBudgeted() {
        CustomCategories.replace(with: [pets()])
        let all = SpendCategory.allCases
        XCTAssertEqual(all.count, 17)
        XCTAssertEqual(all[all.firstIndex(of: .cash)! - 1], pets().category)
        XCTAssertTrue(BudgetCalculator.budgetableCategories.contains(pets().category))

        let category = SpendCategory(rawValue: "custom-pets")
        XCTAssertEqual(category, pets().category)
        XCTAssertEqual(category?.displayName, "Pets")
        XCTAssertEqual(category?.symbolName, "pawprint")
        XCTAssertEqual(category?.colorHex, 0x30A46C)
        XCTAssertEqual(category?.isCustom, true)
    }

    func testDeletingACategoryMovesItsPaymentsToOtherAndDropsItsBudget() throws {
        CustomCategories.replace(with: [pets()])
        let stored = BudgetCalculator.encode([pets().category: 5_000, .other: 2_000])
        XCTAssertEqual(stored["custom-pets"], 5_000)

        CustomCategories.replace(with: CustomCategories.deleting("custom-pets", from: CustomCategories.all))
        XCTAssertEqual(SpendCategory(rawValue: "custom-pets"), .other)
        XCTAssertEqual(try JSONDecoder().decode(SpendCategory.self, from: Data(#""custom-pets""#.utf8)), .other)
        XCTAssertEqual(SpendCategory.allCases.count, 16)
        // The budget goes; Other's own budget is untouched.
        XCTAssertEqual(BudgetCalculator.decode(stored), [.other: 2_000])
        // A payment still holding the old value shows as Other.
        XCTAssertEqual(SpendCategory(customID: "custom-pets").displayName, "Other")
        XCTAssertEqual(SpendCategory(customID: "custom-pets").symbolName, SpendCategory.other.symbolName)
    }

    func testRenamingKeepsTheSameRawValue() throws {
        let start = [pets()]
        let renamed = try XCTUnwrap(CustomCategories.updating("custom-pets", name: "  Dog  stuff ", symbolName: "gift",
                                                              colorHex: 0xE5484D, in: start))
        XCTAssertEqual(renamed, [CustomCategory(id: "custom-pets", name: "Dog stuff", symbolName: "gift", colorHex: 0xE5484D)])
        // A category can keep its own name (in another case).
        XCTAssertNotNil(CustomCategories.updating("custom-pets", name: "PETS", symbolName: "gift", colorHex: 0, in: start))
        XCTAssertNil(CustomCategories.updating("custom-missing", name: "Cats", symbolName: "gift", colorHex: 0, in: start))
    }

    func testNamesMustBeNewAndNotEmpty() {
        let start = [pets()]
        XCTAssertEqual(CustomCategories.problem(with: "   ", among: start), .empty)
        XCTAssertEqual(CustomCategories.problem(with: "pets", among: start), .taken)
        XCTAssertEqual(CustomCategories.problem(with: "groceries", among: start), .taken)
        XCTAssertEqual(CustomCategories.problem(with: "Health & Fitness", among: start), .taken)
        XCTAssertNil(CustomCategories.problem(with: "Kids", among: start))
        XCTAssertNil(CustomCategories.adding(name: "Other", symbolName: "tag", colorHex: 0, to: start))

        let added = CustomCategories.adding(name: "Kids", symbolName: "stroller", colorHex: 0x0090FF, to: start, id: "custom-kids")
        XCTAssertEqual(added?.map(\.name), ["Pets", "Kids"])
        XCTAssertEqual(CustomCategories.cleanName(String(repeating: "a", count: 40)).count, CustomCategories.maximumNameLength)
    }

    func testThereIsALimitOnHowManyCanBeMade() {
        let full = (0..<CustomCategories.maximumCount).map {
            CustomCategory(id: "custom-\($0)", name: "Category \($0)", symbolName: "tag", colorHex: 0)
        }
        XCTAssertNil(CustomCategories.adding(name: "One more", symbolName: "tag", colorHex: 0, to: full))
    }

    func testNewIDsAreCustomRawValues() {
        let id = CustomCategories.newID()
        XCTAssertTrue(CustomCategories.isCustomRawValue(id))
        XCTAssertNotEqual(id, CustomCategories.newID())
        XCTAssertFalse(CustomCategories.isCustomRawValue("groceries"))
    }

    func testSuggestedColourIsTheFirstUnused() {
        XCTAssertEqual(CustomCategories.suggestedColor(among: []), CustomCategories.colorChoices[0])
        let used = [CustomCategory(id: "custom-a", name: "A", symbolName: "tag", colorHex: CustomCategories.colorChoices[0])]
        XCTAssertEqual(CustomCategories.suggestedColor(among: used), CustomCategories.colorChoices[1])
    }

    // MARK: Storage

    func testTheListIsKeptInTheDefaultsItWasLoadedFrom() {
        CustomCategories.replace(with: [pets()])
        XCTAssertNotNil(defaults.data(forKey: CustomCategories.storageKey))

        CustomCategories.replace(with: [])
        XCTAssertEqual(CustomCategories.all, [])
        defaults.set(CustomCategories.encode([pets()]), forKey: CustomCategories.storageKey)
        CustomCategories.load(from: defaults)
        XCTAssertEqual(CustomCategories.all, [pets()])

        // Emptied from outside (Delete all data): reloading picks that up.
        defaults.removeObject(forKey: CustomCategories.storageKey)
        XCTAssertEqual(CustomCategories.reloaded(), [])
    }

    func testEntriesThatCantBeReadAreDropped() {
        let json = #"[{"id":"custom-a","name":"A","symbolName":"tag","colorHex":1},{"id":"custom-b"},"#
            + #"{"id":"groceries","name":"G","symbolName":"tag","colorHex":1},{"id":"custom-a","name":"Again","symbolName":"tag","colorHex":1}]"#
        XCTAssertEqual(CustomCategories.decode(Data(json.utf8)).map(\.id), ["custom-a"])
        XCTAssertEqual(CustomCategories.decode(Data("nonsense".utf8)), [])
        XCTAssertEqual(CustomCategories.decode(nil), [])
    }
}
