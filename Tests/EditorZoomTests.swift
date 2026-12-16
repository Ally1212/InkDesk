import AppKit
import WebKit
import XCTest
@testable import InkDesk

final class EditorZoomTests: XCTestCase {
    @MainActor
    func testNativeZoomCommandsHaveKeyboardShortcuts() throws {
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let items = menu.items.compactMap(\.submenu).flatMap(\.items)
        let shortcuts = [("放大文档", "+"), ("缩小文档", "-"), ("恢复实际大小（100%）", "0")]
        for (title, shortcut) in shortcuts {
            let item = try XCTUnwrap(items.first { $0.title == title })
            XCTAssertEqual(item.keyEquivalent, shortcut)
            XCTAssertTrue(item.keyEquivalentModifierMask.contains(.command))
        }
    }

    func testZoomClampsInvalidValuesAndStepsAtLimits() {
        XCTAssertEqual(EditorZoom.clamped(0.1), 0.5)
        XCTAssertEqual(EditorZoom.clamped(3), 2)
        XCTAssertEqual(EditorZoom.clamped(1.25), 1.25)
        XCTAssertEqual(EditorZoom.clamped(.nan), 1)
        XCTAssertEqual(EditorZoom.clamped(.infinity), 1)
        XCTAssertEqual(EditorZoom.clamped(-.infinity), 1)
        XCTAssertEqual(EditorZoom.stepped(1, by: 0.1), 1.1)
        XCTAssertEqual(EditorZoom.stepped(1.1, by: -0.1), 1)
        XCTAssertEqual(EditorZoom.stepped(0.75, by: 0.1), 0.85)
        XCTAssertEqual(EditorZoom.stepped(0.5, by: -0.1), 0.5)
        XCTAssertEqual(EditorZoom.stepped(2, by: 0.1), 2)
    }

    @MainActor
    func testEditorZoomChangesPresentationWithoutReplacingMarkdown() {
        let source = "# 原始内容\r\n\r\n- [x] 保留正文\r\n"
        var changes: [String] = []
        let editor = WysiwygEditor(text: source, editable: true, zoom: 1.25,
                                   onChange: { changes.append($0) }, onSelection: { _ in })
        let coordinator = editor.makeCoordinator()
        let webView = coordinator.makeWebView()
        defer { webView.configuration.userContentController.removeScriptMessageHandler(forName: "wenyeEditor") }
        let bootstrap = webView.configuration.userContentController.userScripts.first?.source

        XCTAssertEqual(webView.pageZoom, 1.25)
        coordinator.update(text: source, editable: true, zoom: 1.5)
        XCTAssertEqual(webView.pageZoom, 1.5)
        coordinator.update(text: source, editable: true, zoom: 0.1)
        XCTAssertEqual(webView.pageZoom, 0.5)
        coordinator.update(text: source, editable: true, zoom: 3)
        XCTAssertEqual(webView.pageZoom, 2)
        XCTAssertEqual(webView.configuration.userContentController.userScripts.first?.source, bootstrap)
        XCTAssertTrue(changes.isEmpty)
    }
}
