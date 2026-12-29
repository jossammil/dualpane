import UIKit
import XCTest

/// Panes working together: swapping, links, downloads and adding text to a note.
final class PaneInteractionUITests: XCTestCase {
    private var server: TestWebServer!
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        server = try TestWebServer(responses: [
            "/one": .page(title: "First page", body: "<p>Alphabet</p><p><a href='/two'>Second link</a></p>"),
            "/two": .page(title: "Second page", body: "<p>Betamax</p>"),
            "/files": .page(title: "Files page", body: "<p><a href='/paper.pdf'>Paper link</a></p>"),
            "/paper.pdf": .init(
                type: "application/pdf",
                headers: ["Content-Disposition: attachment; filename=\"Paper.pdf\""],
                // iOS leaves out the last letter when the selected word ends its line.
                body: Self.pdf(text: "One Gammaray two")
            )
        ])
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
    }

    override func tearDown() {
        server.stop()
        XCUIDevice.shared.orientation = .portrait
    }

    func testSwappingWebPanesKeepsEachPageWithItsAddress() {
        openPage("/one", in: "Pane A")
        openPage("/two", in: "Pane B")
        XCTAssertTrue(pane("Pane A").staticTexts["Alphabet"].waitForExistence(timeout: 20))
        XCTAssertTrue(pane("Pane B").staticTexts["Betamax"].waitForExistence(timeout: 20))
        attachScreenshot("Two web panes")

        chooseWorkspaceAction("Swap Panes")

        XCTAssertTrue(pane("Pane A").staticTexts["Betamax"].waitForExistence(timeout: 5))
        XCTAssertTrue(pane("Pane A").staticTexts["Second page"].exists, "The title must move with its page")
        XCTAssertTrue(pane("Pane B").staticTexts["Alphabet"].exists)
        XCTAssertTrue(pane("Pane B").staticTexts["First page"].exists)
    }

    func testMaximizingAndSwappingKeepTyping() {
        let editor = openNote(in: "Pane A")
        editor.tap()
        editor.typeText("Kept")
        app.buttons["Maximize Pane A"].tap()
        XCTAssertEqual(editor.value as? String, "Kept")
        editor.typeText(" typing")
        app.buttons["Restore split"].firstMatch.tap()
        chooseWorkspaceAction("Swap Panes")

        let movedEditor = pane("Pane B").textViews["Notes editor"]
        XCTAssertTrue(movedEditor.waitForExistence(timeout: 5))
        XCTAssertEqual(movedEditor.value as? String, "Kept typing")
    }

    /// On a small iPhone the keyboard leaves less height than width.
    func testKeyboardLeavesThePanesStacked() {
        let editor = openNote(in: "Pane B")
        editor.tap()
        editor.typeText("Typing")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        attachScreenshot("Typing with the keyboard open")

        XCTAssertEqual(pane("Pane A").frame.minX, pane("Pane B").frame.minX, accuracy: 1)
        XCTAssertLessThan(pane("Pane A").frame.minY, pane("Pane B").frame.minY)
        XCTAssertLessThanOrEqual(editor.frame.maxY, app.keyboards.firstMatch.frame.minY + 1, "The keyboard covers the note")
    }

    func testLinkOpensInTheOtherPane() {
        openPage("/one", in: "Pane A")
        let link = pane("Pane A").links["Second link"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.press(forDuration: 1.2)
        let openInOtherPane = app.buttons["Open in Other Pane"]
        XCTAssertTrue(openInOtherPane.waitForExistence(timeout: 5))
        openInOtherPane.tap()

        XCTAssertTrue(pane("Pane B").staticTexts["Betamax"].waitForExistence(timeout: 20))
        XCTAssertTrue(pane("Pane A").staticTexts["Alphabet"].exists)
    }

    func testSelectedWebTextIsAddedToTheNoteAndUndone() {
        openPage("/one", in: "Pane A")
        let editor = openNote(in: "Pane B")
        let word = pane("Pane A").staticTexts["Alphabet"]
        XCTAssertTrue(word.waitForExistence(timeout: 20))
        word.press(forDuration: 1.2)
        tapTextMenuItem("Add to Note")

        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        attachScreenshot("Added to note")
        let text = editor.value as? String ?? ""
        XCTAssertTrue(text.hasPrefix("> Alphabet\n\nSource: [First page](http://localhost"), text)

        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Removed from “Notes”."].waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String ?? "", "")
    }

    func testDownloadedPDFOpensNextToThePageAndCanBeQuoted() {
        openPage("/files", in: "Pane A")
        let link = pane("Pane A").links["Paper link"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        let open = app.buttons["Open in Pane B"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        XCTAssertTrue(link.exists, "A download must leave the page in place")
        open.tap()

        let word = pane("Pane B").staticTexts.matching(NSPredicate(format: "label CONTAINS 'Gammaray'")).firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 20))
        attachScreenshot("PDF from a download")

        word.press(forDuration: 1.2)
        tapTextMenuItem("Add to Note")
        app.buttons["Note in Pane A"].tap()
        let editor = pane("Pane A").textViews["Notes editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        let text = editor.value as? String ?? ""
        XCTAssertTrue(text.hasPrefix("> Gammaray\n\nSource: Paper"), text)
        XCTAssertTrue(text.contains("page 1"), text)
    }

    func testNotePreviewShowsFormattedText() {
        let editor = openNote(in: "Pane A")
        editor.tap()
        editor.typeText("# Heading\n\n- [ ] Task\n\nPlain **bold**")
        app.buttons["Preview note"].tap()

        let paneA = pane("Pane A")
        XCTAssertTrue(paneA.staticTexts["Heading"].waitForExistence(timeout: 5))
        XCTAssertTrue(paneA.staticTexts["Plain bold"].exists)
        attachScreenshot("Markdown preview")

        app.buttons["Edit note"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
    }

    // MARK: Steps

    private func pane(_ name: String) -> XCUIElement {
        app.otherElements[name].firstMatch
    }

    private func choose(_ content: String, in paneName: String) {
        let menu = app.buttons["Choose content for \(paneName)"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let item = app.buttons[content].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    private func openPage(_ path: String, in paneName: String) {
        choose("Web", in: paneName)
        let enterAddress = pane(paneName).buttons["Enter Address"]
        XCTAssertTrue(enterAddress.waitForExistence(timeout: 5))
        enterAddress.tap()
        let field = app.textFields["Website or search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(server.address(path) + "\n")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }

    private func openNote(in paneName: String) -> XCUIElement {
        choose("Notes", in: paneName)
        let editor = app.textViews["Notes editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        return editor
    }

    private func chooseWorkspaceAction(_ title: String) {
        app.buttons["Workspace actions"].tap()
        let item = app.buttons[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
    }

    /// The menu over selected text shows a few items at a time.
    private func tapTextMenuItem(_ title: String) {
        let item = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)", title,
                        XCUIElement.ElementType.menuItem.rawValue, XCUIElement.ElementType.button.rawValue)
        ).firstMatch
        for _ in 0..<4 where !item.waitForExistence(timeout: 2) {
            attachScreenshot("Text menu")
            let more = app.descendants(matching: .any).matching(
                NSPredicate(format: "label IN {'Show more items', 'Forward', 'show.next.items.menu.button'}")
            ).firstMatch
            guard more.exists else { break }
            more.tap()
        }
        XCTAssertTrue(item.exists, "“\(title)” is missing from the text menu")
        item.tap()
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private static func pdf(text: String) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 400)).pdfData { context in
            context.beginPage()
            text.draw(at: CGPoint(x: 40, y: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 26)])
        }
    }
}
