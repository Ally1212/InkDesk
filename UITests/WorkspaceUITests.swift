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

        let actions = app.descendants(matching: .any).matching(identifier: "document-actions").firstMatch
        actions.click()
        app.menuItems["删除文档…"].click()
        let cancel = app.buttons["取消"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.click()
        XCTAssertTrue(editor.staticTexts["Edited in the document page"].exists)
        actions.click()
        app.menuItems["删除文档…"].click()
        let confirm = app.buttons["移到废纸篓"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(app.staticTexts["还没有灵感"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons["inspiration-group"].click()
        XCTAssertTrue(app.staticTexts["还没有灵感"].waitForExistence(timeout: 10))
    }

    func testSettingsKeepSidebarAndDocumentZoomIndependent() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-workspace-zoom-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.textFields["note-search"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.sliders["workspace-zoom"].exists)

        app.typeKey(",", modifierFlags: .command)
        let sidebar = app.sliders["workspace-zoom"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))
        let originalDocumentZoom = app.staticTexts["editor-zoom-percent"].value as? String
        sidebar.adjust(toNormalizedSliderPosition: 1)
        sidebar.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).click()
        XCTAssertEqual(app.staticTexts["workspace-zoom-percent"].value as? String, "150%")
        XCTAssertEqual(app.staticTexts["editor-zoom-percent"].value as? String, originalDocumentZoom)
        app.buttons["workspace-zoom-reset"].click()
        XCTAssertEqual(app.staticTexts["workspace-zoom-percent"].value as? String, "100%")
    }

    func testSidebarOpensLibraryActionsInSeparateSettingsWindow() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-sidebar-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["all-documents"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["inspiration-group"].exists)
        XCTAssertFalse(app.buttons["今日日记"].exists)
        XCTAssertFalse(app.buttons["管理模板"].exists)
        XCTAssertTrue(app.buttons["export-markdown-archive"].exists)
        XCTAssertFalse(app.buttons["写作"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "group-picker").firstMatch.exists)
        XCTAssertFalse(app.buttons["move-note"].exists)
        openLibrarySettings(app)
        XCTAssertTrue(app.buttons["settings-diary"].exists)
        XCTAssertTrue(app.buttons["settings-import"].exists)
        XCTAssertTrue(app.buttons["settings-templates"].exists)
        XCTAssertTrue(app.windows["文档"].exists)
    }

    func testChatPromptManagementOpensThePromptSettingsPage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-prompt-settings-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }

        let chat = app.buttons["toggle-chat"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.click()
        let manage = app.buttons["open-prompt-settings"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        manage.click()
        XCTAssertTrue(app.buttons["add-prompt"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.sliders["editor-zoom"].exists)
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
        XCTAssertTrue(island.isHittable)
        island.click()
        let input = app.textViews["inspiration-draft"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText("Captured from the island")
        app.buttons["inspiration-group"].click()
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.staticTexts["Captured from the island"].waitForExistence(timeout: 10))
        XCTAssertTrue(island.isHittable)
        XCTAssertFalse(input.exists)

        let documents = folder.appendingPathComponent("Markdown/灵感", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil)
        let bodies = try files.map { try String(contentsOf: $0, encoding: .utf8) }
        XCTAssertEqual(bodies.filter { $0.contains("> Captured from the island") }.count, 1)
    }

    func testInspirationHoverOpensDirectlyAndClickStartsWriting() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-direct-capture-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }

        let island = app.buttons["inspiration-island"]
        let input = app.textViews["inspiration-draft"]
        let archive = app.buttons["finish-inspiration"]
        XCTAssertTrue(island.waitForExistence(timeout: 10))
        island.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2)).hover()
        island.hover()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertFalse(archive.isEnabled)
        app.buttons["begin-inspiration"].click()
        input.typeText("Continue writing here")
        XCTAssertTrue(archive.isEnabled)
        input.typeText(XCUIKeyboardKey.escape.rawValue)
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Markdown/灵感").path))

        island.click()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Continue writing here")
        input.typeText("\n")
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        let files = try FileManager.default.contentsOfDirectory(
            at: folder.appendingPathComponent("Markdown/灵感"), includingPropertiesForKeys: nil
        )
        XCTAssertEqual(files.count, 1)
        XCTAssertTrue(try String(contentsOf: XCTUnwrap(files.first), encoding: .utf8).contains("> Continue writing here"))
    }

    func testZoomCommandsFollowTheHoveredPaneAndPreserveTheSelectedNote() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-zoom-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }
        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.staticTexts["新建和编辑"].waitForExistence(timeout: 10))
        let title = app.textFields["note-title"].value as? String
        editor.hover()
        app.typeKey("0", modifierFlags: .command)
        app.typeKey("+", modifierFlags: .command)
        app.textFields["note-search"].hover()
        app.typeKey("0", modifierFlags: .command)
        app.typeKey("+", modifierFlags: .command)
        app.typeKey("+", modifierFlags: .command)
        app.buttons["toggle-chat"].click()
        let chat = app.descendants(matching: .any).matching(identifier: "chat-input").firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        chat.hover()
        app.typeKey("-", modifierFlags: .command)
        XCTAssertTrue(editor.staticTexts["新建和编辑"].exists)
        XCTAssertEqual(app.textFields["note-title"].value as? String, title)
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.sliders["editor-zoom"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["editor-zoom-percent"].value as? String, "110%")
        XCTAssertEqual(app.staticTexts["workspace-zoom-percent"].value as? String, "120%")
        app.buttons["editor-zoom-reset"].click()
        XCTAssertEqual(app.staticTexts["editor-zoom-percent"].value as? String, "100%")
        XCTAssertEqual(app.staticTexts["workspace-zoom-percent"].value as? String, "120%")
        app.buttons["workspace-zoom-reset"].click()
    }

    func testSidebarShowsTextAfterEmptyMarkdownParagraphs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.json")
        let id = UUID().uuidString
        let note: [String: Any] = ["id": id, "title": "12月18日汇报", "modified": 0,
                                   "body": "<br />\n\n<br/>\n\n## 本周进展"]
        let snapshot: [String: Any] = ["notes": [note], "groups": [], "templates": []]
        try JSONSerialization.data(withJSONObject: snapshot).write(to: location)
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = location.path
        app.launch()
        defer { app.terminate() }

        let row = app.buttons["document-\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("本周进展"))
        XCTAssertFalse(row.label.contains("<br"))
    }

    func testSidebarAndSearchKeepTheOpenDocument() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-sidebar-search-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }

        let sidebar = app.toolbars.buttons.matching(NSPredicate(
            format: "label IN %@", ["Hide Sidebar", "隐藏边栏", "隐藏侧栏"]
        )).firstMatch
        let search = app.textFields["note-search"]
        let editor = app.webViews.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        XCTAssertTrue(editor.staticTexts["新建和编辑"].waitForExistence(timeout: 8))
        XCTAssertTrue(sidebar.exists)
        let originalWidth = editor.frame.width
        sidebar.click()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(editor.frame.width, originalWidth + 150)

        app.typeKey("f", modifierFlags: [.command, .shift])
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeText("no matching document")
        XCTAssertTrue(app.staticTexts["未找到匹配文档"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["note-title"].value as? String, "开始写作")
        XCTAssertTrue(editor.staticTexts["新建和编辑"].exists)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["未找到匹配文档"].waitForNonExistence(timeout: 5))

        let documentOrigin = editor.frame.minX
        let splitter = try XCTUnwrap(app.windows["文档"].splitters.allElementsBoundByIndex.min {
            abs($0.frame.midX - documentOrigin) < abs($1.frame.midX - documentOrigin)
        })
        XCTAssertEqual(splitter.frame.midX, documentOrigin, accuracy: 4)
        let divider = splitter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let searchWidth = search.frame.width
        divider.click(forDuration: 0.1, thenDragTo: divider.withOffset(CGVector(dx: 45, dy: 0)))
        XCTAssertGreaterThan(search.frame.width, searchWidth + 20)
        XCTAssertTrue(editor.staticTexts["新建和编辑"].exists)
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

        openLibrarySettings(app)
        app.buttons["settings-templates"].click()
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

        openLibrarySettings(app)
        let newGroup = app.buttons["settings-new-group"]
        if !newGroup.isHittable {
            app.scrollViews.containing(.button, identifier: "settings-new-group").firstMatch
                .scroll(byDeltaX: 0, deltaY: -440)
        }
        newGroup.click()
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

    func testClosingChatRestoresDocumentWidth() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-chat-width-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchEnvironment["INKDESK_LIBRARY_PATH"] = folder.appendingPathComponent("Library.json").path
        app.launch()
        defer { app.terminate() }

        let editor = app.webViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let fullWidth = editor.frame.width
        XCTAssertGreaterThan(fullWidth, 400)
        let toggle = app.buttons["toggle-chat"]
        let close = app.buttons["close-chat"]
        for closeFromPanel in [true, false, true] {
            toggle.click()
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertLessThan(editor.frame.width, fullWidth - 200)
            (closeFromPanel ? close : toggle).click()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            XCTAssertEqual(editor.frame.width, fullWidth, accuracy: 2)
        }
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

        openLibrarySettings(app)
        let newGroup = app.buttons["settings-new-group"]
        if !newGroup.isHittable {
            app.scrollViews.containing(.button, identifier: "settings-new-group").firstMatch
                .scroll(byDeltaX: 0, deltaY: -440)
        }
        newGroup.click()
        let groupName = app.textFields["分组名称"]
        XCTAssertTrue(groupName.waitForExistence(timeout: 5))
        groupName.click()
        groupName.typeText("Research")
        app.buttons["保存分组"].click()
        XCTAssertTrue(app.staticTexts["document-list-summary"].label.hasPrefix("Research ·"))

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

        let scope = app.descendants(matching: .any).matching(identifier: "scope-picker").firstMatch
        XCTAssertTrue(scope.waitForExistence(timeout: 5))
        scope.click()
        app.menuItems["选中文字"].click()
        body.click()
        app.typeKey("a", modifierFlags: .command)
        let context = app.buttons["context-preview"]
        XCTAssertTrue(context.waitForExistence(timeout: 5))
        context.click()
        let payload = app.staticTexts["context-preview-payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 5))
        XCTAssertEqual(payload.value as? String ?? payload.label, "SELECTED_MARKER")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(payload.waitForNonExistence(timeout: 5))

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

        openLibrarySettings(app)
        app.buttons["settings-diary"].click()
        XCTAssertTrue(app.webViews.firstMatch.staticTexts["明日计划"].waitForExistence(timeout: 10))
        let diaryTitle = app.textFields["note-title"].value as? String
        openLibrarySettings(app)
        app.buttons["settings-diary"].click()
        XCTAssertEqual(app.textFields["note-title"].value as? String, diaryTitle)
    }

    private func openLibrarySettings(_ app: XCUIApplication) {
        app.buttons["open-settings"].click()
        let libraryTab = app.buttons["笔记库"]
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 5))
        libraryTab.click()
        XCTAssertTrue(app.buttons["settings-diary"].waitForExistence(timeout: 5))
    }

}
