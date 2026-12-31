//
//  ButtonTests.swift
//  HomesteadUITests
//
//  The app with a hand on the mouse and another on the keys. What the plans
//  are like is tested in the packages, without a Mac; here it is only that
//  each thing on screen does what it says.
//

import XCTest

final class ButtonTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() { app.terminate() }

    /// In a demonstration nothing of the user's is read or written.
    private func open(_ template: String, _ more: String...) {
        app.launchArguments = ["-demo", "YES", "-template", template, "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ApplePersistenceIgnoreState", "YES"] + more
        app.launch()
        XCTAssert(app.windows.firstMatch.waitForExistence(timeout: 30))
    }

    /// Until there is a plan there is nothing to add to.
    private func waitForPlan() {
        let add = app.buttons["add"].firstMatch
        XCTAssert(add.waitForExistence(timeout: 30))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: add)], timeout: 60)
        XCTAssert(app.webViews.firstMatch.waitForExistence(timeout: 30))
        // The page draws once it has the plan.
        Thread.sleep(forTimeInterval: 4)
    }

    private var selected: XCUIElement { app.staticTexts["selected"].firstMatch }

    private func openPalette(for text: String) {
        app.buttons["add"].firstMatch.click()
        let search = app.textFields["palette-search"].firstMatch
        XCTAssert(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText(text)
    }

    func testAPlanFromAFewWords() {
        open("none")
        let words = app.descendants(matching: .any)["description"].firstMatch
        XCTAssert(words.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["make-plan"].firstMatch.isEnabled)
        words.click()
        words.typeText("A quarter acre by a river, a family of 3, a garden, a sauna and a garage")
        XCTAssert(app.descendants(matching: .any)["understood"].firstMatch.waitForExistence(timeout: 10), "nothing is said of what was understood")
        app.buttons["make-plan"].firstMatch.click()
        waitForPlan()
        XCTAssertFalse(selected.exists)
    }

    func testAddingUndoingAndDeleting() {
        open("family")
        waitForPlan()
        openPalette(for: "gazebo")
        app.descendants(matching: .any)["palette-gazebo"].firstMatch.click()
        XCTAssert(selected.waitForExistence(timeout: 10))
        XCTAssertEqual(selected.value as? String ?? selected.label, "Gazebo")
        app.typeKey("z", modifierFlags: .command)
        XCTAssert(selected.waitForNonExistence(timeout: 10))
        app.typeKey("z", modifierFlags: [.command, .shift])

        openPalette(for: "shed\n")
        XCTAssert(selected.waitForExistence(timeout: 10))
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssert(selected.waitForNonExistence(timeout: 10))
    }

    /// Out of the list and onto the ground, with the mouse.
    func testDraggingOntoThePlan() {
        open("farm")
        waitForPlan()
        app.typeKey("t", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 3)
        openPalette(for: "gazebo")
        let thing = app.descendants(matching: .any)["palette-gazebo"].firstMatch
        XCTAssert(thing.waitForExistence(timeout: 10))
        let ground = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        thing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.4, thenDragTo: ground, withVelocity: .slow, thenHoldForDuration: 0.6)
        XCTAssert(selected.waitForExistence(timeout: 10), "nothing was let go on the plan")
        XCTAssertEqual(selected.value as? String ?? selected.label, "Gazebo")
    }

    func testPickingInTheViewWithTheMouse() {
        open("family")
        waitForPlan()
        app.typeKey("t", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 3)
        // From above the plot fills the view, and something is under one of these.
        for (x, y) in [(0.5, 0.5), (0.4, 0.5), (0.6, 0.5), (0.5, 0.35), (0.4, 0.35), (0.6, 0.35), (0.5, 0.65)] where !selected.exists {
            app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).click()
            _ = selected.waitForExistence(timeout: 2)
        }
        XCTAssert(selected.exists, "no click in the view picked anything")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssert(selected.waitForNonExistence(timeout: 5))
    }

    /// The arrows move what is selected, and it is one step to undo.
    func testMovingByTheArrows() {
        open("family")
        waitForPlan()
        openPalette(for: "shed\n")
        XCTAssert(selected.waitForExistence(timeout: 10))
        let undo = app.buttons["Undo"].firstMatch
        XCTAssert(undo.isEnabled)
        for _ in 0..<4 { app.typeKey(.leftArrow, modifierFlags: []) }
        Thread.sleep(forTimeInterval: 2)
        XCTAssert(selected.exists, "the arrows let go of it")
        app.typeKey("z", modifierFlags: .command)
        // Moved back, and still there: only the next step takes it away.
        XCTAssert(selected.waitForExistence(timeout: 5))
        app.typeKey("z", modifierFlags: .command)
        XCTAssert(selected.waitForNonExistence(timeout: 10), "the arrows did not move it")
    }

    /// Out to a file of its own and back: the steps taken since are not there.
    func testSavingAndOpening() {
        open("family")
        waitForPlan()
        let folder = "/tmp/homestead-\(UUID().uuidString.prefix(8))"
        XCTAssertNoThrow(try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true))
        app.typeKey("s", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 3)
        app.typeKey("g", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 2)
        app.typeText(folder + "\n")
        Thread.sleep(forTimeInterval: 2)
        app.typeKey(.return, modifierFlags: [])
        Thread.sleep(forTimeInterval: 3)
        let saved = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        XCTAssertEqual(saved.count, 1, "nothing was saved")
        guard let name = saved.first else { return }
        XCTAssert(name.hasSuffix(".homestead"), name)
        openPalette(for: "shed\n")
        XCTAssert(app.buttons["Undo"].firstMatch.isEnabled)
        app.typeKey("o", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 3)
        app.typeKey("g", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 2)
        app.typeText(folder + "/" + name + "\n")
        Thread.sleep(forTimeInterval: 2)
        app.typeKey(.return, modifierFlags: [])
        let isBack = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: app.buttons["Undo"].firstMatch)
        wait(for: [isBack], timeout: 15)
        XCTAssert(app.buttons["Overview"].exists || app.radioButtons["Overview"].firstMatch.exists)
    }

    func testAPlotDrawnCornerByCorner() {
        open("family", "-sheet", "paper")
        let sheet = app.sheets.firstMatch
        XCTAssert(sheet.waitForExistence(timeout: 30))
        sheet.buttons["Start over"].click()
        let use = sheet.buttons["Use this plot"]
        XCTAssertFalse(use.isEnabled)
        let paper = sheet.coordinate(withNormalizedOffset: .zero)
        let size = sheet.frame.size
        for (x, y) in [(0.12, 0.2), (0.55, 0.2), (0.55, 0.75), (0.12, 0.7)] {
            paper.withOffset(CGVector(dx: size.width * x, dy: size.height * y)).click()
            Thread.sleep(forTimeInterval: 0.6)
        }
        // The first corner again finishes it.
        paper.withOffset(CGVector(dx: size.width * 0.12, dy: size.height * 0.2)).click()
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: use)], timeout: 10)
        use.click()
        XCTAssert(sheet.waitForNonExistence(timeout: 20))
        waitForPlan()
    }

    /// A block of the land register, and one plot found in it by its number.
    func testAPlotOutOfAFile() {
        open("family", "-sheet", "paper")
        let sheet = app.sheets.firstMatch
        XCTAssert(sheet.waitForExistence(timeout: 30))
        sheet.buttons["Open a file with the corners…"].firstMatch.click()
        Thread.sleep(forTimeInterval: 3)
        app.typeKey("g", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 2)
        app.typeText(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Block.xml").path + "\n")
        Thread.sleep(forTimeInterval: 2)
        app.typeKey(.return, modifierFlags: [])
        let number = app.textFields["plot-number"].firstMatch
        XCTAssert(number.waitForExistence(timeout: 20), "the file was not read")
        number.click()
        number.typeText("46\n")
        // 26 by 40 metres, and no other is.
        let area = app.textFields.matching(NSPredicate(format: "value == '11194'")).firstMatch
        XCTAssert(area.waitForExistence(timeout: 10), "another plot was taken")
        XCTAssert(app.staticTexts["Московская область, Одинцовский район, д. Липки, ул. Лесная, 7"].firstMatch.exists)
        app.buttons["Use this plot"].firstMatch.click()
        XCTAssert(sheet.waitForNonExistence(timeout: 20))
        waitForPlan()
    }

    func testThePanelsAndTheWindows() {
        open("family")
        waitForPlan()
        for name in ["Cost", "Services", "Overview"] { app.radioButtons[name].firstMatch.click() }
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssert(app.radioButtons["Overview"].firstMatch.waitForNonExistence(timeout: 10))
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssert(app.radioButtons["Overview"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("/", modifierFlags: .command)
        XCTAssert(app.staticTexts["Looking round"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("w", modifierFlags: .command)
        app.typeKey("k", modifierFlags: .command)
        XCTAssert(app.sheets.firstMatch.waitForExistence(timeout: 10))
    }
}
