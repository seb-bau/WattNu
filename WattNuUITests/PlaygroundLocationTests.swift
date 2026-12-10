import XCTest
import CoreGraphics

final class PlaygroundLocationTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCancelKeepsTheLocationAndExplainsTheConsequences() {
        let app = launch()
        let button = app.buttons["playground.captureLocation"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let confirm = app.buttons["Standort übernehmen"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Vorhandene Koordinaten werden ersetzt")).firstMatch.exists)
        let cancel = app.buttons["Abbrechen"]
        if cancel.exists {
            cancel.tap()
        } else {
            app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertTrue(button.isEnabled)
        XCTAssertEqual(app.staticTexts["playground.test.captureCount"].label, "Ermittlungen: 0")
        XCTAssertEqual(app.staticTexts["playground.test.saveCount"].label, "Gespeichert: 0")
    }

    @MainActor
    func testConfirmedPositionIsSavedOnceAndReported() {
        let app = launch()
        confirmLocation(in: app)
        XCTAssertTrue(app.alerts["Standort gespeichert"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertEqual(app.staticTexts["playground.test.captureCount"].label, "Ermittlungen: 1")
        XCTAssertEqual(app.staticTexts["playground.test.saveCount"].label, "Gespeichert: 1")
    }

    @MainActor
    func testDeniedLocationAndOfflineSavingKeepTheCoordinates() {
        for argument in ["--location-error", "--save-error"] {
            let app = launch(arguments: [argument])
            confirmLocation(in: app)
            XCTAssertTrue(app.alerts["Standortübernahme fehlgeschlagen"].waitForExistence(timeout: 5))
            app.alerts.buttons["OK"].tap()
            XCTAssertEqual(app.staticTexts["playground.test.saveCount"].label, "Gespeichert: 0")
            XCTAssertTrue(app.buttons["playground.captureLocation"].isEnabled)
            app.terminate()
        }
    }

    @MainActor
    private func launch(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--playground-location-tests"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func confirmLocation(in app: XCUIApplication) {
        let button = app.buttons["playground.captureLocation"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let confirm = app.buttons["Standort übernehmen"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }
}
