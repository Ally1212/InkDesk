import Foundation
import XCTest

final class WorkspaceUITests: XCTestCase {
    func testFirstLaunchRequiresSelectingALibraryFolder() {
        let app = XCUIApplication()
        app.launchArguments += ["-libraryFolder", ""]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["choose-library-folder"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["new-note"].exists)
    }

    func testCustomTemplateBecomesGroupDefault() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-template-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["新建和编辑"].waitForExistence(timeout: 5))

        app.buttons["管理模板"].click()
        let newTemplate = app.buttons["新建模板"]
        XCTAssertTrue(newTemplate.waitForExistence(timeout: 5))
        newTemplate.click()
        let templateName = app.textFields["template-name"]
        templateName.click()
        templateName.typeText("Project template")
        let templateTitle = app.textFields["template-title"]
        templateTitle.click()
        templateTitle.typeText("Project review")
        let templateBody = app.textViews["template-body"]
        templateBody.click()
        templateBody.typeText("## Agenda")
        app.buttons["保存模板"].click()
        app.buttons["关闭"].click()

        app.buttons["new-group"].click()
        let groupName = app.textFields["分组名称"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        groupName.click()
        groupName.typeText("Projects")
        let groupTemplate = app.descendants(matching: .any).matching(identifier: "group-default-template").firstMatch
        XCTAssertTrue(groupTemplate.waitForExistence(timeout: 5), app.debugDescription)
        groupTemplate.click()
        app.menuItems["Project template"].click()
        app.buttons["保存分组"].click()

        app.buttons["new-note"].click()
        XCTAssertEqual(app.textFields["note-title"].value as? String, "Project review")
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertTrue(editor.staticTexts["Agenda"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.radioButtons["预览"].exists)
        XCTAssertFalse(app.radioButtons["编辑"].exists)
    }

    func testWritesNotesAndChatsWithSelectedText() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-ui-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: fixtures.appendingPathComponent("codex").path))

        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launchEnvironment["PATH"] = "\(fixtures.path):/usr/bin:/bin"
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        app.buttons["new-group"].click()
        let groupName = app.textFields["分组名称"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        groupName.click()
        groupName.typeText("Research")
        app.buttons["保存分组"].click()
        XCTAssertTrue(app.buttons["Research"].waitForExistence(timeout: 5))

        app.buttons["new-note"].click()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeKey("a", modifierFlags: .command)
        title.typeText("PRIVATE_MARKER")

        let editor = app.webViews.firstMatch
        let body = editor.textViews.firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.click()
        body.typeText("SELECTED_MARKER")
        app.buttons["toggle-chat"].click()

        let scope = app.popUpButtons["scope-picker"]
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        scope.click()
        app.menuItems["选中文字"].click()
        body.click()
        app.typeKey("a", modifierFlags: .command)
        let context = app.buttons["context-preview"]
        XCTAssertTrue(context.waitForExistence(timeout: 5))
        context.click()
        XCTAssertTrue(app.staticTexts["SELECTED_MARKER"].waitForExistence(timeout: 5))
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])

        let input = app.descendants(matching: .any).matching(identifier: "chat-input").firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.click()
        input.typeText("Summarize selection")
        XCTAssertEqual(input.value as? String, "Summarize selection")
        XCTAssertTrue(app.buttons["发送"].isEnabled, app.debugDescription)
        input.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: .command)
        let reply = app.staticTexts["UI_AGENT_REPLY"]
        XCTAssertTrue(reply.waitForExistence(timeout: 8),
                      app.staticTexts["agent-error"].value as? String ?? app.debugDescription)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Selected text conversation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["追加到文档"].click()
        XCTAssertTrue(editor.staticTexts["UI_AGENT_REPLY"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.textFields["note-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["note-title"].value as? String, "PRIVATE_MARKER")
        let relaunchedBody = app.webViews.firstMatch
        XCTAssertTrue(relaunchedBody.waitForExistence(timeout: 10))
        XCTAssertTrue(relaunchedBody.staticTexts["UI_AGENT_REPLY"].waitForExistence(timeout: 5))

        app.buttons["今日日记"].click()
        XCTAssertTrue(app.webViews.firstMatch.staticTexts["明日计划"].waitForExistence(timeout: 10))
        let diaryTitle = app.textFields["note-title"].value as? String
        app.buttons["今日日记"].click()
        XCTAssertEqual(app.textFields["note-title"].value as? String, diaryTitle)
    }
}
