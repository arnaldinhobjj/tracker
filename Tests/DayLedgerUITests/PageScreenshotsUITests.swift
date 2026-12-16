import XCTest

/// A screenshot of every iPhone page, from the UI-test mock data (no real account or bank).
///
/// Not a check: these tests only run when the runner's environment has
/// `DL_PAGE_SCREENSHOTS=1` (the "Page screenshots" workflow passes
/// `TEST_RUNNER_DL_PAGE_SCREENSHOTS=1` to xcodebuild), and skip otherwise. Each page is kept as
/// an attachment named `page-NN-name`; the workflow exports them as PNGs. Navigation is
/// best effort: a step that doesn't find its button records a failure, and the remaining pages
/// of that test are still captured.
final class PageScreenshotsUITests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DL_PAGE_SCREENSHOTS"] == "1",
                          "Page screenshots only run in the Page screenshots workflow")
        continueAfterFailure = true
    }

    // MARK: - First launch

    @MainActor
    func testOnboarding() {
        let app = launch(["-UITestMockData", "-UITestOnboarding"])
        _ = app.staticTexts["Welcome to DayLedger"].waitForExistence(timeout: 15)
        snap("page-01-onboarding-welcome")
        tap(app.buttons["onboardingPrimary"])
        _ = app.staticTexts["Connect your bank"].waitForExistence(timeout: 5)
        snap("page-02-onboarding-connect-bank")
        tap(app.buttons["onboardingPrimary"])
        _ = app.staticTexts["Get your spending summaries"].waitForExistence(timeout: 5)
        snap("page-03-onboarding-summaries")
    }

    @MainActor
    func testWidgetGuide() {
        let app = launch(["-UITestMockData", "-UITestWidgetGuide"])
        _ = app.buttons["widgetGuideDone"].waitForExistence(timeout: 15)
        snap("page-04-widget-guide")
    }

    // MARK: - Today

    @MainActor
    func testToday() {
        let app = launchMain()
        snap("page-10-today")
        app.swipeUp()
        snap("page-11-today-scrolled")
        app.swipeUp()
        snap("page-12-today-bottom")

        // History, a transaction, its merchant, the category review.
        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        tap(allTransactions)
        _ = app.navigationBars["All transactions"].waitForExistence(timeout: 5)
        snap("page-13-all-transactions")

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'PureGym'")).firstMatch
        if tap(row) {
            _ = app.navigationBars["Transaction"].waitForExistence(timeout: 5)
            snap("page-14-transaction")
            let merchant = app.descendants(matching: .any)["merchantPage"].firstMatch
            if tap(merchant) {
                _ = app.descendants(matching: .any)["merchantLast12Months"].firstMatch.waitForExistence(timeout: 5)
                snap("page-15-merchant")
                goBack(app)
            }
            goBack(app)
        }

        if tap(app.buttons["reviewQueue"]) {
            _ = app.descendants(matching: .any)["reviewCard"].firstMatch.waitForExistence(timeout: 5)
            snap("page-16-review-categories")
            tap(app.buttons["reviewDone"])
        }

        if tap(app.descendants(matching: .any)["amountFilter"].firstMatch) {
            snap("page-17-history-amount-filter")
        }
    }

    @MainActor
    func testAddPayment() {
        let app = launchMain()
        if tap(app.buttons["addPayment"]) {
            _ = app.textFields["manualPaymentAmount"].waitForExistence(timeout: 5)
            snap("page-18-add-payment")
        }
    }

    // MARK: - Insights

    @MainActor
    func testInsights() {
        let app = launchMain()
        openTab("Insights", app)
        _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 10)
        snap("page-20-insights")
        for index in 1...4 {
            app.swipeUp(velocity: .slow)
            snap("page-2\(index)-insights-scrolled-\(index)")
        }
    }

    @MainActor
    func testInsightsPages() {
        let app = launchMain()
        openTab("Insights", app)
        _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 10)

        let pages: [(card: String, name: String)] = [
            ("thisMonth", "page-30-this-month"),
            ("categories", "page-31-categories"),
            ("habits", "page-32-habits"),
            ("budgets", "page-33-budgets"),
            ("goals", "page-34-savings-goals"),
            // Regular payments: no mock merchant repeats, so its card isn't shown. testItemLinks
            // opens the page from a renewal reminder instead.
        ]
        for page in pages {
            let seeAll = app.buttons["seeAll.\(page.card)"]
            scroll(app, until: seeAll, maxSwipes: 10, velocity: .slow)
            guard tap(seeAll) else { scrollToTop(app); continue }
            Thread.sleep(forTimeInterval: 1)
            snap(page.name)
            if page.card == "goals", tap(app.buttons["addGoal"]) {
                _ = app.textFields["goalName"].waitForExistence(timeout: 5)
                snap("page-36-new-goal")
                tap(app.buttons["Cancel"])
            }
            goBack(app)
            _ = app.navigationBars["Insights"].waitForExistence(timeout: 5)
            scrollToTop(app)
        }

        let editBudgets = app.buttons["editBudgets"]
        scroll(app, until: editBudgets, maxSwipes: 12, velocity: .slow)
        if tap(editBudgets) {
            _ = app.textFields["budget.coffee"].waitForExistence(timeout: 5)
            snap("page-37-edit-budgets")
        }
    }

    /// The richer sample data has balances and a payday forecast, which the mock bank doesn't.
    @MainActor
    func testPaydayForecast() {
        let app = launch(["-sampleData.active", "YES"])
        _ = app.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            app.tabBars.buttons["Insights"].tap() // Again if a tip's popover took the tap.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        let balances = app.descendants(matching: .any)["balancesTotal"].firstMatch
        scroll(app, until: balances, maxSwipes: 12, velocity: .slow)
        snap("page-38-balances-and-payday-cards")
        let how = app.buttons["paydayForecastHow"].firstMatch
        scroll(app, until: how, maxSwipes: 6, velocity: .slow)
        if tap(how) {
            _ = app.navigationBars["Until payday"].waitForExistence(timeout: 5)
            snap("page-39-until-payday")
        }
    }

    @MainActor
    func testItemLinks() {
        var app = launch(["-UITestMockData", "-UITestOpenItem", "payment:netflix|monthly"])
        if app.navigationBars["Regular payments"].waitForExistence(timeout: 15) {
            snap("page-35-regular-payments")
        }
        if tap(app.buttons["billsCalendar"]) {
            _ = app.navigationBars["Bills calendar"].waitForExistence(timeout: 5)
            snap("page-40-bills-calendar")
        }
        app.terminate()
        app = launch(["-UITestMockData", "-UITestOpenItem", "budget:coffee"])
        _ = app.navigationBars["Budgets"].waitForExistence(timeout: 15)
        snap("page-41-budget-alert-page")
    }

    @MainActor
    func testMonthlyRecap() {
        let app = launch(["-UITestMockData", "-UITestRecap"])
        _ = app.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        snap("page-42-today-with-recap-banner")
        guard tap(app.buttons["openMonthlyRecap"]) else { return }
        _ = app.descendants(matching: .any)["recapPage.total"].firstMatch.waitForExistence(timeout: 5)
        snap("page-43-recap-1")
        let next = app.buttons["recapNext"]
        for page in 2...7 where next.exists && next.isHittable {
            next.tap()
            snap("page-4\(page + 2)-recap-\(page)")
        }
    }

    @MainActor
    func testWeeklyReview() {
        let app = launch(["-UITestMockData", "-UITestWeeklyReview"])
        _ = app.navigationBars["Weekly review"].waitForExistence(timeout: 15)
        snap("page-50-weekly-review-1")
        tap(app.buttons["weeklyReview.skip"])
        snap("page-51-weekly-review-2")
        tap(app.buttons["weeklyReview.next"])
        snap("page-52-weekly-review-3")
    }

    @MainActor
    func testQuickActions() {
        var app = launch(["-UITestMockData", "-UITestQuickAction", "search"])
        _ = app.buttons["quickActionDone"].waitForExistence(timeout: 15)
        snap("page-53-quick-action-search")
        app.terminate()
        app = launch(["-UITestMockData", "-UITestQuickAction", "addToGoal"])
        _ = app.buttons["quickActionDone"].waitForExistence(timeout: 15)
        snap("page-54-quick-action-add-to-goal")
    }

    // MARK: - Places and Suggest

    @MainActor
    func testPlacesAndSuggest() {
        let app = launchMain()
        openTab("Places", app)
        snap("page-60-places")
        openTab("Suggest", app)
        snap("page-61-suggest")
    }

    // MARK: - Settings

    @MainActor
    func testSettings() {
        let app = launch(["-UITestMockData", "-UITestInviteOffer"])
        _ = app.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        openTab("Settings", app)
        var previous = snap("page-70-settings")
        // The form is long: a screenshot per screenful until it stops moving (the bottom), so the
        // last screen isn't repeated.
        for index in 1...20 {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.5)
            let screen = XCUIScreen.main.screenshot()
            guard screen.pngRepresentation != previous else { break }
            previous = snap(String(format: "page-70-settings-%02d", index))
        }
    }

    // MARK: - Account

    /// Sign-in and the Pro paywall, opened by a UI-test launch argument (UI tests have no
    /// accounts). StoreKit products don't load in UI tests, so the paywall shows without prices.
    @MainActor
    func testSignInAndPaywall() {
        let signIn = launch(["-UITestMockData", "-UITestAccountSheet", "signIn"])
        _ = signIn.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 1)
        snap("page-90-sign-in")
        signIn.swipeUp(velocity: .slow)
        snap("page-91-sign-in-scrolled")
        signIn.terminate()

        let paywall = launch(["-UITestMockData", "-UITestAccountSheet", "paywall"])
        _ = paywall.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 1)
        snap("page-92-paywall")
        paywall.swipeUp(velocity: .slow)
        snap("page-93-paywall-scrolled")
        paywall.swipeUp(velocity: .slow)
        snap("page-94-paywall-bottom")
    }

    @MainActor
    func testSettingsPages() {
        let app = launch(["-UITestMockData", "-UITestInviteOffer"])
        _ = app.staticTexts["todayTotal"].waitForExistence(timeout: 15)
        openTab("Settings", app)

        let pages: [(element: XCUIElement, name: String)] = [
            (app.buttons["giveFreeMonth"], "page-80-invite"),
            (app.descendants(matching: .any)["importStatement"].firstMatch, "page-81-import-statement"),
            (app.descendants(matching: .any)["yourCategories"].firstMatch, "page-82-your-categories"),
            (app.descendants(matching: .any)["categoryRules"].firstMatch, "page-84-category-rules"),
            (app.descendants(matching: .any)["appIconRow"].firstMatch, "page-85-app-icon"),
            (app.buttons["Privacy & your data"], "page-86-privacy"),
        ]
        for page in pages {
            scroll(app, until: page.element, maxSwipes: 20, velocity: .slow)
            guard tap(page.element) else { scrollToTop(app); continue }
            Thread.sleep(forTimeInterval: 1)
            snap(page.name)
            if page.name == "page-82-your-categories", tap(app.buttons["addCustomCategory"]) {
                _ = app.textFields["customCategoryName"].waitForExistence(timeout: 5)
                snap("page-83-new-category")
                tap(app.buttons["Cancel"])
            }
            if page.name == "page-86-privacy" {
                app.swipeUp(velocity: .slow)
                snap("page-87-privacy-scrolled")
            }
            closeOrGoBack(app)
            scrollToTop(app)
        }
    }

    // MARK: - Helpers

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// The app on Today with the mock bank.
    @MainActor
    private func launchMain() -> XCUIApplication {
        let app = launch(["-UITestMockData"])
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), "Today didn't open")
        return app
    }

    @MainActor
    private func openTab(_ name: String, _ app: XCUIApplication) {
        let tab = app.tabBars.buttons[name]
        if tap(tab) { Thread.sleep(forTimeInterval: 1) }
    }

    /// Taps the element once it exists. Records a failure (and returns false) when it never appears.
    @MainActor
    @discardableResult
    private func tap(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            XCTFail("Not found: \(element)")
            return false
        }
        element.tap()
        return true
    }

    @MainActor
    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() }
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// Closes a sheet (Done/Cancel/Close) if there is one, otherwise goes back.
    @MainActor
    private func closeOrGoBack(_ app: XCUIApplication) {
        for label in ["Done", "Close", "Cancel"] where app.navigationBars.buttons[label].exists {
            app.navigationBars.buttons[label].tap()
            Thread.sleep(forTimeInterval: 0.8)
            return
        }
        goBack(app)
    }

    /// Lists render lazily, so off-screen rows don't exist until scrolled to.
    @MainActor
    private func scroll(_ app: XCUIApplication, until element: XCUIElement, maxSwipes: Int = 8,
                        velocity: XCUIGestureVelocity = .default) {
        for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: velocity)
        }
    }

    @MainActor
    private func scrollToTop(_ app: XCUIApplication) {
        // Tapping the status bar scrolls the front list to the top.
        if app.statusBars.firstMatch.exists { app.statusBars.firstMatch.tap() }
        for _ in 0..<3 { app.swipeDown() }
    }

    /// Waits for animations to settle, then keeps a full-screen screenshot. Returns its PNG, so a
    /// caller can tell when the screen has stopped changing.
    @MainActor
    @discardableResult
    private func snap(_ name: String) -> Data {
        Thread.sleep(forTimeInterval: 1.2)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return screenshot.pngRepresentation
    }
}
