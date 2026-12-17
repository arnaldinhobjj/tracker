import XCTest

/// Launches the real app with mock data to prove it starts and renders the Today screen.
final class DayLedgerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTodayScreenShowsMockSpending() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        let total = app.staticTexts["todayTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 15))
        // VoiceOver reads "Spent today, £25.52": the amount is the element's value.
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "£25.52"), object: total)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 15), .completed, "Total was \(String(describing: total.value))")
        XCTAssertTrue(app.descendants(matching: .any)["transactionRow"].firstMatch.exists)
    }

    @MainActor
    func testPrivacyScreenIsReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        let privacyLink = app.buttons["Privacy & your data"]
        scroll(app, until: privacyLink)
        privacyLink.tap()
        XCTAssertTrue(app.navigationBars["Privacy & your data"].waitForExistence(timeout: 5))

        // The delete button is at the bottom of a long list; scroll until it is rendered.
        let deleteButton = app.buttons["deleteAllData"]
        scroll(app, until: deleteButton)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
    }

    /// Settings → Notifications has a switch for the come-back reminders and one for the trial
    /// ending reminder. Both are on until switched off, and neither needs the permission prompt
    /// to be switched off.
    @MainActor
    func testComeBackAndTrialRemindersCanBeSwitchedOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        // The two rows are in the middle of a long form and don't exist until scrolled to. Slow
        // swipes: a normal one carries on under its own momentum and can pass straight over
        // them on the small CI simulator.
        for identifier in ["comeBackNudges", "trialReminder"] {
            let toggle = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            scroll(app, until: toggle, maxSwipes: 40, velocity: .slow)
            XCTAssertTrue(toggle.waitForExistence(timeout: 5), "\(identifier) is missing")
            XCTAssertEqual(toggle.value as? String, "1", "\(identifier) should start switched on")
            // A slow swipe can still be gliding when the row first becomes hittable, and a tap on a
            // moving list only stops it. Wait for the row to stand still before tapping.
            waitUntilStill(toggle)

            // The scroll stops as soon as the row is hittable, which can be right against the tab
            // bar while the list is still settling: a short drag of about two rows brings it clear.
            // Not a full swipe: one can carry the last rows off the top and out of the tree.
            // The list can recycle the row while it settles: if it's gone, look for it again.
            if !toggle.exists {
                scroll(app, until: toggle, maxSwipes: 6, velocity: .slow)
                XCTAssertTrue(toggle.waitForExistence(timeout: 5), "\(identifier) went out of the list")
                waitUntilStill(toggle)
            }
            if toggle.frame.maxY > app.tabBars.firstMatch.frame.minY - toggle.frame.height {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -toggle.frame.height * 2)))
                scroll(app, until: toggle, maxSwipes: 4, velocity: .slow)
                XCTAssertTrue(toggle.waitForExistence(timeout: 5), "\(identifier) scrolled out of reach")
                waitUntilStill(toggle)
            }
            // Tap the switch itself, at the row's trailing edge: a tap in the row's middle lands
            // on the label, which doesn't flip a Form toggle. Tried twice in case the first tap
            // came while the list was still moving.
            let off = NSPredicate(format: "value == %@", "0")
            for _ in 0..<2 where !off.evaluate(with: toggle) {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: off, object: toggle)], timeout: 3)
            }
            XCTAssertEqual(toggle.value as? String, "0", "\(identifier) stayed on")
        }
    }

    /// Settings → Invite & codes: "Give a free month" opens the invite with its code and a share
    /// button, and "Redeem a code" is there for codes someone else shared.
    @MainActor
    func testAFreeMonthInviteCanBeShared() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestInviteOffer"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        let redeem = app.buttons["redeemOfferCode"]
        scroll(app, until: redeem)
        XCTAssertTrue(redeem.waitForExistence(timeout: 5))

        let invite = app.buttons["giveFreeMonth"]
        scroll(app, until: invite)
        XCTAssertTrue(invite.waitForExistence(timeout: 5))
        invite.tap()

        let code = app.staticTexts["inviteCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(code.label, "DAYLEDGERFRIEND")
        XCTAssertTrue(app.descendants(matching: .any)["shareInvite"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBankListCountsDownToWhenAccessExpires() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        // The mock bank was connected at launch, so it has the full 90 days.
        let countdown = app.staticTexts["bankAccessCountdown"]
        scroll(app, until: countdown)
        XCTAssertTrue(countdown.waitForExistence(timeout: 5))
        XCTAssertEqual(countdown.label, "Access expires in 90 days")

        // The warning's own switch sits under the banks.
        let warning = app.switches["bankExpiryWarningToggle"]
        scroll(app, until: warning)
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
    }

    @MainActor
    func testInsightsShowsTheMonthAndBudgetsCanBeSet() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        // Insights is grouped into cards. "See all" on the first one opens the page with the rest
        // of the month's figures (the year so far is one of them).
        let seeAllThisMonth = app.buttons["seeAll.thisMonth"]
        XCTAssertTrue(seeAllThisMonth.waitForExistence(timeout: 5), app.debugDescription)
        seeAllThisMonth.tap()
        XCTAssertTrue(app.descendants(matching: .any)["yearSoFar"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.navigationBars.buttons["Insights"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5), app.debugDescription)

        // The Budgets card is below the first cards: scroll until the list has rendered its button.
        // Slow swipes: a fast one's momentum can carry the button past the screen between checks.
        let editBudgets = app.buttons["editBudgets"]
        scroll(app, until: editBudgets, maxSwipes: 12, velocity: .slow)
        XCTAssertTrue(editBudgets.isHittable, app.debugDescription)
        editBudgets.tap()
        let coffee = app.textFields["budget.coffee"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        coffee.tap()
        coffee.typeText("2")
        app.buttons["saveBudgets"].tap()

        // Today's mock coffee is £3.40, over a £2 budget.
        let budget = app.descendants(matching: .any)["budgetRow"].firstMatch
        XCTAssertTrue(budget.waitForExistence(timeout: 5))
        XCTAssertTrue((budget.value as? String)?.contains("over") == true, "Budget was \(String(describing: budget.value))")

        // With a budget set, Today shows the under-budget streak and its three badges.
        app.tabBars.buttons["Today"].tap()
        let streak = app.descendants(matching: .any)["streakCard"].firstMatch
        XCTAssertTrue(streak.waitForExistence(timeout: 5), app.debugDescription)
        scroll(app, until: streak)
        for days in [7, 30, 100] {
            XCTAssertTrue(app.descendants(matching: .any)["streakBadge.\(days)"].firstMatch.waitForExistence(timeout: 5),
                          app.debugDescription)
        }
        // The days before today stayed within the allowance, so there is a streak to share as an image.
        let share = app.buttons["shareStreak"]
        let shareReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter().wait(for: [shareReady], timeout: 5), .completed, app.debugDescription)
    }

    @MainActor
    func testATransactionsCategoryCanBeChanged() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))
        // Yesterday's gym payment is only in the history (Today's rows can still be in the tree
        // behind this screen, so match by content rather than the row identifier).
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'PureGym'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.tap()

        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), app.debugDescription)
        // The categories are chips on the page; the current one carries this identifier.
        let category = app.descendants(matching: .any)["transactionCategory"].firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5), app.debugDescription)
        // None of the mock transactions is a bill.
        let bills = app.buttons.matching(NSPredicate(format: "label == 'Bills'")).firstMatch
        XCTAssertTrue(bills.waitForExistence(timeout: 5), app.debugDescription)
        scroll(app, until: bills)
        bills.tap()
        // The button is the last row of the section, so it can start below the fold.
        let automatic = app.buttons["Use the automatic category"]
        scroll(app, until: automatic)
        XCTAssertTrue(automatic.waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testCategoriesCanBeReviewedFromTheHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))
        // The mock payments are all recent and nobody has checked their categories.
        let review = app.buttons["reviewQueue"]
        XCTAssertTrue(review.waitForExistence(timeout: 5), app.debugDescription)
        review.tap()

        XCTAssertTrue(app.navigationBars["Review categories"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["reviewCard"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        let progress = app.staticTexts["reviewProgress"]
        XCTAssertTrue(wait(for: progress, labelBeginsWith: "1 of"), app.debugDescription)
        XCTAssertFalse(app.buttons["reviewUndo"].isEnabled, "Nothing to undo yet")

        app.buttons["reviewConfirm"].tap()
        XCTAssertTrue(wait(for: progress, labelBeginsWith: "2 of"), app.debugDescription)

        // The categories are under the buttons, so they can start below the fold.
        let bills = app.buttons["reviewCategory-bills"]
        scroll(app, until: bills)
        XCTAssertTrue(bills.waitForExistence(timeout: 5), app.debugDescription)
        bills.tap()
        XCTAssertTrue(wait(for: progress, labelBeginsWith: "3 of"), app.debugDescription)

        app.buttons["reviewUndo"].tap()
        XCTAssertTrue(wait(for: progress, labelBeginsWith: "2 of"), app.debugDescription)

        app.buttons["reviewDone"].tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testTheHistoryCanBeFilteredByACustomAmount() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))

        let amount = app.descendants(matching: .any)["amountFilter"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        amount.tap()
        let custom = app.buttons.matching(
            NSPredicate(format: "identifier == 'customAmountFilter' OR label BEGINSWITH 'Custom range'")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5), app.debugDescription)
        custom.tap()

        let minimum = app.textFields["customAmountMinimum"]
        XCTAssertTrue(minimum.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["applyCustomAmount"].isEnabled, "Nothing typed yet")
        minimum.tap()
        minimum.typeText("20")
        app.buttons["applyCustomAmount"].tap()

        // A filter is on: the chip to turn it off appears, and the £24.99 gym payment still shows.
        XCTAssertTrue(app.buttons["clearFilters"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'PureGym'")).firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)
    }

    /// Feature tips never appear under UI tests: Today, History and the review open without one,
    /// so no tip covers a button a test taps.
    @MainActor
    func testFeatureTipsStayHiddenInUITests() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        // The Siri tip waits for Today to be opened a few times: open it more than enough.
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        for _ in 0..<3 {
            app.tabBars.buttons["Insights"].tap()
            app.tabBars.buttons["Today"].tap()
        }
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["siriPhraseTip"].exists, app.debugDescription)

        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["amountFilter"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["historyFiltersTip"].exists, app.debugDescription)

        let review = app.buttons["reviewQueue"]
        XCTAssertTrue(review.waitForExistence(timeout: 5), app.debugDescription)
        // A tip's popover would take this tap instead of the button.
        review.tap()
        XCTAssertTrue(app.buttons["reviewConfirm"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["swipeToReviewTip"].exists, app.debugDescription)
    }

    @MainActor
    func testAMerchantsSpendingOpensFromATransaction() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'PureGym'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.tap()

        let merchantPage = app.descendants(matching: .any)["merchantPage"].firstMatch
        XCTAssertTrue(merchantPage.waitForExistence(timeout: 5), app.debugDescription)
        merchantPage.tap()
        XCTAssertTrue(app.descendants(matching: .any)["merchantLast12Months"].firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)
        // The payments come after the page's figures, so they may be below the screen.
        let transaction = app.descendants(matching: .any)["merchantTransaction"].firstMatch
        scroll(app, until: transaction, maxSwipes: 12)
        XCTAssertTrue(transaction.waitForExistence(timeout: 5), "Yesterday's PureGym payment is listed")
    }

    @MainActor
    func testPlacesTabExplainsLocationIsOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        app.tabBars.buttons["Places"].tap()
        XCTAssertTrue(app.staticTexts["Location logging is off"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSuggestTabIsOptInByDefault() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        app.tabBars.buttons["Suggest"].tap()
        XCTAssertTrue(app.staticTexts["AI assistant is off"].waitForExistence(timeout: 5))
    }

    /// Xcode's accessibility audit on each tab: every element has a description VoiceOver can
    /// read, text scales with Dynamic Type, and text has enough contrast.
    @MainActor
    func testTabsPassTheAccessibilityAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        var problems: [String] = []
        for tab in ["Today", "Insights", "Places", "Suggest", "Settings"] {
            let tabButton = app.tabBars.buttons[tab]
            tabButton.tap()
            // Audit the settled screen: during the tab transition content is dimmed, which the
            // audit reports as contrast failures on ordinary text.
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tabButton)
            XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed)
            Thread.sleep(forTimeInterval: 1)
            try audit(app) { issue in
                // Issues in system-drawn chrome (no element of ours) aren't ours to fix.
                guard let element = issue.element,
                      element.elementType != .tabBar, element.elementType != .navigationBar else { return true }
                // iOS's standard secondary text colour (Apple's own captions and footers) is rated
                // "nearly passed"; real contrast failures are still reported.
                if issue.auditType == .contrast && issue.compactDescription.localizedCaseInsensitiveContains("nearly") {
                    return true
                }
                // Text scrolled under the translucent tab bar is measured against the bar's blur.
                if issue.auditType == .contrast && element.frame.intersects(app.tabBars.firstMatch.frame) {
                    return true
                }
                // A plain Text in a standard Form button is reported as "partially" supporting
                // Dynamic Type (the row's system styling); fixed-size text is still reported.
                if issue.auditType == .dynamicType && issue.compactDescription.localizedCaseInsensitiveContains("partially") {
                    return true
                }
                problems.append("\(tab): \(issue.compactDescription) – \(element.elementType.rawValue) label=\"\(element.label)\" id=\"\(element.identifier)\"")
                return true
            }
        }
        // One failure listing every issue, with the element, so it can be fixed from the CI log.
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "; "))
    }

    /// Runs the audit, trying again when it times out on a slow CI runner ("Audit failed to complete
    /// in time"). Issues it finds are never retried away: they go to `handler` and fail the test.
    @MainActor
    private func audit(_ app: XCUIApplication, _ handler: @escaping (XCUIAccessibilityAuditIssue) throws -> Bool) throws {
        for attempt in 1...3 {
            do {
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .dynamicType, .contrast], handler)
                return
            } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit" && error.code == -56 && attempt < 3 {
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }

    /// Waits until the element's label starts with `prefix`.
    @MainActor
    private func wait(for element: XCUIElement, labelBeginsWith prefix: String, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", prefix), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Launches as if a result in iPhone search (or an alert about one item) had been tapped.
    @MainActor
    private func launch(openingItem identifier: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestOpenItem", identifier]
        app.launch()
        return app
    }

    @MainActor
    func testAMerchantFoundInSearchOpensItsSpending() {
        let app = launch(openingItem: "merchant:PureGym")
        XCTAssertTrue(app.navigationBars["PureGym"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["merchantLast12Months"].firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)

        // Done closes the page and leaves the app where it was.
        app.buttons["itemLinkDone"].tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testABudgetAlertOpensTheBudgetsPage() {
        let app = launch(openingItem: "budget:coffee")
        XCTAssertTrue(app.navigationBars["Budgets"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.buttons["editBudgetsAll"].waitForExistence(timeout: 5), app.debugDescription)

        // It opened over Insights, the tab budgets are on.
        app.buttons["itemLinkDone"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testARenewalReminderOpensRegularPayments() {
        let app = launch(openingItem: "payment:netflix|monthly")
        XCTAssertTrue(app.navigationBars["Regular payments"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["itemLinkDone"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testBillsCalendarOpensFromRegularPayments() {
        // The UI-test bank has a single day of payments, so nothing repeats and the calendar shows
        // its empty state. Which days payments land on is covered by BillsCalendarTests.
        let app = launch(openingItem: "payment:netflix|monthly")
        XCTAssertTrue(app.navigationBars["Regular payments"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["billsCalendar"].tap()
        XCTAssertTrue(app.navigationBars["Bills calendar"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["No regular payments yet"].waitForExistence(timeout: 5),
                      app.debugDescription)

        app.navigationBars["Bills calendar"].buttons["Regular payments"].tap()
        XCTAssertTrue(app.navigationBars["Regular payments"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// Waits until the element stops moving (a list scrolling under its own momentum).
    @MainActor
    private func waitUntilStill(_ element: XCUIElement, timeout: TimeInterval = 3) {
        var last = element.frame
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.3)
            let now = element.frame
            if now == last { return }
            last = now
        }
    }

    /// Lists render lazily, so off-screen rows don't exist until scrolled to (small simulators).
    @MainActor
    private func scroll(_ app: XCUIApplication, until element: XCUIElement, maxSwipes: Int = 8,
                        velocity: XCUIGestureVelocity = .default) {
        for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: velocity)
        }
    }
}
