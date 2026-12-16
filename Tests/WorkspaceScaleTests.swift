import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import InkDesk

final class WorkspaceScaleTests: XCTestCase {
    func testScaleClampsInvalidSettingsAndStepsWithoutDrifting() {
        XCTAssertEqual(WorkspaceScale(zoom: 0.1).zoom, 0.8)
        XCTAssertEqual(WorkspaceScale(zoom: 3).zoom, 1.5)
        XCTAssertEqual(WorkspaceScale(zoom: .nan).zoom, 1)
        XCTAssertEqual(WorkspaceScale(zoom: .infinity).zoom, 1)
        XCTAssertEqual(WorkspaceScale(zoom: -.infinity).zoom, 1)
        XCTAssertEqual(WorkspaceScale(zoom: 1).stepped(by: 0.1), 1.1)
        XCTAssertEqual(WorkspaceScale(zoom: 1.1).stepped(by: -0.1), 1)
        XCTAssertEqual(WorkspaceScale(zoom: 1.25).stepped(by: 0.1), 1.35)
        XCTAssertEqual(WorkspaceScale(zoom: 0.8).stepped(by: -0.1), 0.8)
        XCTAssertEqual(WorkspaceScale(zoom: 1.5).stepped(by: 0.1), 1.5)
        XCTAssertEqual(WorkspaceScale(zoom: 1.25).percentage, 125)
    }

    func testFontsAndPaneLimitsUseTheSameScaleWithoutCrowdingOutTheEditor() {
        for preset in WorkspaceScale.presets {
            let scale = WorkspaceScale(zoom: preset)
            XCTAssertEqual(scale.points(13), CGFloat(13 * preset), accuracy: 0.001)
            XCTAssertEqual(scale.sidebarMaximumWidth, CGFloat(240 * preset), accuracy: 0.001)
            XCTAssertEqual(scale.listMaximumWidth, CGFloat(400 * preset), accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(scale.rowHeight, 28)
            XCTAssertGreaterThanOrEqual(scale.controlSize, 28)
            XCTAssertLessThanOrEqual(scale.sidebarMinimumWidth, scale.sidebarIdealWidth)
            XCTAssertLessThanOrEqual(scale.listMinimumWidth, scale.listIdealWidth)
            XCTAssertLessThanOrEqual(scale.sidebarMinimumWidth + scale.listMinimumWidth + 300 + 260 + 3, 1000)
        }
    }

    @MainActor
    func testWorkspaceScalePersistsAndLeavesDocumentZoomAndMarkdownUnchanged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-workspace-zoom-\(UUID())")
        let defaultsName = "local.inkdesk.workspace-zoom-tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: defaultsName)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let note = Note(title: "缩放不能改写文档", body: "# 原始内容\r\n\r\n- [x] 保留正文\r\n")
        let location = folder.appendingPathComponent("Library.json")
        try JSONEncoder().encode(LibrarySnapshot(groups: [], notes: [note], templates: [])).write(to: location)
        let library = Library(location: location)
        let document = MarkdownLibraryIndex.file(for: note.id, nextTo: location)
        let original = try Data(contentsOf: document)
        defaults.set(0.8, forKey: "workspaceZoom")
        defaults.set(0.75, forKey: "editorZoom")

        let view = NSHostingView(rootView: Workspace(library: library, incomingFiles: .constant([]))
            .defaultAppStorage(defaults))
        view.frame = NSRect(x: 0, y: 0, width: 1000, height: 620)
        view.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        settle(view)
        try assertScale(0.8, in: view)
        try attachSnapshot(view, name: "Workspace at 80 percent")

        defaults.set(1.5, forKey: "workspaceZoom")
        settle(view)
        try assertScale(1.5, in: view)
        try attachSnapshot(view, name: "Workspace at 150 percent")

        let reopened = NSHostingView(rootView: Workspace(library: library, incomingFiles: .constant([]))
            .defaultAppStorage(defaults))
        reopened.frame = view.frame
        window.contentView = reopened
        settle(reopened)
        try assertScale(1.5, in: reopened)
        XCTAssertEqual(defaults.double(forKey: "workspaceZoom"), 1.5)
        XCTAssertEqual(defaults.double(forKey: "editorZoom"), 0.75)
        XCTAssertEqual(try Data(contentsOf: document), original)
        XCTAssertEqual(library.data.notes.first?.body, note.body)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    @MainActor
    private func assertScale(_ zoom: Double, in view: NSView) throws {
        let search = try XCTUnwrap(descendants(of: NSTextField.self, in: view).first { $0.placeholderString == "搜索文档" })
        XCTAssertEqual(try XCTUnwrap(search.font).pointSize, CGFloat(13 * zoom), accuracy: 0.1)
        let editor = try XCTUnwrap(descendants(of: WKWebView.self, in: view).first)
        XCTAssertEqual(editor.pageZoom, 0.75)
        let split = try XCTUnwrap(descendants(of: NSSplitView.self, in: view).first)
        XCTAssertEqual(split.arrangedSubviews.count, 3)
        let scale = WorkspaceScale(zoom: zoom)
        split.setPosition(scale.sidebarMinimumWidth, ofDividerAt: 0)
        settle(view)
        let sidebarPane = try XCTUnwrap(split.arrangedSubviews.first)
        XCTAssertEqual(sidebarPane.bounds.width, scale.sidebarMinimumWidth, accuracy: 1)
        split.setPosition(scale.sidebarMinimumWidth + 12, ofDividerAt: 0)
        settle(view)
        XCTAssertEqual(sidebarPane.bounds.width, scale.sidebarMinimumWidth + 12, accuracy: 1)
        let editorPane = try XCTUnwrap(split.arrangedSubviews.last)
        XCTAssertGreaterThanOrEqual(editorPane.bounds.width, 299)
        XCTAssertLessThanOrEqual(split.bounds.width, 1000)
    }

    @MainActor
    private func settle(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        view.layoutSubtreeIfNeeded()
    }

    @MainActor
    private func attachSnapshot(_ view: NSView, name: String) throws {
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func descendants<Subview: NSView>(of type: Subview.Type, in view: NSView) -> [Subview] {
        (view as? Subview).map { [$0] } ?? view.subviews.flatMap { descendants(of: type, in: $0) }
    }
}
