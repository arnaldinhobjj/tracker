import XCTest
@testable import AIKit

final class OnDeviceSummaryTests: XCTestCase {
    private func summary() -> SpendingSummary {
        SpendingSummary(today: "2024-03-06", currency: "GBP", months: [
            .init(month: "2024-01", isPartial: false, totalGBP: 300, categories: [.init(category: "Groceries", amountGBP: 300)]),
            .init(month: "2024-02", isPartial: false, totalGBP: 250, categories: [.init(category: "Eating out", amountGBP: 250)]),
            .init(month: "2024-03", isPartial: true, totalGBP: 20, categories: []),
        ], budgets: [])
    }

    func testPromptHasTheMonthAndTheOneBeforeOnly() throws {
        let prompt = try XCTUnwrap(OnDeviceSummaryPrompt.prompt(month: "2024-02", summary: summary()))
        XCTAssertTrue(prompt.contains("2024-01"))
        XCTAssertTrue(prompt.contains("2024-02"))
        XCTAssertFalse(prompt.contains("2024-03\""))
        XCTAssertNil(OnDeviceSummaryPrompt.prompt(month: "2023-12", summary: summary()))
    }

    func testAnswerIsReadLikeTheCloudAIsAndMarked() throws {
        let answer = "```json\n{\"headline\": \"February: £250.\", \"points\": [\"a\", \"b\", \"c\", \"d\", \"e\"]}\n```"
        let review = try XCTUnwrap(OnDeviceSummaryPrompt.review(from: answer, month: "2024-02"))
        XCTAssertEqual(review.headline, "February: £250.")
        XCTAssertEqual(review.points.count, 4)
        XCTAssertEqual(review.writtenOnDevice, true)
        XCTAssertNil(OnDeviceSummaryPrompt.review(from: "Sorry, I can't.", month: "2024-02"))
    }

    func testOlderSavedReviewsStillDecode() throws {
        let old = Data(#"{"month":"2024-02","headline":"h","points":[]}"#.utf8)
        let review = try JSONDecoder().decode(MonthlyReview.self, from: old)
        XCTAssertNil(review.writtenOnDevice)
    }
}
