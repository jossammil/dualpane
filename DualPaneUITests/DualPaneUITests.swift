import XCTest

final class DualPaneUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launchIsolatedApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + arguments
        app.launch()
        return app
    }

    func testLaunchShowsTwoConfigurablePanes() {
        let app = launchIsolatedApp()

        XCTAssertTrue(app.navigationBars["Untitled Workspace"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["Pane A"].exists)
        XCTAssertTrue(app.otherElements["Pane B"].exists)
        XCTAssertTrue(app.buttons["Workspaces"].exists)
    }

    func testLandscapeFullScreenHidesAndRestoresWorkspaceBar() {
        let app = launchIsolatedApp()

        XCUIDevice.shared.orientation = .landscapeLeft

        let workspaceActions = app.buttons["Workspace actions"]
        XCTAssertTrue(workspaceActions.waitForExistence(timeout: 5))
        workspaceActions.tap()

        let fullScreen = app.buttons["Full Screen"].firstMatch
        XCTAssertTrue(fullScreen.waitForExistence(timeout: 3))
        fullScreen.tap()

        let exitFullScreen = app.buttons["Exit full screen"]
        XCTAssertTrue(exitFullScreen.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Workspaces"].exists)
        let paneAContentMenu = app.buttons["Choose content for Pane A"]
        let paneBContentMenu = app.buttons["Choose content for Pane B"]
        XCTAssertLessThanOrEqual(paneAContentMenu.frame.height, 30)
        XCTAssertLessThanOrEqual(paneBContentMenu.frame.height, 30)

        let compactLayoutScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        compactLayoutScreenshot.name = "Compact landscape layout"
        compactLayoutScreenshot.lifetime = .keepAlways
        add(compactLayoutScreenshot)

        exitFullScreen.tap()
        XCTAssertTrue(workspaceActions.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(paneAContentMenu.frame.height, 32)

        XCUIDevice.shared.orientation = .portrait
    }

    func testEdgeToEdgeReachesScreenBoundsInBothOrientations() {
        let app = launchIsolatedApp()

        let exitEdgeToEdge = app.buttons["Exit edge to edge"]
        let workspaceActions = app.buttons["Workspace actions"]
        if !exitEdgeToEdge.exists {
            XCTAssertTrue(workspaceActions.waitForExistence(timeout: 5))
            workspaceActions.tap()

            let edgeToEdgeButton = app.buttons["Edge to Edge"].firstMatch
            XCTAssertTrue(edgeToEdgeButton.waitForExistence(timeout: 3))
            edgeToEdgeButton.tap()
        }

        let windowFrame = app.windows.firstMatch.frame
        let paneA = app.otherElements["Pane A"]
        let paneB = app.otherElements["Pane B"]
        XCTAssertTrue(exitEdgeToEdge.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(paneA.frame.minY, windowFrame.minY + 1)
        XCTAssertGreaterThanOrEqual(paneB.frame.maxY, windowFrame.maxY - 1)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(exitEdgeToEdge.waitForExistence(timeout: 3))
        let landscapeWindowFrame = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(paneA.frame.minX, landscapeWindowFrame.minX + 1)
        XCTAssertGreaterThanOrEqual(paneB.frame.maxX, landscapeWindowFrame.maxX - 1)

        let edgeLayoutScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        edgeLayoutScreenshot.name = "Hybrid edge-to-edge landscape"
        edgeLayoutScreenshot.lifetime = .keepAlways
        add(edgeLayoutScreenshot)

        exitEdgeToEdge.tap()
        XCUIDevice.shared.orientation = .portrait
    }

    func testNotesPaneSurvivesRotation() {
        let app = launchIsolatedApp()

        let contentMenu = app.buttons["Choose content for Pane A"]
        XCTAssertTrue(contentMenu.waitForExistence(timeout: 5))
        contentMenu.tap()
        app.buttons["Notes"].firstMatch.tap()

        let editor = app.textViews["Notes editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("Rotation-safe note")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertEqual(editor.value as? String, "Rotation-safe note")
        XCTAssertTrue(app.otherElements["Pane A"].exists)
        XCTAssertTrue(app.otherElements["Pane B"].exists)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertEqual(editor.value as? String, "Rotation-safe note")
    }

    func testSettingsOpensFromWorkspaceMenuAndList() {
        let app = launchIsolatedApp()

        let workspaceActions = app.buttons["Workspace actions"]
        XCTAssertTrue(workspaceActions.waitForExistence(timeout: 5))
        workspaceActions.tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Check for Updates"].exists)

        let settingsScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        settingsScreenshot.name = "Settings"
        settingsScreenshot.lifetime = .keepAlways
        add(settingsScreenshot)

        app.buttons["Done"].tap()
        app.buttons["Workspaces"].tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
    }

    func testNewerBuildIsAnnouncedAndExplained() {
        let app = launchIsolatedApp(arguments: ["--ui-testing-update"])

        let workspaces = app.buttons["Workspaces, update available"]
        XCTAssertTrue(workspaces.waitForExistence(timeout: 5))
        let dotScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        dotScreenshot.name = "Update dot"
        dotScreenshot.lifetime = .keepAlways
        add(dotScreenshot)

        workspaces.tap()
        let update = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Nightly build 999 is ready'")).firstMatch
        XCTAssertTrue(update.waitForExistence(timeout: 5))
        update.tap()
        XCTAssertTrue(app.staticTexts["A sample change"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Copy Download Link"].exists)
    }

    func testNotesMenuOffersFilesAppleNotesAndObsidian() {
        let app = launchIsolatedApp()

        let contentMenu = app.buttons["Choose content for Pane A"]
        XCTAssertTrue(contentMenu.waitForExistence(timeout: 5))
        contentMenu.tap()
        app.buttons["Notes"].firstMatch.tap()

        let noteActions = app.buttons["Note actions"]
        XCTAssertTrue(noteActions.waitForExistence(timeout: 3))
        noteActions.tap()

        XCTAssertTrue(app.buttons["Open Markdown or Text…"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Save a Markdown Copy…"].exists)
        XCTAssertTrue(app.buttons["Share to Apple Notes…"].exists)
        XCTAssertTrue(app.buttons["Connect Obsidian Vault…"].exists)

        let notesMenuScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        notesMenuScreenshot.name = "Notes integrations menu"
        notesMenuScreenshot.lifetime = .keepAlways
        add(notesMenuScreenshot)
    }
}
