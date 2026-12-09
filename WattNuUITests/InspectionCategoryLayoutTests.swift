import XCTest
import CoreGraphics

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
        app.buttons["inspections.actions"].tap()
        let map = app.buttons["Karte anzeigen"]
        XCTAssertTrue(map.waitForExistence(timeout: 5))
        map.tap()
        XCTAssertTrue(app.staticTexts["Prüfungen: 1"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["map.userLocation"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Spielplatzweg 1"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        toggleSwitch("layout.categoryFolders", in: app)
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
        toggleSwitch("layout.showsNotPresent", in: app)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: action)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed, app.debugDescription)
        toggleSwitch("layout.showsNotPresent", in: app)
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        toggleSwitch("layout.allowsNotPresent", in: app)
        XCTAssertTrue(action.isEnabled)
        XCTAssertFalse(app.staticTexts["Von der Prüfvorlage nicht zugelassen."].exists)
        action.tap()
        XCTAssertTrue(app.staticTexts["Ausgewählt: 1"].exists)
    }

    @MainActor
    private func toggleSwitch(_ identifier: String, in app: XCUIApplication) {
        let toggle = app.switches[identifier]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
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
