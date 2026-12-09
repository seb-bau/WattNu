import XCTest
import UIKit

final class MobileLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testActionsAndSortingRemainReachableAfterRotation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--layout-tests", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            for identifier in ["create", "filter", "search", "map"] {
                let button = app.buttons["layout.actions.\(identifier)"]
                XCTAssertTrue(button.waitForExistence(timeout: 10))
                XCTAssertTrue(button.isHittable, app.debugDescription)
            }
            XCTAssertFalse(app.buttons["Aktualisieren"].exists)
            for action in [("create", "Erfassung geöffnet"), ("filter", "Filter geöffnet"), ("search", "Suche geöffnet")] {
                app.buttons["layout.actions.\(action.0)"].tap()
                XCTAssertTrue(app.staticTexts[action.1].waitForExistence(timeout: 5), app.debugDescription)
                if action.0 == "create" || action.0 == "filter" {
                    app.buttons["Schließen"].tap()
                }
            }
            app.buttons["layout.actions.map"].tap()
            XCTAssertTrue(app.staticTexts["Karte geöffnet"].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()

            let sort = app.buttons["commissions.sort"]
            XCTAssertTrue(sort.isHittable)
            sort.tap()
            let newest = app.buttons["Erstellt: neueste zuerst"]
            XCTAssertTrue(newest.waitForExistence(timeout: 5))
            newest.tap()
            XCTAssertEqual(sort.value as? String, "Erstellt: neueste zuerst")
            XCTAssertLessThan(sort.frame.height, 60)
            let count = app.staticTexts["commissions.resultCount"]
            XCTAssertTrue(count.exists)
            XCTAssertLessThan(count.frame.maxY - sort.frame.minY, 90, app.debugDescription)
            app.buttons["Freie Zeit bearbeiten"].tap()
            XCTAssertTrue(app.staticTexts["Bearbeitung geöffnet"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["Löschung angefordert"].exists)
            app.buttons["Freie Zeit löschen"].tap()
            XCTAssertTrue(app.staticTexts["Löschung angefordert"].waitForExistence(timeout: 5))
        }
    }

    @MainActor
    func testActionsRemainReachableWithLargeText() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--layout-tests", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            openAction("search", title: "Suche anzeigen", in: app)
            XCTAssertTrue(app.staticTexts["Suche geöffnet"].waitForExistence(timeout: 5))
            let sort = app.buttons["commissions.sort"]
            sort.tap()
            let newest = app.buttons["Erstellt: neueste zuerst"]
            scrollTo(newest, in: app)
            XCTAssertTrue(newest.isHittable)
            newest.tap()
            XCTAssertEqual(sort.value as? String, "Erstellt: neueste zuerst")
        }
    }

    @MainActor
    func testOnlyActionsThatDoNotFitMoveIntoOverflow() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Der native Toolbar-Überlauf wird auf dem iPad geprüft.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--layout-tests", "--overflow-actions"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(app.staticTexts["layout.message"].waitForExistence(timeout: 10))
            let visible = app.navigationBars.buttons.allElementsBoundByIndex.filter {
                $0.identifier.hasPrefix("layout.actions.") && $0.isHittable
            }
            XCTAssertGreaterThan(visible.count, 0, app.debugDescription)
            XCTAssertLessThan(visible.count, 20, app.debugDescription)
            openAction("extra.16", title: "Zusatzaktion 16", in: app)
            XCTAssertTrue(app.staticTexts["Zusatzaktion 16 geöffnet"].waitForExistence(timeout: 5))
        }
    }

    @MainActor
    private func openAction(_ identifier: String, title: String, in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["layout.message"].waitForExistence(timeout: 10))
        let button = app.buttons["layout.actions.\(identifier)"]
        if !button.exists || !button.isHittable {
            let overflow = app.navigationBars.buttons.allElementsBoundByIndex.first {
                !$0.identifier.hasPrefix("layout.actions.") && $0.isHittable
            }
            XCTAssertNotNil(overflow, app.debugDescription)
            overflow?.tap()
        }
        let action = button.exists ? button : app.buttons[title]
        scrollTo(action, in: app)
        XCTAssertTrue(action.isHittable, app.debugDescription)
        action.tap()
    }

    @MainActor
    private func scrollTo(_ button: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if button.exists && button.isHittable { return }
            let lists = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex
            guard let list = lists.last else { return }
            list.swipeUp()
        }
    }
}
