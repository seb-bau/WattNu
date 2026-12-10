import XCTest
import UIKit

final class CommissionDetailTabsTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testDefaultAndBackendOrderKeepTheSelectedTabAcrossRotation() {
        let app = XCUIApplication()
        app.launchArguments = ["--commission-tab-tests"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }

        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(app.buttons["Standardreihenfolge laden"].waitForExistence(timeout: 10))
            app.buttons["Standardreihenfolge laden"].tap()
            assertOrder(["order", "time", "infos", "photos", "materials", "history"], in: app)
            app.buttons["commission-tab-time"].tap()
            XCTAssertEqual(app.staticTexts["commission-tabs.selection"].label, "Ausgewählt: Zeit")
            app.buttons["Backend-Reihenfolge laden"].tap()
            assertOrder(["history", "infos", "order", "materials", "time", "photos"], in: app)
            XCTAssertEqual(app.staticTexts["commission-tabs.selection"].label, "Ausgewählt: Zeit")
            XCTAssertTrue(app.buttons["commission-tab-time"].isSelected)
            app.buttons["commission-tab-infos"].tap()
            XCTAssertEqual(app.staticTexts["commission-tabs.selection"].label, "Ausgewählt: Infos")
        }
    }

    @MainActor
    private func assertOrder(_ identifiers: [String], in app: XCUIApplication) {
        let buttons = identifiers.map { app.buttons["commission-tab-\($0)"] }
        for button in buttons {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable, app.debugDescription)
        }
        for index in 1..<buttons.count {
            XCTAssertLessThan(buttons[index - 1].frame.minX, buttons[index].frame.minX, app.debugDescription)
        }
    }
}
