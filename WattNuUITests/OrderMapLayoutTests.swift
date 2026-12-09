import XCTest
import UIKit

final class OrderMapLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTwoThousandInspectionsClusterAndMapControlsRemainUsableAfterRotation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--map-tests"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.staticTexts["Prüfungen: 2000"].waitForExistence(timeout: 20), app.debugDescription)
        let cluster = app.descendants(matching: .any).matching(identifier: "map.cluster").firstMatch
        XCTAssertTrue(cluster.waitForExistence(timeout: 15), app.debugDescription)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let location = app.buttons["map.userLocation"]
            let overview = app.buttons["map.overview"]
            XCTAssertTrue(location.waitForExistence(timeout: 5))
            XCTAssertTrue(location.isHittable)
            XCTAssertTrue(overview.isHittable)
            overview.tap()
            XCTAssertTrue(app.staticTexts["Prüfungen: 2000"].exists)
        }
        app.segmentedControls["map.displayMode"].buttons["Aufträge"].tap()
        XCTAssertTrue(app.staticTexts["Aufträge: 10"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Prüfungen: 0"].exists)
        app.segmentedControls["map.displayMode"].buttons["Beides"].tap()
        XCTAssertTrue(app.staticTexts["Prüfungen: 2000"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Aufträge: 10"].exists)
    }

    @MainActor
    func testBackendMapPointKeepsItsDetailsAndDirections() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--map-tests"]
        app.launch()
        let point = app.descendants(matching: .any).matching(identifier: "map.point.7").firstMatch
        XCTAssertTrue(point.waitForExistence(timeout: 20), app.debugDescription)
        point.tap()
        XCTAssertTrue(app.staticTexts["Zwei Ladepunkte"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.links["Route anzeigen"].exists || app.buttons["Route anzeigen"].exists)
        app.buttons["Schließen"].tap()
        XCTAssertTrue(app.buttons["map.overview"].waitForExistence(timeout: 5))
    }
}
