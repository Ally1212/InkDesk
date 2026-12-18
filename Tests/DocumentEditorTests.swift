import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import InkDesk

final class DocumentEditorTests: XCTestCase {
    @MainActor
    func testInspirationCanBeEditedInTheWorkspaceAndReceiveNewCaptures() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-editor-\(UUID())")
        let defaultsName = "local.inkdesk.document-editor-tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: defaultsName)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let location = folder.appendingPathComponent("Library.json")
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timeline = InspirationTimeline(timestamp: timestamp, timeZone: zone)
        let group = NoteGroup(id: InspirationTimeline.groupID, name: "灵感", templateID: "blank")
        let note = Note(groupID: group.id, title: timeline.day, body: timeline.appending("原始记录", to: ""),
                        inspirationDay: timeline.day)
        try JSONEncoder().encode(LibrarySnapshot(groups: [group], notes: [note], templates: [])).write(to: location)
        let library = Library(location: location)
        defaults.set(1.0, forKey: "workspaceZoom")
        defaults.set(1.0, forKey: "editorZoom")
        let view = NSHostingView(rootView: Workspace(library: library, incomingFiles: .constant([]), groupID: group.id)
            .defaultAppStorage(defaults))
        view.frame = NSRect(x: 0, y: 0, width: 1000, height: 620)
        view.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        try await waitUntil {
            view.layoutSubtreeIfNeeded()
            return !self.descendants(of: WKWebView.self, in: view).isEmpty
        }
        let title = try XCTUnwrap(descendants(of: NSTextField.self, in: view).first { $0.placeholderString == "未命名文档" })
        XCTAssertTrue(title.isEnabled)
        XCTAssertTrue(title.isEditable)
        let webView = try XCTUnwrap(descendants(of: WKWebView.self, in: view).first)
        try await waitUntil {
            (try? await webView.evaluateJavaScript("document.querySelector('.ProseMirror')?.isContentEditable === true")) as? Bool == true
        }

        _ = try await webView.evaluateJavaScript("document.querySelector('blockquote p').textContent = '在编辑页面修改'; null;")
        try await waitUntil { library.data.notes.first?.body.contains("在编辑页面修改") == true }
        XCTAssertFalse(try XCTUnwrap(library.data.notes.first).body.contains("原始记录"))
        XCTAssertEqual(try library.captureInspiration("编辑后继续记录", at: timestamp + 20, timeZone: zone), note.id)
        try await waitUntil {
            (try? await webView.evaluateJavaScript("document.querySelector('.ProseMirror').textContent.includes('编辑后继续记录')")) as? Bool == true
        }
        _ = try await webView.evaluateJavaScript("document.querySelector('blockquote p').textContent = '再次编辑已保留'; null;")
        try await waitUntil { library.data.notes.first?.body.contains("再次编辑已保留") == true }
        let reopened = Library(location: location, openExisting: true)
        let saved = try XCTUnwrap(reopened.data.notes.first)
        XCTAssertTrue(saved.body.contains("编辑后继续记录"))
        XCTAssertTrue(saved.body.contains("再次编辑已保留"))
        XCTAssertEqual(InspirationTimeline.count(in: saved.body), 2)
        XCTAssertEqual(saved.inspirationDay, timeline.day)
        XCTAssertNil(library.storageError)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        try snapshot(view, name: "Editable inspiration workspace")

        let image: NSImage = try await withCheckedThrowingContinuation { continuation in
            webView.takeSnapshot(with: nil) { image, error in
                if let error { continuation.resume(throwing: error) }
                else if let image { continuation.resume(returning: image) }
                else { continuation.resume(throwing: CocoaError(.coderInvalidValue)) }
            }
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = "Edited daily timeline"
        attachment.lifetime = .keepAlways
        add(attachment)

        let trashed = try XCTUnwrap(library.deleteNote(note.id))
        defer { try? FileManager.default.removeItem(at: trashed) }
        try await waitUntil {
            view.layoutSubtreeIfNeeded()
            return self.descendants(of: WKWebView.self, in: view).isEmpty
        }
        XCTAssertTrue(library.data.notes.isEmpty)
        XCTAssertFalse(window.isVisible)
        try snapshot(view, name: "Empty workspace after deletion")
    }

    @MainActor
    func testListMarkersFollowFirstLineAcrossZoomLevels() async throws {
        let markdown = """
        - 这是一条会换行的长项目。\(String(repeating: "用于检查换行后的缩进。", count: 12))
          - 嵌套项目
        - 第二条

        1. 有序项目
        2. 第二个序号

        - [ ] 未完成
        - [x] 已完成
        """
        let editor = WysiwygEditor(text: markdown, editable: true, zoom: 1, onChange: { _ in }, onSelection: { _ in })
        let coordinator = editor.makeCoordinator()
        let view = coordinator.makeWebView()
        view.frame.size = CGSize(width: 450, height: 640)
        defer { WysiwygEditor.dismantleNSView(view, coordinator: coordinator) }
        try await waitUntil {
            (try? await view.evaluateJavaScript("document.querySelectorAll('.list-item').length")) as? Int == 7
        }

        for zoom in [0.75, 1, 1.2, 2] {
            view.pageZoom = zoom
            let geometry = try await view.evaluateJavaScript("""
                Array.from(document.querySelectorAll('.list-item'), item => {
                  const label = item.querySelector(':scope > .label-wrapper .label');
                  const paragraph = item.querySelector(':scope > .children > .content-dom > p');
                  const marker = (label.querySelector('svg') ?? label).getBoundingClientRect();
                  const body = paragraph.getBoundingClientRect();
                  const style = getComputedStyle(paragraph);
                  const firstLineCenter = body.top + parseFloat(style.paddingTop) + parseFloat(style.lineHeight) / 2;
                  return {
                    offset: marker.top + marker.height / 2 - firstLineCenter,
                    gap: body.left - marker.right,
                    kind: ['bullet', 'ordered', 'checked', 'unchecked'].find(kind => label.classList.contains(kind))
                  };
                })
                """)
            let items = try XCTUnwrap(geometry as? [[String: Any]])
            XCTAssertEqual(Set(items.compactMap { $0["kind"] as? String }), ["bullet", "ordered", "checked", "unchecked"])
            for item in items {
                XCTAssertEqual(try XCTUnwrap(item["offset"] as? Double), 0, accuracy: 1, "zoom \(zoom): \(item)")
                XCTAssertGreaterThan(try XCTUnwrap(item["gap"] as? Double), 0)
            }
        }
    }

    @MainActor
    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        let deadline = Date(timeIntervalSinceNow: 10)
        while Date() < deadline {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTFail("等待编辑页面更新超时")
        throw CocoaError(.coderInvalidValue)
    }

    @MainActor
    private func snapshot(_ view: NSView, name: String) throws {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let background = try XCTUnwrap(image.colorAt(x: image.pixelsWide - 10, y: 10)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(background.redComponent, 0.9)
        XCTAssertGreaterThan(background.alphaComponent, 0.9)
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let screenshots = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/document-editing-render", isDirectory: true)
        try FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        try png.write(to: screenshots.appendingPathComponent("\(name).png"))
    }

    @MainActor
    private func descendants<Subview: NSView>(of type: Subview.Type, in view: NSView) -> [Subview] {
        (view as? Subview).map { [$0] } ?? view.subviews.flatMap { descendants(of: type, in: $0) }
    }
}
