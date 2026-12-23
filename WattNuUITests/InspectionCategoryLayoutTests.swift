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
        let map = app.buttons["inspections.actions.map"]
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
    func testBuildingWithOneAreaExpandsAndSinglePlaygroundOpensDirectly() {
        let app = XCUIApplication()
        app.launchArguments = ["--list-refresh-tests", "--inspections", "--inspection-navigation"]
        app.launch()
        let building = app.staticTexts["Pumpenweg 2"]
        XCTAssertTrue(building.waitForExistence(timeout: 10), app.debugDescription)
        building.tap()
        let second = app.staticTexts["Zweite Kontrolle"]
        XCTAssertTrue(second.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Prüfplan Pumpen"].exists)
        app.staticTexts["Haus / Allgemeinbereiche"].tap()
        XCTAssertTrue(second.waitForNonExistence(timeout: 5), app.debugDescription)
        app.navigationBars.buttons.firstMatch.tap()

        let playground = app.staticTexts["Spielplatz Nord"].firstMatch
        XCTAssertTrue(playground.waitForExistence(timeout: 5), app.debugDescription)
        playground.tap()
        XCTAssertTrue(app.navigationBars["Prüfauftrag"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.buttons["inspection.visit.playground:1"].waitForExistence(timeout: 5))
        let wood = app.buttons["inspection.block.1"]
        scrollTo(wood, in: app)
        XCTAssertEqual(app.staticTexts.matching(identifier: "A · Doppel-Schaukel").count, 1)
        XCTAssertEqual(wood.value as? String, "Eingeklappt")
        wood.tap()
        let blockAction = app.buttons["Alle nicht vorhanden"]
        scrollTo(blockAction, in: app)
        blockAction.tap()
        let apply = app.buttons["Übernehmen"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        XCTAssertTrue(apply.isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["inspection.notPresentReason"].exists)
        app.buttons["Abbrechen"].tap()

        let device = app.buttons["inspection.equipmentNotPresent.1"]
        XCTAssertTrue(device.waitForExistence(timeout: 5))
        if !device.isHittable { app.swipeDown() }
        device.tap()
        let reason = app.descendants(matching: .any)["inspection.notPresentReason"].firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(apply.isEnabled)
        reason.tap()
        reason.typeText("Abgebaut")
        apply.tap()
        let replace = app.buttons["Bewertungen ersetzen"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5), app.debugDescription)
        replace.tap()
        XCTAssertTrue(device.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["3 von 3 Prüfpunkten bewertet"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(building.waitForExistence(timeout: 5))
    }

    @MainActor
    func testNotPresentActionIsOnlyVisibleWhenAllowedByTheTemplate() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--inspection-action-tests"]
        app.launch()
        let action = app.buttons["inspection.notPresent.7"]
        XCTAssertTrue(app.switches["layout.allowsNotPresent"].waitForExistence(timeout: 10))
        XCTAssertFalse(action.exists)
        XCTAssertFalse(app.staticTexts["Von der Prüfvorlage nicht zugelassen."].exists)
        toggleSwitch("layout.allowsNotPresent", in: app)
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertTrue(action.isEnabled)
        action.tap()
        XCTAssertTrue(app.staticTexts["Ausgewählt: 1"].waitForExistence(timeout: 5))
        toggleSwitch("layout.allowsNotPresent", in: app)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: action)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed, app.debugDescription)
    }

    @MainActor
    private func toggleSwitch(_ identifier: String, in app: XCUIApplication) {
        let toggle = app.switches[identifier]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    }

    @MainActor
    private func openFilters(in app: XCUIApplication) {
        let filter = app.buttons["inspections.actions.filter"]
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
