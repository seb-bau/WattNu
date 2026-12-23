import XCTest
import UIKit

final class OrderMapLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMapControlsRemainUsableAfterRotationAndContentChanges() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--map-tests"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.staticTexts["Prüfungen: 40"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.staticTexts["map.commissionCount"].exists)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let location = app.buttons["map.userLocation"]
            let overview = app.buttons["map.overview"]
            XCTAssertTrue(location.waitForExistence(timeout: 5))
            XCTAssertTrue(location.isHittable)
            XCTAssertTrue(overview.isHittable)
            overview.tap()
            XCTAssertTrue(app.staticTexts["Prüfungen: 40"].exists)
        }
        app.segmentedControls["map.displayMode"].buttons["Aufträge"].tap()
        XCTAssertTrue(app.staticTexts["Aufträge: 10"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["map.inspectionCount"].exists)
        app.segmentedControls["map.displayMode"].buttons["Alles"].tap()
        XCTAssertTrue(app.staticTexts["Prüfungen: 40"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Aufträge: 10"].exists)
    }

    @MainActor
    func testSharedMarkerOpensDefaultNavigationOnceForItsPosition() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--map-tests", "--map-point-details"]
        app.launch()
        let allButton = app.segmentedControls["map.displayMode"].buttons["Alles"]
        XCTAssertTrue(allButton.waitForExistence(timeout: 10))
        allButton.tap()
        XCTAssertTrue(app.staticTexts["Aufträge: 10"].waitForExistence(timeout: 5))
        let marker = app.buttons["map.location:51.61:7.52"]
        XCTAssertTrue(marker.waitForExistence(timeout: 20), app.debugDescription)
        marker.tap()
        XCTAssertTrue(app.navigationBars["Einträge auf der Karte"].waitForExistence(timeout: 5))
        try checkNavigation(in: app, destination: "51.61,7.52", schemes: ["geo-navigation"])
    }

    @MainActor
    func testBackendMapPointKeepsItsDetailsAndFallsBackToAppleMaps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--map-tests", "--map-point-details", "--map-navigation-fallback"]
        app.launch()
        let point = app.buttons["map.point.7"]
        let modes = app.segmentedControls["map.displayMode"]
        XCTAssertTrue(app.staticTexts["Prüfungen: 1"].waitForExistence(timeout: 10))
        XCTAssertFalse(point.exists)
        for mode in ["Aufträge", "Prüfungen"] {
            modes.buttons["Alles"].tap()
            XCTAssertTrue(point.waitForExistence(timeout: 10), app.debugDescription)
            modes.buttons[mode].tap()
            XCTAssertTrue(point.waitForNonExistence(timeout: 5), app.debugDescription)
        }
        modes.buttons["Alles"].tap()
        XCTAssertTrue(point.waitForExistence(timeout: 20), app.debugDescription)
        point.tap()
        XCTAssertTrue(app.staticTexts["Zwei Ladepunkte"].waitForExistence(timeout: 5), app.debugDescription)
        try checkNavigation(in: app, destination: "51.6109,7.5219", schemes: ["geo-navigation", "https"])
    }

    @MainActor
    private func checkNavigation(in app: XCUIApplication, destination: String, schemes: [String]) throws {
        let button = app.buttons["map.navigate"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.buttons.matching(identifier: "map.navigate").count, 1)
        XCTAssertEqual(button.label, "Navigation starten")
        XCTAssertTrue(button.isHittable)
        button.tap()
        app.buttons["Schließen"].tap()
        XCTAssertTrue(app.buttons["map.overview"].waitForExistence(timeout: 5))
        let requests = app.staticTexts["map.navigationRequests"]
        XCTAssertTrue(requests.waitForExistence(timeout: 5), app.debugDescription)
        let value = try XCTUnwrap(requests.value as? String)
        let urls = try value.components(separatedBy: "\n").map { try XCTUnwrap(URLComponents(string: $0)) }
        XCTAssertEqual(urls.compactMap(\.scheme), schemes)
        for url in urls {
            XCTAssertEqual(url.path, "/directions")
            XCTAssertEqual(url.queryItems, [URLQueryItem(name: "destination", value: destination)])
            if url.scheme == "https" { XCTAssertEqual(url.host, "maps.apple.com") }
        }
    }
}
