import AppIntentsTesting
import XCTest

final class FuelingRecordUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    override func tearDownWithError() throws {
        if (testRun?.failureCount ?? 0) > 0 {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.lifetime = .keepAlways
            add(screenshot)
            let hierarchy = XCTAttachment(string: XCUIApplication().debugDescription)
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
    }

    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-com.apple.CoreData.ConcurrencyDebug", "1"] + arguments
        app.launch()
        return app
    }

    @MainActor
    func testFuelingShortcutOpensLastViewedVehicleAndKeepsOpenDraft() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("App Intents Testing requires iOS 27.") }
        let app = launch(arguments: ["--ui-testing-two-vehicles"])
        let garage = app.navigationBars.buttons["My Vehicles"]
        XCTAssertTrue(garage.waitForExistence(timeout: 10))
        garage.tap()
        app.staticTexts["UI Test Vehicle"].tap()
        garage.tap()
        XCTAssertTrue(app.staticTexts["Other UI Test Vehicle"].waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)
        try await runFuelingShortcut()
        XCTAssertTrue(app.navigationBars["Add Fueling"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["UI Test Vehicle"].exists)
        XCTAssertFalse(app.buttons["Save"].isEnabled)

        let odometer = app.textFields["fueling.odometer"]
        odometer.tap()
        odometer.typeText("1300")
        try await runFuelingShortcut()
        XCTAssertEqual(odometer.value as? String, "1300")
        app.buttons["Cancel"].tap()
        discardChanges(in: app)
        XCTAssertTrue(app.navigationBars["My Vehicles"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFuelingShortcutOpensFromHistorySearch() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("App Intents Testing requires iOS 27.") }
        let app = launch()
        let search = app.buttons["Search records"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))

        try await runFuelingShortcut()
        let editor = app.navigationBars["Add Fueling"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFuelingShortcutOpensEmptyGarageAfterColdLaunch() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("App Intents Testing requires iOS 27.") }
        let app = XCUIApplication()
        app.launch()
        let addVehicle = app.buttons["Add Your First Vehicle"]
        XCTAssertTrue(addVehicle.waitForExistence(timeout: 10))
        app.terminate()

        try await runFuelingShortcut()
        XCTAssertTrue(addVehicle.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Add Fueling"].exists)
    }

    @available(iOS 27.0, *)
    private func runFuelingShortcut() async throws {
        // `<prefix>.PumpTallyUITests` tests `<prefix>.fuelio.testing`; see Config/*.xcconfig.
        let prefix = try XCTUnwrap(Bundle(for: Self.self).bundleIdentifier?.split(separator: ".").dropLast())
        let definitions = IntentDefinitions(bundleIdentifier: prefix.joined(separator: ".") + ".fuelio.testing")
        let shortcut = definitions.intents["AddFuelingIntent"].makeIntent()
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(20)
        // The simulator can launch the app before registering its intents.
        while true {
            do {
                _ = try await shortcut.run()
                return
            } catch let error as NSError
                where error.domain == "AppIntentsServicesMetadataErrorDomain" && error.code == 400
                && clock.now < deadline
            {
                try await Task.sleep(for: .seconds(1))
            }
        }
    }

    func testCurrencyDisplaysFollowDeviceRegion() {
        let app = launch(arguments: ["--ui-testing-two-records", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"])
        XCTAssertTrue(app.staticTexts["Avg £/Mile"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["£0.10"].exists)
        XCTAssertTrue(app.staticTexts["£65.12"].exists)

        app.buttons["fueling.add"].tap()
        XCTAssertTrue(app.textFields["fueling.cost"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["fueling.cost"].label, "Total Cost (£)")
        XCTAssertEqual(app.textFields["fueling.price"].label, "Price per Gallon (£)")
        app.buttons["Cancel"].tap()

        app.tabBars.buttons["History"].tap()
        let unitPrice = app.staticTexts["£3.460/gal"]
        XCTAssertTrue(unitPrice.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["£35.12"].exists)
    }

    func testFuelingSummaryFollowsDismissalOnceForEachSave() {
        let app = launch()
        for odometer in ["1300", "1600"] {
            enterNewFueling(in: app, odometer: odometer)
            app.buttons["Save"].tap()
            let summary = app.staticTexts["Fill-up Recorded!"]
            XCTAssertTrue(summary.waitForExistence(timeout: 5))
            XCTAssertFalse(app.navigationBars["Add Fueling"].exists)
            XCTAssertTrue(app.staticTexts["$35.00"].exists)
            if odometer == "1300" {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "Summary after native editor dismissal"
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
            app.buttons["Done"].tap()
            XCTAssertTrue(app.buttons["fueling.add"].waitForExistence(timeout: 5))
            XCTAssertFalse(summary.exists)
        }
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(sectionHeader("3 records", in: app).waitForExistence(timeout: 5))
        app.navigationBars.buttons["My Vehicles"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Vehicle"].waitForExistence(timeout: 5))
        app.staticTexts["UI Test Vehicle"].tap()
        XCTAssertTrue(app.buttons["fueling.add"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
    }

    func testCancelAndSwipeDismissDoNotPresentSummaryOverVehicleSettingsOrNavigation() {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(app.navigationBars["Add Fueling"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        add.tap()
        let editor = app.navigationBars["Add Fueling"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        // Drag beyond the short navigation bar to cross the native sheet's
        // dismissal threshold on every supported runtime.
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: editor)
        wait(for: [dismissed], timeout: 5)
        app.buttons["vehicle.actions"].tap()
        app.buttons["Vehicle Settings"].tap()
        XCTAssertTrue(app.navigationBars["Vehicle Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons["My Vehicles"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Vehicle"].waitForExistence(timeout: 5))
        app.staticTexts["UI Test Vehicle"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(sectionHeader("1 record", in: app).waitForExistence(timeout: 5))
    }

    func testCancelAndSwipeBothProtectAnUnsavedFueling() {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let editor = app.navigationBars["Add Fueling"]
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        odometer.typeText("1300")
        editor.buttons["Cancel"].tap()
        let confirmation = app.alerts["Discard Changes?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Keep Editing"].tap()
        XCTAssertEqual(odometer.value as? String, "1300")
        if app.keyboards.firstMatch.exists { app.buttons["Done"].tap() }

        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        discardChanges(in: app)
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        XCTAssertEqual(odometer.value as? String, "—")
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
    }

    func testFailedFuelingSaveKeepsEditorAndNeverQueuesSummary() {
        let app = launch(arguments: ["--ui-testing-read-only-store"])
        enterNewFueling(in: app, odometer: "1300")
        app.buttons["Save"].tap()
        let error = app.alerts["Unable to Save"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        error.buttons["OK"].tap()
        let editor = app.navigationBars["Add Fueling"]
        XCTAssertTrue(editor.exists)
        XCTAssertEqual(app.textFields["fueling.cost"].value as? String, "35.00")
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
        app.buttons["Cancel"].tap()
        discardChanges(in: app)
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(sectionHeader("1 record", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Fill-up Recorded!"].exists)
    }

    private func sectionHeader(_ text: String, in app: XCUIApplication) -> XCUIElement {
        // Native grouped-list headers are uppercased on older iOS versions.
        app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", text)).firstMatch
    }

    private func discardChanges(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let confirmation = app.alerts["Discard Changes?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), file: file, line: line)
        confirmation.buttons["Discard Changes"].tap()
    }

    private func enterNewFueling(in app: XCUIApplication, odometer: String) {
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields["fueling.odometer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(odometer)
        app.textFields["fueling.price"].tap()
        app.textFields["fueling.price"].typeText("3500")
        app.textFields["fueling.fuel"].tap()
        app.textFields["fueling.fuel"].typeText("10000")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Save"].isEnabled)
    }

    func testHistorySearchAndNativeSortCoverEveryRecord() {
        let app = launch(arguments: ["--ui-testing-history-pages"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(sectionHeader("120 records", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Paged UI record 119"].exists)
        XCTAssertFalse(app.staticTexts["Original UI note"].exists)
        app.swipeDown()
        let search = app.searchFields.firstMatch
        if !search.exists {
            let activate = app.buttons.matching(
                NSPredicate(format: "label == %@ OR label == %@", "Search", "Search records")
            ).firstMatch
            XCTAssertTrue(activate.waitForExistence(timeout: 5))
            activate.tap()
        }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Original UI note")
        XCTAssertTrue(sectionHeader("1 record", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Original UI note"].exists)
        search.buttons["Clear text"].tap()
        search.typeText("\n")
        let sort = app.descendants(matching: .any).matching(identifier: "history.sort").firstMatch
        sort.tap()
        app.buttons["Oldest First"].tap()
        XCTAssertTrue(sectionHeader("120 records", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Native history search and sort"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testTrendsInspectMonthlyAndIndividualFillUpsWithALongPress() {
        let app = launch(arguments: ["--ui-testing-chart-history", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"])
        let range = app.buttons["trends.range"]
        let plot = app.descendants(matching: .any).matching(identifier: "trends.plot").firstMatch
        let selection = app.staticTexts["trends.selection"]
        XCTAssertTrue(range.waitForExistence(timeout: 10))
        for _ in 0..<3 where !app.staticTexts["Hold to inspect"].isHittable { app.swipeUp() }
        XCTAssertEqual(range.value as? String, "All Time")
        XCTAssertTrue(app.staticTexts["Monthly average and range"].exists)
        XCTAssertFalse(app.buttons["trends.browseMonths"].exists)
        XCTAssertTrue(plot.isHittable)

        let older = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.48))
        let newer = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.48))
        older.tap()
        XCTAssertFalse(app.buttons["Done"].exists)
        XCTAssertFalse(selection.exists)

        older.press(forDuration: 0.55)
        XCTAssertTrue(selection.waitForExistence(timeout: 5))
        let initial = selection.label
        XCTAssertTrue(initial.contains("2021"), initial)
        older.press(forDuration: 0.45, thenDragTo: newer)
        XCTAssertNotEqual(selection.label, initial)
        let overview = XCTAttachment(screenshot: app.screenshot())
        overview.name = "800 fill-ups with an inspected month"
        overview.lifetime = .keepAlways
        add(overview)

        let beforeScroll = plot.frame.minY
        plot.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(
            forDuration: 0.03, thenDragTo: plot.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertGreaterThan(plot.frame.minY, beforeScroll + 10)
        for _ in 0..<3 where !app.staticTexts["Hold to inspect"].isHittable { app.swipeUp() }

        app.segmentedControls["trends.metric"].buttons["Cost"].tap()
        XCTAssertTrue(app.staticTexts["Average Cost per Fill-up"].exists)
        XCTAssertFalse(selection.exists)
        range.tap()
        app.buttons["1 Year"].tap()
        XCTAssertEqual(range.value as? String, "1 Year")
        XCTAssertTrue(app.staticTexts["Cost per Fill-up"].exists)
        range.tap()
        app.buttons["3 Months"].tap()
        XCTAssertEqual(range.value as? String, "3 Months")
        newer.press(forDuration: 0.55)
        XCTAssertTrue(selection.waitForExistence(timeout: 5))
        XCTAssertTrue(selection.label.contains("$"), selection.label)
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "3M cost chart with an inspected fill-up"
        detail.lifetime = .keepAlways
        add(detail)
    }

    func testHistoryScrollsThroughEveryRecordAndKeepsTheEditedRecordVisible() {
        let app = launch(arguments: ["--ui-testing-history-pages"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(sectionHeader("120 records", in: app).waitForExistence(timeout: 5))
        let next = app.staticTexts["Paged UI record 69"]
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        for _ in 0..<25 where !next.isHittable {
            lower.press(forDuration: 0.05, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(next.isHittable)
        next.tap()
        app.swipeUp()
        let notes = app.descendants(matching: .any).matching(identifier: "fueling.notes").firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText(" updated")
        let entered = notes.value as? String ?? ""
        XCTAssertTrue(entered.contains("updated"))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[entered].waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Edited record retained after scrolling through History"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testAddOdometerKeyboardDoneIsTrailingAndDismissesTheKeyboard() {
        assertOdometerKeyboardDone(editing: false)
    }

    func testEditOdometerKeyboardDoneIsTrailingAndDismissesTheKeyboard() {
        assertOdometerKeyboardDone(editing: true)
    }

    private func assertOdometerKeyboardDone(editing: Bool) {
        let app = launch()
        if editing {
            let history = app.tabBars.buttons["History"]
            XCTAssertTrue(history.waitForExistence(timeout: 10))
            history.tap()
            let record = app.staticTexts["Original UI note"]
            XCTAssertTrue(record.waitForExistence(timeout: 5))
            record.tap()
        } else {
            let add = app.buttons["fueling.add"]
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            add.tap()
        }
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = editing ? "Edit odometer keyboard accessory" : "Add odometer keyboard accessory"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertGreaterThan(done.frame.midX, app.frame.minX + app.frame.width * 0.75)
        done.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        wait(for: [dismissed], timeout: 5)
        app.buttons["Cancel"].tap()
    }

    func testNumericKeyboardDoneDismissesTheKeyboard() {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields["fueling.price"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("2470")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        wait(for: [dismissed], timeout: 5)
        XCTAssertEqual(field.value as? String, "2.470")
    }

    func testRecordFieldsUseConsistentNativeKeyboardDone() {
        let app = launch()
        let addRecord = app.buttons["fueling.add"]
        XCTAssertTrue(addRecord.waitForExistence(timeout: 10))
        addRecord.tap()
        for identifier in ["fueling.odometer", "fueling.price", "fueling.fuel", "fueling.cost"] {
            let field = app.textFields[identifier]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
            let done = app.buttons["Done"]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(done.frame.midX, app.frame.minX + app.frame.width * 0.75)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "\(identifier) native keyboard Done"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            done.tap()
            let dismissed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"), object: keyboard)
            wait(for: [dismissed], timeout: 5)
        }
        app.buttons["Cancel"].tap()
    }

    func testFuelDetailsSwitchDirectlyWithoutDismissingTheKeyboard() {
        let app = launch()
        let addRecord = app.buttons["fueling.add"]
        XCTAssertTrue(addRecord.waitForExistence(timeout: 10))
        addRecord.tap()
        for identifier in ["fueling.price", "fueling.fuel", "fueling.cost"] {
            let field = app.textFields[identifier]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "")
            let done = app.buttons.matching(identifier: "Done")
            XCTAssertEqual(done.count, 1)
            XCTAssertTrue(done.firstMatch.isHittable)
        }
        app.buttons["Done"].tap()
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        wait(for: [dismissed], timeout: 5)
        XCTAssertEqual(app.textFields["fueling.price"].value as? String, "—")
        XCTAssertEqual(app.textFields["fueling.fuel"].value as? String, "—")
        XCTAssertEqual(app.textFields["fueling.cost"].value as? String, "—")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.buttons["Cancel"].tap()
    }

    func testKeyboardGuidesFuelingAndSavesExactReceiptValues() {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let odometer = app.textFields["fueling.odometer"]
        let price = app.textFields["fueling.price"]
        let fuel = app.textFields["fueling.fuel"]
        let total = app.textFields["fueling.cost"]
        let reference = app.staticTexts["Previous reading: 1,000.12 mi"]
        let warning = app.staticTexts["Odometer must be greater than the previous reading (1,000.12 mi)."]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertLessThan(price.frame.midY, fuel.frame.midY)
        XCTAssertLessThan(fuel.frame.midY, total.frame.midY)
        XCTAssertTrue(reference.exists)
        XCTAssertEqual(odometer.label, "Odometer Reading (Miles)")
        // Hit the lower-left corner of the row, away from the text field itself.
        let leftSide = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 32, dy: odometer.frame.midY + 18 - app.frame.minY))
        leftSide.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        odometer.typeText("12")
        XCTAssertTrue(reference.exists)
        XCTAssertFalse(warning.exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        odometer.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        odometer.typeText("00")
        XCTAssertEqual(odometer.value as? String, "1200")

        let action = app.buttons["fueling.keyboard.primary"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertEqual(action.label, "Next")
        action.tap()
        XCTAssertGreaterThanOrEqual(price.frame.height, 44)
        price.typeText("3499")
        XCTAssertEqual(action.label, "Next")
        action.tap()
        fuel.typeText("10137")
        XCTAssertEqual(total.value as? String, "35.47")
        XCTAssertEqual(action.label, "Save Record")
        XCTAssertGreaterThan(action.frame.midY, app.frame.midY)
        action.tap()

        XCTAssertTrue(app.staticTexts["Fill-up Recorded!"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["$35.47"].exists)
        XCTAssertTrue(app.staticTexts["10.137 gal"].exists)
        XCTAssertTrue(app.staticTexts["$3.499"].exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["$3.499/gal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["10.137 gal"].exists)
    }

    func testReceiptKeepsDoneAvailableAtTheLargestTextSize() {
        let app = launch(arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let readings = [("odometer", "1300", "1300"), ("fuel", "10137", "10.137"), ("cost", "3547", "35.47")]
        for (id, digits, expected) in readings {
            let field = app.textFields["fueling.\(id)"]
            for _ in 0..<4 where !field.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(field.isHittable)
            field.tap()
            for digit in digits { app.keyboards.keys[String(digit)].tap() }
            XCTAssertEqual(field.value as? String, expected)
            app.buttons["Done"].tap()
        }
        app.buttons["Save"].tap()

        XCTAssertTrue(app.staticTexts["Fill-up Recorded!"].waitForExistence(timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(done.isHittable)
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        XCTAssertLessThanOrEqual(done.frame.maxY, app.frame.maxY)
        let initialFrame = done.frame
        let price = app.staticTexts["$3.499"]
        let receipt = app.scrollViews.containing(.staticText, identifier: "Fill-up Recorded!").firstMatch
        receipt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            .press(
                forDuration: 0.1,
                thenDragTo: receipt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)))
        for _ in 0..<4 where !price.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(price.isHittable)
        XCTAssertEqual(done.frame, initialFrame)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Scrollable receipt with Done at largest Dynamic Type"
        screenshot.lifetime = .keepAlways
        self.add(screenshot)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
    }

    func testDecimalCommaEntrySavesThroughTheForm() {
        let app = launch(arguments: ["-AppleLanguages", "(en)", "-AppleLocale", "es_ES"])
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        odometer.typeText("1600,5")
        let price = app.textFields["fueling.price"]
        price.tap()
        price.typeText("3,5")
        let fuel = app.textFields["fueling.fuel"]
        fuel.tap()
        fuel.typeText("10000")
        let completedInput = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "10,000"), object: fuel)
        wait(for: [completedInput], timeout: 5)
        app.buttons["Done"].tap()
        XCTAssertEqual(price.value as? String, "3,500")
        XCTAssertEqual(fuel.value as? String, "10,000")
        XCTAssertEqual(app.textFields["fueling.cost"].value as? String, "35,00")
        app.swipeUp()
        let notes = app.descendants(matching: .any).matching(identifier: "fueling.notes").firstMatch
        notes.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.15)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        notes.typeText("Localized numeric entry")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Fill-up Recorded!"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Localized numeric entry"].waitForExistence(timeout: 5))
    }

    func testSelectAllDeleteFromTheNativeEditMenu() {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        odometer.typeText("1600")
        let fuel = app.textFields["fueling.fuel"]
        fuel.tap()
        fuel.typeText("10000")
        let price = app.textFields["fueling.price"]
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        price.tap()
        price.typeText("12345")
        XCTAssertEqual(price.value as? String, "12.345")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        XCTAssertEqual(app.textFields["fueling.cost"].value as? String, "123.45")
        let text = price.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        let selectAll = app.menuItems["Select All"]
        text.tap()
        if !selectAll.waitForExistence(timeout: 1) { text.tap() }
        XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
        selectAll.tap()
        price.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(price.value as? String, "")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        price.typeText("2.47")
        app.buttons["Done"].tap()
        XCTAssertEqual(price.value as? String, "2.470")
        XCTAssertEqual(app.textFields["fueling.cost"].value as? String, "24.70")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
    }

    func testSpanishRecoveryReviewIsLocalized() {
        assertLocalizedRecoveryReview(
            language: "es", locale: "es_ES",
            reviewTitle: "Revisar eliminaciones anteriores", countText: "1 solicitud de eliminación",
            keepTitle: "Conservar copias de iCloud", finishedText: "No hay eliminaciones anteriores que revisar.")
    }

    func testSimplifiedChineseRecoveryReviewIsLocalized() {
        assertLocalizedRecoveryReview(
            language: "zh-Hans", locale: "zh_CN",
            reviewTitle: "检查之前的删除请求", countText: "1 条删除请求",
            keepTitle: "保留 iCloud 副本", finishedText: "没有需要检查的历史删除请求。")
    }

    private func assertLocalizedRecoveryReview(
        language: String, locale: String, reviewTitle: String,
        countText: String, keepTitle: String, finishedText: String
    ) {
        let app = launch(arguments: [
            "--ui-testing-legacy-deletion",
            "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
        ])
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        app.buttons["app.settings"].tap()
        let review = app.buttons["sync.recovery.deletions"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertEqual(review.label, reviewTitle)
        review.tap()
        let explanation = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", countText)).firstMatch
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        app.buttons[reviewTitle].tap()
        let keep = app.buttons[keepTitle]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        keep.tap()
        XCTAssertTrue(app.staticTexts[finishedText].waitForExistence(timeout: 5))
    }

    func testZeroFuelRecordAllowsNotesEditThroughTheForm() throws {
        let app = launch(arguments: ["--ui-testing-zero-fuel"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let original = app.staticTexts["Original UI note"]
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        let notes = app.descendants(matching: .any).matching(identifier: "fueling.notes").firstMatch
        if !notes.isHittable { app.swipeUp() }
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText(" updated")
        let expected = try XCTUnwrap(notes.value as? String)
        XCTAssertNotEqual(expected, "Original UI note")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
    }

    func testFirstBaselineAllowsEfficiencyPreview() { assertEfficiencyPreview(afterPartial: false) }
    func testNonFirstPartialPredecessorSuppressesEfficiencyPreview() { assertEfficiencyPreview(afterPartial: true) }

    func testLatestFillUpLabelsMatchUnavailableEfficiencyReasons() {
        let app = launch(arguments: ["--ui-testing-two-records", "--ui-testing-partial-predecessor"])
        let partial = app.staticTexts["Partial"]
        let summary = app.staticTexts["Fill-up Recorded!"]
        let latestFillUp = app.staticTexts["Last Fill-up"]
        let unavailable = app.staticTexts["Efficiency unavailable"]
        XCTAssertTrue(partial.waitForExistence(timeout: 10))

        enterNewFueling(in: app, odometer: "1600")
        app.buttons["Save"].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(unavailable.exists)
        XCTAssertFalse(app.staticTexts["Fuel Efficiency"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(latestFillUp.waitForExistence(timeout: 5))
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5))
        XCTAssertFalse(partial.exists)

        enterNewFueling(in: app, odometer: "1900")
        let fillUpType = app.buttons["Fill-up Type"]
        if !fillUpType.isHittable { app.swipeUp() }
        fillUpType.tap()
        app.buttons["Missed Fueling"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let missed = app.staticTexts["Missed Fueling"]
        XCTAssertTrue(missed.exists)
        XCTAssertFalse(app.staticTexts["Fuel Efficiency"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(latestFillUp.waitForExistence(timeout: 5))
        XCTAssertTrue(missed.waitForExistence(timeout: 5))
        XCTAssertFalse(partial.exists)
    }

    private func assertEfficiencyPreview(afterPartial: Bool) {
        let app = launch(
            arguments: afterPartial
                ? ["--ui-testing-two-records", "--ui-testing-partial-predecessor"] : [])
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        odometer.typeText("1600")
        let price = app.textFields["fueling.price"]
        price.tap()
        price.typeText("3500")
        let fuel = app.textFields["fueling.fuel"]
        fuel.tap()
        fuel.typeText("10000")
        let preview = sectionHeader("Preview", in: app)
        if !preview.isHittable { app.swipeUp() }
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["Estimated MPG"].exists, !afterPartial)
        app.buttons["Cancel"].tap()
        discardChanges(in: app)
    }

    func testFailedStartupKeepsEditingUnavailableAndRetryReportsFailure() {
        let app = launch(arguments: ["--ui-testing-read-only-store", "--ui-testing-uncached-store"])
        let failure = app.staticTexts["Unable to Prepare Your Data"]
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["fueling.add"].exists)
        XCTAssertFalse(app.tabBars.buttons["History"].exists)
        let retry = app.buttons["startup.retry"]
        XCTAssertTrue(retry.exists)
        retry.tap()
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["fueling.add"].exists)
        XCTAssertFalse(app.buttons["app.settings"].exists)
    }

    func testStoreOpenFailureKeepsEditingUnavailableAcrossRetries() {
        let app = launch(arguments: ["--ui-testing-store-open-failure"])
        let failure = app.staticTexts["Your saved data could not be opened. Please try again."]
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["fueling.add"].exists)
        XCTAssertFalse(app.buttons["app.settings"].exists)
        XCTAssertFalse(app.tabBars.buttons["History"].exists)
        app.buttons["startup.retry"].tap()
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["fueling.add"].exists)
        XCTAssertFalse(app.buttons["app.settings"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Native store-open failure and retry"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testStoreOpenRetryReachesSavedHistory() {
        let app = launch(arguments: ["--ui-testing-store-open-failure", "--ui-testing-store-open-retry"])
        XCTAssertTrue(app.buttons["startup.retry"].waitForExistence(timeout: 10))
        app.buttons["startup.retry"].tap()
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["startup.retry"].exists)
    }

    func testCSVOpenedDuringStoreFailureIsPresentedAfterRetry() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Deferred-\(UUID()).csv")
        try "date,odometer,pricePerFuelUnit,fuelAmount,totalCost\n2024-01-15,1300,3.5,10,35\n".write(
            to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let app = launch(arguments: ["--ui-testing-store-open-failure", "--ui-testing-store-open-retry"])
        XCTAssertTrue(app.buttons["startup.retry"].waitForExistence(timeout: 10))
        app.open(url)
        XCTAssertFalse(app.buttons["csv.import"].exists)
        app.buttons["startup.retry"].tap()
        XCTAssertTrue(app.buttons["csv.import"].waitForExistence(timeout: 10))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["fueling.add"].waitForExistence(timeout: 5))
    }

    func testColdCacheStartupOpensTheSavedHistory() {
        let app = launch(arguments: ["--ui-testing-uncached-store"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["startup.retry"].exists)
    }

    func testCSVOpenedFromFileImportsThroughTheOwnedWriter() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Import-\(UUID()).csv")
        let csv = """
            date,odometer,pricePerFuelUnit,fuelAmount,totalCost,fillUpType,notes
            2024-01-15,1300,3.50,10,35,full,Imported CSV note
            """
        try csv.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let app = launch()
        app.open(url)
        let importButton = app.buttons["csv.import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["1 record found"].waitForExistence(timeout: 5))
        XCTAssertFalse(importButton.isEnabled)
        app.buttons["csv.units"].tap()
        app.buttons["Miles and US Gallons"].tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: importButton)
        wait(for: [ready], timeout: 10)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "CSV import review"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        importButton.tap()
        let success = app.alerts["Import Successful"]
        XCTAssertTrue(success.waitForExistence(timeout: 10))
        XCTAssertTrue(success.staticTexts["1 record imported successfully"].exists)
        success.buttons["OK"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Imported CSV note"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Original UI note"].exists)
    }

    func testCSVRowValidationErrorIsLocalized() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Invalid-\(UUID()).csv")
        try "date,odometer,price,fuel,cost\n2024-01-15,0,3.50,10,35\n".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        for (language, locale, message) in [
            ("es", "es_ES", "Fila 2: El valor de «odómetro» debe ser un número finito mayor que cero."),
            ("zh-Hans", "zh_CN", "第 2 行：里程表读数必须是大于零的有限数值"),
        ] {
            let app = launch(arguments: ["-AppleLanguages", "(\(language))", "-AppleLocale", locale])
            app.open(url)
            XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 10), language)
        }
    }

    func testMatchingCSVRequiresAnExplicitDuplicateDecision() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Repeat-\(UUID()).csv")
        try
            "date,odometer,price,fuel,cost,fillUpType,notes\n2023-11-14T22:13:20Z,1000.123456789,3.459876543,10.123456789,35.123456789,full,Original UI note"
            .write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let app = launch()
        app.open(url)
        let button = app.buttons["csv.import"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        app.buttons["csv.units"].tap()
        app.buttons["Miles and US Gallons"].tap()
        let duplicates = app.buttons["csv.duplicates"]
        XCTAssertTrue(duplicates.waitForExistence(timeout: 10))
        XCTAssertFalse(button.isEnabled)
        if !duplicates.isHittable { app.scrollViews.firstMatch.swipeUp() }
        duplicates.tap()
        app.buttons["Skip Possible Duplicates"].tap()
        let reviewed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: button)
        wait(for: [reviewed], timeout: 5)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "CSV duplicate review"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        button.tap()
        let success = app.alerts["Import Successful"]
        XCTAssertTrue(success.waitForExistence(timeout: 10))
        XCTAssertTrue(success.staticTexts["0 records imported successfully"].exists)
        success.buttons["OK"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(app.staticTexts.matching(identifier: "Original UI note").count, 1)
        XCTAssertTrue(app.staticTexts["Original UI note"].exists)
    }

    func testCancelCSVReviewLeavesHistoryUnchanged() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Cancel-\(UUID()).csv")
        try "date,odometer,price,fuel,cost\n2024-01-15,1300,3.5,10,35".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let app = launch()
        app.open(url)
        XCTAssertTrue(app.buttons["csv.import"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["csv.import"].isEnabled)
        app.buttons["Cancel"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["Import Successful"].exists)
    }

    func testPriceAndFuelCalculateTotalAndSave() throws {
        let app = launch()
        let add = app.buttons["fueling.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let odometer = app.textFields["fueling.odometer"]
        XCTAssertTrue(odometer.waitForExistence(timeout: 5))
        odometer.tap()
        odometer.typeText("1300")
        let price = app.textFields["fueling.price"]
        price.tap()
        price.typeText("3499")
        let fuel = app.textFields["fueling.fuel"]
        fuel.tap()
        fuel.typeText("10000")
        let total = app.textFields["fueling.cost"]
        XCTAssertEqual(total.value as? String, "34.99")
        XCTAssertEqual(total.label, "Total Cost ($), calculated")
        total.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        total.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        total.typeText("31.99")
        app.buttons["Done"].tap()
        XCTAssertEqual(total.value as? String, "31.99")
        XCTAssertEqual(total.label, "Total Cost ($)")
        XCTAssertEqual(fuel.value as? String, "10.000")
        XCTAssertEqual(price.value as? String, "3.199")
        XCTAssertEqual(price.label, "Effective Price per Gallon ($), calculated")
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Fill-up Recorded!"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["$31.99"].exists)
    }

    func testNotesOnlyEditThroughHistory() throws {
        let app = launch()
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let original = app.staticTexts["Original UI note"]
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        let notes = app.descendants(matching: .any).matching(identifier: "fueling.notes").firstMatch
        if !notes.isHittable { app.swipeUp() }
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText(" reviewed")
        let expected = try XCTUnwrap(notes.value as? String)
        XCTAssertNotEqual(expected, "Original UI note")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
    }

    func testFailedNotesSaveKeepsDraftAndCancelShowsOriginalSavedValues() throws {
        let app = launch(arguments: ["--ui-testing-read-only-store"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let original = app.staticTexts["Original UI note"]
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        let notes = app.descendants(matching: .any).matching(identifier: "fueling.notes").firstMatch
        if !notes.isHittable { app.swipeUp() }
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText(" unsaved draft")
        let draft = try XCTUnwrap(notes.value as? String)
        app.buttons["Save"].tap()
        let alert = app.alerts["Unable to Save"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["OK"].tap()
        XCTAssertEqual(notes.value as? String, draft)
        app.buttons["Cancel"].tap()
        discardChanges(in: app)
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[draft].exists)
    }

    func testDeletingOneOfTwoRecordsKeepsTheRemainingHistoryVisible() {
        let app = launch(arguments: ["--ui-testing-two-records"])
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let removed = app.staticTexts["Second UI note"]
        XCTAssertTrue(removed.waitForExistence(timeout: 5))
        removed.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let alert = app.alerts["Delete Record"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete"].tap()
        let disappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: removed)
        wait(for: [disappeared], timeout: 5)
        XCTAssertTrue(app.staticTexts["Original UI note"].exists)
    }

    func testVehicleDeletionSavesTheWholeGraphOrKeepsItOnFailure() {
        for readOnly in [false, true] {
            let app = launch(
                arguments: ["--ui-testing-two-records"] + (readOnly ? ["--ui-testing-read-only-store"] : []))
            let back = app.navigationBars.buttons["My Vehicles"]
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            back.tap()
            let vehicle = app.staticTexts["UI Test Vehicle"]
            XCTAssertTrue(vehicle.waitForExistence(timeout: 5))
            vehicle.swipeLeft()
            app.buttons["Delete"].firstMatch.tap()
            let confirmation = app.alerts["Delete Vehicle"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Delete"].tap()
            if readOnly {
                let error = app.alerts["Unable to Delete"]
                XCTAssertTrue(error.waitForExistence(timeout: 5))
                error.buttons["OK"].tap()
                XCTAssertTrue(vehicle.exists)
                vehicle.tap()
                app.tabBars.buttons["History"].tap()
                XCTAssertTrue(sectionHeader("2 records", in: app).waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Original UI note"].exists)
                XCTAssertTrue(app.staticTexts["Second UI note"].exists)
            } else {
                XCTAssertTrue(app.staticTexts["Welcome to PumpTally"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["Add Your First Vehicle"].exists)
                XCTAssertFalse(vehicle.exists)
            }
            app.terminate()
        }
    }

    func testClearingHistoryKeepsVehicleAndCanSaveANewFirstRecord() {
        let app = launch(arguments: ["--ui-testing-two-records"])
        let actions = app.buttons["vehicle.actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        actions.tap()
        app.buttons["Vehicle Settings"].tap()
        let clear = app.buttons["Clear Fueling History"]
        for _ in 0..<4 where !clear.isHittable { app.swipeUp() }
        XCTAssertTrue(clear.isEnabled)
        clear.tap()
        let confirmation = app.alerts["Clear Fueling History?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Delete"].tap()
        let finalConfirmation = app.alerts["Are You Sure?"]
        XCTAssertTrue(finalConfirmation.waitForExistence(timeout: 5))
        finalConfirmation.buttons["Yes, Delete All Records"].tap()
        let success = app.alerts["History Cleared"]
        XCTAssertTrue(success.waitForExistence(timeout: 5))
        success.buttons["OK"].tap()
        XCTAssertFalse(clear.isEnabled)
        app.buttons["Cancel"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No Fueling History"].waitForExistence(timeout: 5))
        enterNewFueling(in: app, odometer: "1300")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Fill-up Recorded!"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Baseline"].exists)
        XCTAssertFalse(app.staticTexts["Partial fill-up — efficiency may be less accurate"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(sectionHeader("1 record", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Baseline"].exists)
        app.tabBars.buttons["Dashboard"].tap()
        XCTAssertTrue(app.staticTexts["Baseline"].exists)
        XCTAssertFalse(app.staticTexts["Partial fill-up"].exists)
        app.navigationBars.buttons["My Vehicles"].tap()
        XCTAssertTrue(app.staticTexts["UI Test Vehicle"].waitForExistence(timeout: 5))
    }

    func testNavigationAfterRemovingLocalCopyAndAddingFirstVehicle() {
        let app = launch()
        let back = app.navigationBars.buttons["My Vehicles"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        app.buttons["app.settings"].tap()
        let sync = app.switches["settings.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        sync.switches.firstMatch.tap()
        let remove = app.alerts.buttons["Remove Local Data"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.staticTexts["Welcome to PumpTally"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Add Your First Vehicle"].exists)

        app.buttons["Add Your First Vehicle"].tap()
        let name = app.textFields["Vehicle Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Replacement UI Vehicle")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Replacement UI Vehicle"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["My Vehicles"].tap()
        XCTAssertTrue(app.navigationBars["My Vehicles"].waitForExistence(timeout: 5))

        // Returning from a sheet must not restore the vehicle a second time.
        app.buttons["app.settings"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["My Vehicles"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Replacement UI Vehicle"].exists)
    }

    func testLegacyMeasurementsCanBeReviewedWithExplicitUnits() {
        let app = launch(arguments: ["--ui-testing-legacy-record"])
        let back = app.navigationBars.buttons["My Vehicles"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        app.buttons["app.settings"].tap()
        app.buttons["sync.recovery.units"].tap()
        let units = app.buttons["sync.review.units"]
        XCTAssertTrue(units.waitForExistence(timeout: 5))
        units.tap()
        app.buttons["Imperial"].tap()
        app.buttons["sync.review.confirm"].tap()
        let apply = app.alerts.buttons["Apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        apply.tap()
        XCTAssertTrue(app.staticTexts["No measurements need confirmation."].waitForExistence(timeout: 5))
        let settings = app.navigationBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sync.recovery.units"].exists)
        XCTAssertFalse(app.buttons["sync.recovery.diagnostics"].exists)
    }

    func testHealthySettingsDoNotOfferSyncRecoveryActions() {
        let app = launch()
        openSettings(in: app)
        XCTAssertTrue(app.switches["settings.sync"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Review Sync Changes"].exists)
        XCTAssertFalse(app.buttons["sync.recovery.units"].exists)
        XCTAssertFalse(app.buttons["sync.recovery.deletions"].exists)
        XCTAssertFalse(app.buttons["sync.recovery.diagnostics"].exists)
    }

    func testMalformedIncomingRecordOffersDiagnosticsWithoutUnitControls() {
        let app = launch(arguments: ["--ui-testing-malformed-record"])
        openSettings(in: app)
        let diagnostics = app.buttons["sync.recovery.diagnostics"]
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sync.recovery.units"].exists)
        diagnostics.tap()
        XCTAssertTrue(
            app.staticTexts["This iCloud record has missing or invalid fields. Choosing units cannot repair it."]
                .waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sync.review.units"].exists)
        XCTAssertFalse(app.buttons["sync.review.confirm"].exists)
    }

    func testPreviousDeletionActionDisappearsAfterKeepingCloudCopies() {
        let app = launch(arguments: ["--ui-testing-legacy-deletion"])
        openSettings(in: app)
        let deletions = app.buttons["sync.recovery.deletions"]
        XCTAssertTrue(deletions.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sync.recovery.units"].exists)
        deletions.tap()
        app.buttons["Review Previous Deletions"].tap()
        app.buttons["Keep iCloud Copies"].tap()
        XCTAssertTrue(app.staticTexts["No previous deletions need review."].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["sync.recovery.deletions"].exists)
    }

    func testCancelInitialSourceChoiceThenMergeKeepsTheVehicleAndRecords() {
        let app = launch()
        openSettings(in: app)
        let sync = app.switches["settings.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        sync.switches.firstMatch.tap()
        let disableAlert = app.alerts["Disable iCloud Sync?"]
        let keep = disableAlert.buttons["Keep Local Data"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        let disableScreenshot = XCTAttachment(screenshot: disableAlert.screenshot())
        disableScreenshot.name = "Standard sync confirmation"
        disableScreenshot.lifetime = .keepAlways
        add(disableScreenshot)
        keep.tap()
        XCTAssertTrue(app.staticTexts["Not Syncing"].waitForExistence(timeout: 5))
        XCTAssertEqual(sync.switches.firstMatch.value as? String, "0")

        sync.switches.firstMatch.tap()
        let sourceAlert = app.alerts["iCloud Data Found"]
        XCTAssertTrue(sourceAlert.waitForExistence(timeout: 5))
        let sourceScreenshot = XCTAttachment(screenshot: sourceAlert.screenshot())
        sourceScreenshot.name = "iCloud data source confirmation"
        sourceScreenshot.lifetime = .keepAlways
        add(sourceScreenshot)
        sourceAlert.buttons["Cancel"].tap()
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: sourceAlert)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
        XCTAssertEqual(sync.switches.firstMatch.value as? String, "0")
        sync.switches.firstMatch.tap()
        let merge = sourceAlert.buttons["Merge Both"]
        XCTAssertTrue(merge.waitForExistence(timeout: 5))
        merge.tap()
        XCTAssertTrue(app.staticTexts["Synced"].waitForExistence(timeout: 10))
        XCTAssertEqual(sync.switches.firstMatch.value as? String, "1")
        app.buttons["Done"].tap()
        app.staticTexts["UI Test Vehicle"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
    }

    func testInitialEnableWithEmptyCloudUploadsWithoutASourceDialog() {
        let app = launch(arguments: ["--ui-testing-initial-sync", "--ui-testing-empty-cloud"])
        openSettings(in: app)
        let sync = app.switches["settings.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        XCTAssertEqual(sync.switches.firstMatch.value as? String, "0")
        sync.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Synced"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Merge Both"].exists)
        XCTAssertEqual(sync.switches.firstMatch.value as? String, "1")
        app.buttons["Done"].tap()
        app.staticTexts["UI Test Vehicle"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Original UI note"].waitForExistence(timeout: 5))
    }

    private func openSettings(in app: XCUIApplication) {
        let back = app.navigationBars.buttons["My Vehicles"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        app.buttons["app.settings"].tap()
    }
}
