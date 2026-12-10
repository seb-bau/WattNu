import XCTest
import CoreGraphics

final class ListRefreshLayoutTests: XCTestCase {
    private let initialContentTimeout: TimeInterval = 60
    private let refreshedContentTimeout: TimeInterval = 30

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPullToRefreshLoadsNewDataInOrdersInspectionsAndCategoryFolders() throws {
        try checkRefresh(startsEmpty: false)
    }

    @MainActor
    func testEmptyOrdersInspectionsAndCategoryFoldersCanBeRefreshed() throws {
        try checkRefresh(startsEmpty: true)
    }

    @MainActor
    private func checkRefresh(startsEmpty: Bool) throws {
        for mode in ["commissions", "inspections", "categories"] {
            let app = XCUIApplication()
            app.launchArguments = ["--list-refresh-tests", "--\(mode)"] + (startsEmpty ? ["--empty-lists"] : [])
            app.launch()
            defer { app.terminate() }
            let initial = startsEmpty
                ? (mode == "commissions" ? "Keine Aufträge" : mode == "inspections" ? "Keine passenden Gebäude" : "Keine Prüfkategorien")
                : (mode == "commissions" ? "Auftrag Stand 1" : mode == "inspections" ? "Prüfstand 1" : "Kategorie Stand 1")
            let expected = mode == "commissions" ? "Auftrag Stand 2" : mode == "inspections" ? "Prüfstand 2" : "Kategorie Stand 2"
            XCTAssertTrue(app.staticTexts[initial].waitForExistence(timeout: initialContentTimeout), app.debugDescription)
            XCTAssertFalse(app.buttons["Aktualisieren"].exists)
            let requests = app.staticTexts["layout.listRequests"]
            let initialRequestCount = try XCTUnwrap(Int(requests.value as? String ?? ""))
            app.buttons["layout.updateServer"].tap()
            XCTAssertFalse(app.staticTexts[expected].exists)
            let identifier = mode == "commissions" ? "commissions.list" : mode == "inspections" ? "inspections.list" : "inspection.categories"
            let list = app.collectionViews[identifier]
            XCTAssertTrue(list.exists, app.debugDescription)
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                .press(forDuration: 0.1, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: refreshedContentTimeout), app.debugDescription)
            let refreshedRequestCount = try XCTUnwrap(Int(requests.value as? String ?? ""))
            XCTAssertGreaterThan(refreshedRequestCount, initialRequestCount)
        }
    }
}
