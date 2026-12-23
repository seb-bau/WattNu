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
        let options = app.buttons["layout.inspectionOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10), app.debugDescription)
        options.tap()
        toggleSwitch("inspection.expandAllBlocks", in: app)
        toggleSwitch("inspection.showVisitActions", in: app)
        app.buttons["Fertig"].tap()
        let building = app.staticTexts["Pumpenweg 2"]
        XCTAssertTrue(building.waitForExistence(timeout: 10), app.debugDescription)
        building.tap()
        let second = app.staticTexts["Zweite Kontrolle"]
        XCTAssertTrue(second.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Prüfplan Pumpen"].exists)
        XCTAssertTrue(app.buttons["inspection.visit.building:2"].exists)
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
        let blockAction = app.buttons["inspection.blockNotPresent.1"]
        scrollTo(blockAction, in: app)
        blockAction.tap()
        let apply = app.buttons["Übernehmen"]
        XCTAssertTrue(app.staticTexts["2 von 3 Prüfpunkten bewertet"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(wood.value as? String, "Eingeklappt")
        XCTAssertFalse(apply.exists)
        XCTAssertFalse(app.descendants(matching: .any)["inspection.notPresentReason"].exists)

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
        playground.tap()
        completeInspection(in: app)
        XCTAssertTrue(building.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(playground.exists)
    }

    @MainActor
    func testCompletionFromMapClosesTheSheetAndOpensTheRemainingSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["--list-refresh-tests", "--inspections", "--inspection-navigation"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Pumpenweg 2"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["inspections.actions.map"].tap()
        let marker = app.buttons["map.location:51.612:7.52"]
        XCTAssertTrue(marker.waitForExistence(timeout: 20), app.debugDescription)
        marker.tap()
        let first = app.staticTexts["Prüfplan Pumpen"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), app.debugDescription)
        first.tap()
        completeInspection(in: app)
        XCTAssertTrue(app.navigationBars["Pumpenweg 2"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Zweite Kontrolle"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Spielplatz Nord"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testLeavingIncompleteReviewKeepsTheInspectionOpenWithoutNotice() {
        let app = XCUIApplication()
        app.launchArguments = ["--list-refresh-tests", "--inspections", "--inspection-navigation"]
        app.launch()
        let playground = app.staticTexts["Spielplatz Nord"].firstMatch
        XCTAssertTrue(playground.waitForExistence(timeout: 10), app.debugDescription)
        playground.tap()
        XCTAssertTrue(app.navigationBars["Prüfauftrag"].waitForExistence(timeout: 5))
        let complete = app.buttons["inspection.complete"]
        scrollTo(complete, in: app)
        complete.tap()
        let back = app.buttons["Zurück zur Prüfung"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription)
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Prüfauftrag"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["inspection.completed"].exists)
    }

    @MainActor
    func testCompletionReturnsToSelectionThenToBuildingsInCurrentFolder() {
        let app = XCUIApplication()
        app.launchArguments = ["--list-refresh-tests", "--categories", "--inspection-navigation"]
        app.launch()
        let folder = app.buttons["inspection.category.2"]
        XCTAssertTrue(folder.waitForExistence(timeout: 10), app.debugDescription)
        folder.tap()
        let building = app.staticTexts["Pumpenweg 2"]
        XCTAssertTrue(building.waitForExistence(timeout: 5), app.debugDescription)
        building.tap()
        let first = app.staticTexts["Prüfplan Pumpen"]
        let second = app.staticTexts["Zweite Kontrolle"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), app.debugDescription)
        first.tap()
        completeInspection(in: app)
        XCTAssertTrue(app.navigationBars["Pumpenweg 2"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(second.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(first.exists)
        XCTAssertTrue(app.descendants(matching: .any)["inspection.completed"].waitForNonExistence(timeout: 6))

        second.tap()
        completeInspection(in: app)
        XCTAssertTrue(app.navigationBars["Pumpen"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Keine passenden Gebäude"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(building.exists)
    }

    @MainActor
    func testInspectionDefaultsHideVisitActionsAndExpandBlocksIndependently() {
        let app = XCUIApplication()
        app.launchArguments = ["--list-refresh-tests", "--inspections", "--inspection-navigation"]
        app.launch()
        let options = app.buttons["layout.inspectionOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10), app.debugDescription)
        options.tap()
        XCTAssertTrue(app.switches["inspection.categoryFolders"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["inspection.showVisitActions"].exists)
        app.buttons["Fertig"].tap()

        let building = app.staticTexts["Pumpenweg 2"]
        XCTAssertTrue(building.waitForExistence(timeout: 5))
        building.tap()
        XCTAssertTrue(app.staticTexts["Zweite Kontrolle"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["inspection.visit.building:2"].exists)
        app.navigationBars.buttons.firstMatch.tap()

        let playground = app.staticTexts["Spielplatz Nord"].firstMatch
        XCTAssertTrue(playground.waitForExistence(timeout: 5))
        playground.tap()
        let wood = app.buttons["inspection.block.1"]
        let steel = app.buttons["inspection.block.2"]
        XCTAssertTrue(wood.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(app.buttons["inspection.visit.playground:1"].exists)
        XCTAssertEqual(wood.value as? String, "Ausgeklappt")
        let woodAction = app.buttons["inspection.blockNotPresent.1"]
        scrollTo(woodAction, in: app)
        woodAction.tap()
        XCTAssertTrue(woodAction.waitForNonExistence(timeout: 5))
        XCTAssertEqual(wood.value as? String, "Eingeklappt")
        scrollTo(steel, in: app)
        XCTAssertEqual(steel.value as? String, "Ausgeklappt")
        let steelAction = app.buttons["inspection.blockNotPresent.2"]
        scrollTo(steelAction, in: app)
        steelAction.tap()
        let reason = app.descendants(matching: .any)["inspection.notPresentReason"].firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Übernehmen"].isEnabled)
        app.buttons["Abbrechen"].tap()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        XCTAssertTrue(steelAction.waitForExistence(timeout: 5))
        XCTAssertEqual(steel.value as? String, "Ausgeklappt")
        steelAction.tap()
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        reason.tap()
        reason.typeText("Abgebaut")
        app.buttons["Übernehmen"].tap()
        XCTAssertTrue(reason.waitForNonExistence(timeout: 5))
        XCTAssertTrue(steel.waitForExistence(timeout: 5))
        XCTAssertTrue(steelAction.waitForNonExistence(timeout: 5))
        XCTAssertEqual(steel.value as? String, "Eingeklappt")
        XCTAssertEqual(wood.value as? String, "Eingeklappt")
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
    private func completeInspection(in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Prüfauftrag"].waitForExistence(timeout: 5), app.debugDescription)
        let complete = app.buttons["inspection.complete"]
        scrollTo(complete, in: app)
        complete.tap()
        let confirm = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "Prüfung abschließen", "inspection.complete")
        ).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
        let notice = app.descendants(matching: .any)["inspection.completed"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(notice.label, "Prüfung abgeschlossen")
        XCTAssertTrue(app.navigationBars["Prüfauftrag"].waitForNonExistence(timeout: 5), app.debugDescription)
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
        let window = app.windows.firstMatch.frame
        for _ in 0..<5 {
            if element.isHittable && window.contains(element.frame) { return }
            let lists = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex
            lists.last?.swipeUp()
        }
        XCTAssertTrue(element.isHittable && window.contains(element.frame), app.debugDescription)
    }
}
