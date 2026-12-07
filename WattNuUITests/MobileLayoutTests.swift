import XCTest
import UIKit

final class MobileLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testActionsAndSortingRemainReachableAfterRotation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--layout-tests"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let menu = app.buttons["layout.actions"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10))
            XCTAssertTrue(menu.isHittable)
            XCTAssertGreaterThanOrEqual(menu.frame.width, 44)
            XCTAssertGreaterThanOrEqual(menu.frame.height, 44)
            for action in [("Auftrag erfassen", "Erfassung geöffnet"), ("Filter anzeigen", "Filter geöffnet"), ("Suche anzeigen", "Suche geöffnet"), ("Aktualisieren", "Aktualisiert")] {
                menu.tap()
                let button = app.buttons[action.0]
                XCTAssertTrue(button.waitForExistence(timeout: 5))
                XCTAssertTrue(button.isHittable)
                button.tap()
                XCTAssertTrue(app.staticTexts[action.1].waitForExistence(timeout: 5))
            }
            menu.tap()
            app.buttons["Karte anzeigen"].tap()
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
            XCTAssertLessThan(app.otherElements["commissions.filterHeader"].frame.height, 110)
            app.buttons["Freie Zeit bearbeiten"].tap()
            XCTAssertTrue(app.staticTexts["Bearbeitung geöffnet"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["Löschung angefordert"].exists)
            app.buttons["Freie Zeit löschen"].tap()
            XCTAssertTrue(app.staticTexts["Löschung angefordert"].waitForExistence(timeout: 5))
        }
    }

    @MainActor
    func testMenuRemainsReachableWithLargeText() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--layout-tests", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let menu = app.buttons["layout.actions"]
            XCTAssertTrue(menu.waitForExistence(timeout: 10))
            XCTAssertTrue(menu.isHittable)
            menu.tap()
            let refresh = app.buttons["Aktualisieren"]
            if !refresh.isHittable { app.swipeUp() }
            XCTAssertTrue(refresh.isHittable)
            refresh.tap()
            XCTAssertTrue(app.staticTexts["Aktualisiert"].waitForExistence(timeout: 5))
        }
    }
}
