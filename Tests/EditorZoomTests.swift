import AppKit
import WebKit
import XCTest
@testable import InkDesk

final class EditorZoomTests: XCTestCase {
    @MainActor
    func testNativeZoomCommandsHaveKeyboardShortcuts() throws {
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let items = menu.items.compactMap(\.submenu).flatMap(\.items)
        let shortcuts = [("放大当前区域", "+"), ("缩小当前区域", "-"), ("恢复当前区域为 100%", "0")]
        for (title, shortcut) in shortcuts {
            let item = try XCTUnwrap(items.first { $0.title == title })
            XCTAssertEqual(item.keyEquivalent, shortcut)
            XCTAssertTrue(item.keyEquivalentModifierMask.contains(.command))
        }
    }

    @MainActor
    func testPointerRoutesZoomToVisiblePaneCoordinates() throws {
        let window = NSWindow(contentRect: CGRect(x: -860, y: 100, width: 850, height: 500),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let container = try XCTUnwrap(window.contentView)
        let sidebar = NSView(frame: CGRect(x: 0, y: 0, width: 250, height: 500))
        let document = NSView(frame: CGRect(x: 251, y: 0, width: 369, height: 500))
        container.addSubview(sidebar)
        container.addSubview(document)
        let routing = WorkspaceZoomRouting()
        routing.sidebar = sidebar
        routing.document = document
        func pointer(_ x: CGFloat) -> CGPoint {
            window.convertPoint(toScreen: CGPoint(x: x, y: 100))
        }

        XCTAssertEqual(routing.target(at: pointer(90)), .sidebar)
        XCTAssertEqual(routing.target(at: pointer(380)), .document)
        XCTAssertNil(routing.target(at: pointer(250)))
        XCTAssertNil(routing.target(at: pointer(790)))
        XCTAssertEqual(routing.target(at: pointer(-20)), .document)
        let search = NSTextField(frame: CGRect(x: 12, y: 460, width: 220, height: 24))
        sidebar.addSubview(search)
        XCTAssertTrue(window.makeFirstResponder(search))
        XCTAssertEqual(routing.target(at: pointer(-20)), .sidebar)
        XCTAssertEqual(routing.target(at: pointer(380)), .document)
        document.frame.size.width = 270
        XCTAssertNil(routing.target(at: pointer(550)))
        document.removeFromSuperview()
        XCTAssertNil(routing.target(at: pointer(380)))
        XCTAssertEqual(routing.target(at: pointer(-20)), .sidebar)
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
