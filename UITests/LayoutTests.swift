// SPDX-License-Identifier: GPL-3.0-or-later
// Checks that controls are on screen, big enough to tap and not on top of each other. CI runs this on several iPhones.
import XCTest

final class LayoutTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ args: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-offline", "YES", "-resetData", "YES"] + args
        app.launch()
    }

    private func check(_ names: [String], file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.windows.firstMatch.frame
        var frames: [(String, CGRect)] = []
        for name in names {
            let button = app.buttons[name].firstMatch
            guard button.waitForExistence(timeout: 20) else { XCTFail("\(name) is missing", file: file, line: line); continue }
            let f = button.frame
            XCTAssertTrue(button.isHittable, "\(name) can't be tapped, \(f) in \(screen)", file: file, line: line)
            XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(f), "\(name) is cut off, \(f) in \(screen)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(min(f.width, f.height), 43.5, "\(name) is too small, \(f)", file: file, line: line)
            for (other, g) in frames where f.insetBy(dx: 1, dy: 1).intersects(g) {
                XCTFail("\(name) \(f) overlaps \(other) \(g)", file: file, line: line)
            }
            frames.append((name, f))
        }
    }

    private func turnSideways() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let wide = NSPredicate { _, _ in window.frame.width > window.frame.height }
        wait(for: [XCTNSPredicateExpectation(predicate: wide, object: nil)], timeout: 10)
        sleep(1)
    }

    private func turnUpright() {
        XCUIDevice.shared.orientation = .portrait
        let window = app.windows.firstMatch
        let tall = NSPredicate { _, _ in window.frame.width < window.frame.height }
        wait(for: [XCTNSPredicateExpectation(predicate: tall, object: nil)], timeout: 10)
        sleep(1)
    }

    /// The same words are on the button that opened the question, so pick the one in front.
    private func confirm(_ name: String) {
        sleep(1)
        let button = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(button, "no \(name) to confirm")
        button?.tap()
    }

    private func tap(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[name].firstMatch
        guard button.waitForExistence(timeout: 20) else { return XCTFail("\(name) is missing, found \(app.buttons.allElementsBoundByIndex.map(\.label))", file: file, line: line) }
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    func testHome() {
        launch("-sampleTrips", "YES")
        let names = ["Search or paste a map link", "Trips", "Settings", "Centre map on me"]
        check(names)
        turnSideways()
        check(["Search or paste a map link", "Settings", "Centre map on me"])
    }

    func testRiding() {
        launch("-fakeRoute", "YES")
        let names = ["Settings", "Trips", "Mute voice", "Centre map on me", "End route"]
        check(names)
        let turn = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Take exit 2'")).firstMatch
        let card = app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Take exit 2'")).firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 5) || card.exists, "exit number is missing")
        turnSideways()
        check(names)
        tap("Settings")
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 10))
    }

    func testTripReplayAndExport() {
        launch("-sampleTrips", "YES", "-screen", "trips")
        let trip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fort Aguada'")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 20))
        trip.tap()
        check(["Back to trips", "Delete trip"])
        tap("Replay ride")
        check(["Back to trip", "Start", "Pause"])
        turnSideways()
        check(["Back to trip"])
        turnUpright()
        tap("Back to trip")
        tap("Export GPX")
        XCTAssertTrue(app.buttons["Share file"].waitForExistence(timeout: 10))
        tap("Close")
        tap("Back to trips")
        trip.tap()
        tap("Delete trip")
        confirm("Delete trip")
        XCTAssertTrue(app.staticTexts["2 rides in all"].waitForExistence(timeout: 10))
    }

    func testBikes() {
        launch("-screen", "settings")
        let bikes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bikes'")).firstMatch
        XCTAssertTrue(bikes.waitForExistence(timeout: 20))
        bikes.tap()
        check(["Back to settings", "My bike, riding now", "Edit My bike", "Add a bike"])
        tap("Add a bike")
        let name = app.textFields["Bike name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Add bike"].isEnabled, "a bike needs a name")
        name.tap()
        name.typeText("Black Hunter\n")
        tap("Add bike")
        tap("Ride Black Hunter")
        check(["Ride My bike", "Black Hunter, riding now", "Edit Black Hunter"])
        tap("Edit Black Hunter")
        tap("Delete bike")
        confirm("Delete bike")
        check(["My bike, riding now"])
        XCTAssertFalse(app.buttons["Edit Black Hunter"].exists)
    }

    func testPodDisplay() {
        launch("-screen", "settings")
        tap("Pod display")
        check(["Back to settings", "Compass", "Clock"])
        XCTAssertTrue(app.buttons["Compass"].isSelected)
        tap("Clock")
        XCTAssertTrue(app.buttons["Clock"].isSelected)
    }
}
