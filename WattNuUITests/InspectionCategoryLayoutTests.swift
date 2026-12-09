import XCTest

final class InspectionCategoryLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCategoryFoldersAndFilterRemainConsistent() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--inspection-category-tests"]
        app.launch()
        let category = app.buttons["inspection.category.1"]
        XCTAssertTrue(category.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Spielplatzweg 1"].exists)
        category.tap()
        XCTAssertTrue(app.staticTexts["Spielplatzweg 1"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Pumpenweg 2"].exists)
        openFilters(in: app)
        XCTAssertFalse(app.descendants(matching: .any)["inspection.categoryFilter"].exists)
        let reset = app.buttons["Filter zurücksetzen"]
        scrollTo(reset, in: app)
        reset.tap()
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.staticTexts["Spielplatzweg 1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Pumpenweg 2"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        app.switches["layout.categoryFolders"].tap()
        XCTAssertTrue(app.staticTexts["Spielplatzweg 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pumpenweg 2"].exists)
        openFilters(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["inspection.categoryFilter"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testNotPresentRestrictionIsVisibleAndDirectActionCanBeToggled() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--inspection-action-tests"]
        app.launch()
        let action = app.buttons["inspection.notPresent.7"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertFalse(action.isEnabled)
        XCTAssertTrue(app.staticTexts["Von der Prüfvorlage nicht zugelassen."].exists)
        app.switches["layout.showsNotPresent"].tap()
        XCTAssertFalse(action.exists)
        app.switches["layout.showsNotPresent"].tap()
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        app.switches["layout.allowsNotPresent"].tap()
        XCTAssertTrue(action.isEnabled)
        XCTAssertFalse(app.staticTexts["Von der Prüfvorlage nicht zugelassen."].exists)
        action.tap()
        XCTAssertTrue(app.staticTexts["Ausgewählt: 1"].exists)
    }

    @MainActor
    private func openFilters(in app: XCUIApplication) {
        app.buttons["inspections.actions"].tap()
        let filter = app.buttons["Filter anzeigen"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.isHittable { return }
            let lists = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex
            lists.last?.swipeUp()
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
}
