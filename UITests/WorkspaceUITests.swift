import Foundation
import XCTest

final class WorkspaceUITests: XCTestCase {
    func testInspirationCanBeEditedAndDeletionCanBeCancelledOrConfirmed() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-edit-delete-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        let island = app.buttons["inspiration-island"]
        XCTAssertTrue(island.waitForExistence(timeout: 10))
        island.click()
        let input = app.textViews["inspiration-draft"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Original inspiration")
        input.typeKey(.return, modifierFlags: [])
        app.buttons["inspiration-group"].click()
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.staticTexts["Original inspiration"].waitForExistence(timeout: 10))
        app.buttons["edit-note"].click()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.isEnabled)
        title.typeKey("a", modifierFlags: .command)
        title.typeText("Edited inspiration")
        let body = editor.textViews.firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        body.click()
        body.typeKey("a", modifierFlags: .command)
        body.typeText("Edited in the document page")
        app.terminate()
        app.launch()
        app.buttons["inspiration-group"].click()
        XCTAssertTrue(editor.staticTexts["Edited in the document page"].waitForExistence(timeout: 10))
        XCTAssertEqual(title.value as? String, "Edited inspiration")

        app.buttons["delete-note"].click()
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(editor.staticTexts["Edited in the document page"].exists)
        app.buttons["delete-note"].click()
        let confirm = app.buttons["移到废纸篓"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(app.staticTexts["还没有灵感"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons["inspiration-group"].click()
        XCTAssertTrue(app.staticTexts["还没有灵感"].waitForExistence(timeout: 10))
    }

    func testWorkspaceZoomIsIndependentAndSurvivesRelaunch() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-workspace-zoom-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchArguments += ["-editorZoom", "1.0"]
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        let workspaceZoom = app.descendants(matching: .any).matching(identifier: "workspace-zoom").firstMatch
        XCTAssertTrue(workspaceZoom.waitForExistence(timeout: 10))
        let title = app.textFields["note-title"].value as? String
        workspaceZoom.click()
        app.menuItems["80%"].click()
        XCTAssertEqual(workspaceZoom.value as? String, "80%")
        let editorZoom = app.descendants(matching: .any).matching(identifier: "editor-zoom").firstMatch
        XCTAssertEqual(editorZoom.value as? String, "100%")
        XCTAssertEqual(app.textFields["note-title"].value as? String, title)
        app.terminate()
        app.launch()
        XCTAssertTrue(workspaceZoom.waitForExistence(timeout: 10))
        XCTAssertEqual(workspaceZoom.value as? String, "80%")
        workspaceZoom.click()
        app.menuItems["150%"].click()
        XCTAssertEqual(workspaceZoom.value as? String, "150%")
        XCTAssertTrue(app.textFields["note-search"].isHittable)
        XCTAssertTrue(app.buttons["export-markdown-archive"].isHittable)
        workspaceZoom.click()
        app.menuItems["缩小侧栏与列表"].click()
        XCTAssertEqual(workspaceZoom.value as? String, "140%")
        workspaceZoom.click()
        app.menuItems["恢复侧栏与列表大小（100%）"].click()
        XCTAssertEqual(workspaceZoom.value as? String, "100%")
    }

    func testCompactSidebarHidesSecondaryActionsAndCanCollapseGroups() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-sidebar-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchArguments += ["-sidebarGroupsExpanded", "YES"]
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["all-documents"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["inspiration-group"].exists)
        XCTAssertFalse(app.buttons["今日日记"].exists)
        XCTAssertFalse(app.buttons["管理模板"].exists)
        XCTAssertTrue(app.buttons["export-markdown-archive"].exists)
        XCTAssertTrue(app.buttons["写作"].exists)
        app.buttons["toggle-groups"].click()
        XCTAssertFalse(app.buttons["写作"].exists)
        app.buttons["toggle-groups"].click()
        XCTAssertTrue(app.buttons["写作"].exists)
        app.descendants(matching: .any).matching(identifier: "sidebar-more").firstMatch.click()
        XCTAssertTrue(app.menuItems["今日日记"].exists)
        XCTAssertTrue(app.menuItems["导入 Markdown"].exists)
        XCTAssertTrue(app.menuItems["管理模板"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    func testInspirationIslandSavesWhenTheMainWindowTakesFocus() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-inspiration-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }

        let island = app.buttons["inspiration-island"]
        XCTAssertTrue(island.waitForExistence(timeout: 10))
        island.click()
        let input = app.textViews["inspiration-draft"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Captured from the island")
        app.buttons["inspiration-group"].click()
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.staticTexts["Captured from the island"].waitForExistence(timeout: 10))
        XCTAssertTrue(island.exists)
        XCTAssertFalse(input.exists)

        let documents = folder.appendingPathComponent("Markdown/灵感", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil)
        let bodies = try files.map { try String(contentsOf: $0, encoding: .utf8) }
        XCTAssertEqual(bodies.filter { $0.contains("> Captured from the island") }.count, 1)
    }

    func testZoomControlsAdjustTheDocumentWithoutChangingContent() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-zoom-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchArguments += ["-editorZoom", "1.0"]
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.staticTexts["新建和编辑"].waitForExistence(timeout: 10))
        let title = app.textFields["note-title"].value as? String
        let zoom = app.descendants(matching: .any).matching(identifier: "editor-zoom").firstMatch
        XCTAssertTrue(zoom.waitForExistence(timeout: 5))
        XCTAssertEqual(zoom.value as? String, "100%")

        app.buttons["zoom-in"].click()
        XCTAssertEqual(zoom.value as? String, "110%")
        app.buttons["zoom-out"].click()
        XCTAssertEqual(zoom.value as? String, "100%")
        zoom.click()
        app.menuItems["150%"].click()
        XCTAssertEqual(zoom.value as? String, "150%")
        XCTAssertEqual(app.textFields["note-title"].value as? String, title)
        XCTAssertTrue(editor.staticTexts["新建和编辑"].exists)

        app.typeKey("0", modifierFlags: .command)
        XCTAssertEqual(zoom.value as? String, "100%")
        XCTAssertTrue(app.buttons["export-markdown-archive"].isEnabled)
    }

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

        app.descendants(matching: .any).matching(identifier: "sidebar-more").firstMatch.click()
        app.menuItems["管理模板"].click()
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

        app.descendants(matching: .any).matching(identifier: "sidebar-more").firstMatch.click()
        app.menuItems["今日日记"].click()
        XCTAssertTrue(app.webViews.firstMatch.staticTexts["明日计划"].waitForExistence(timeout: 10))
        let diaryTitle = app.textFields["note-title"].value as? String
        app.descendants(matching: .any).matching(identifier: "sidebar-more").firstMatch.click()
        app.menuItems["今日日记"].click()
        XCTAssertEqual(app.textFields["note-title"].value as? String, diaryTitle)
    }
}
