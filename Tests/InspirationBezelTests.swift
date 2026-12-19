import AppKit
import SwiftUI
import XCTest
@testable import InkDesk

final class InspirationBezelTests: XCTestCase {
    func testNotchedDisplayKeepsTheCameraAreaInsideTheCompactStrip() {
        let metrics = DisplayBezelMetrics(screenFrame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                           visibleFrame: NSRect(x: 0, y: 25, width: 1512, height: 923),
                                           cameraHousingSize: NSSize(width: 185, height: 34), hasCameraHousing: true)
        let frame = metrics.compactFrame()
        XCTAssertEqual(frame.maxY, metrics.screenFrame.maxY)
        XCTAssertEqual(frame.midX, metrics.screenFrame.midX)
        XCTAssertEqual(frame.height, 34)
        XCTAssertEqual(frame.width - metrics.cameraHousingSize.width, 68)
    }

    func testNonNotchedSecondaryDisplayUsesItsOwnCoordinatesAndMenuBar() {
        let metrics = DisplayBezelMetrics(screenFrame: NSRect(x: -1920, y: 180, width: 1920, height: 1080),
                                           visibleFrame: NSRect(x: -1920, y: 205, width: 1920, height: 1031),
                                           cameraHousingSize: .zero, hasCameraHousing: false)
        XCTAssertEqual(metrics.menuBarHeight, 24)
        XCTAssertEqual(metrics.compactFrame(), NSRect(x: -1016, y: 1236, width: 112, height: 24))
        XCTAssertEqual(metrics.expandedFrame().maxY, 1260)
        XCTAssertEqual(metrics.expandedFrame().midX, -960)
    }

    func testHiddenMenuBarAndSmallDisplayDoNotPushTheDrawerOffScreen() {
        let metrics = DisplayBezelMetrics(screenFrame: NSRect(x: 80, y: -120, width: 420, height: 205),
                                           visibleFrame: NSRect(x: 80, y: -120, width: 420, height: 205),
                                           cameraHousingSize: .zero, hasCameraHousing: false)
        XCTAssertEqual(metrics.compactHeight, 26)
        XCTAssertTrue(metrics.screenFrame.contains(metrics.expandedFrame()))
        XCTAssertEqual(metrics.expandedFrame().size, NSSize(width: 352, height: 154))
    }

    func testDrawerSilhouetteRetainsItsFullBoundsWhileAnimating() {
        let frame = CGRect(x: 0, y: 0, width: 468, height: 360)
        let shape = DrawerSilhouetteShape(topCornerRadius: 14, bottomCornerRadius: 26)
        XCTAssertEqual(shape.path(in: frame).boundingRect, frame)
        XCTAssertEqual(shape.inset(by: 1).path(in: frame).boundingRect, frame.insetBy(dx: 1, dy: 1))
    }

    func testIslandSilhouetteKeepsTheTopNarrowDuringExpansion() {
        for compact in [CGSize(width: 112, height: 26), CGSize(width: 252, height: 34)] {
            let canvas = CGRect(x: 0, y: 0, width: 352, height: compact.height + 128)
            var previousHeight: CGFloat = 0
            for step in 0...30 {
                let progress = CGFloat(step) / 30
                let path = IslandSilhouette(progress: progress, compactSize: compact,
                                            expandedSize: canvas.size).path(in: canvas)
                let bounds = path.boundingRect
                XCTAssertEqual(bounds.minY, canvas.minY)
                XCTAssertEqual(bounds.midX, canvas.midX, accuracy: 0.001)
                XCTAssertGreaterThan(bounds.height, previousHeight)
                let topRight = canvas.midX + compact.width / 2
                XCTAssertTrue(path.contains(CGPoint(x: topRight - 8, y: 8)))
                XCTAssertFalse(path.contains(CGPoint(x: topRight + 2, y: compact.height - 1)))
                XCTAssertFalse(path.contains(CGPoint(x: canvas.midX * 2 - topRight - 2, y: 8)))
                previousHeight = bounds.height
            }
            let open = IslandSilhouette(progress: 1, compactSize: compact,
                                        expandedSize: canvas.size).path(in: canvas)
            XCTAssertEqual(previousHeight, canvas.height, accuracy: 0.001)
            XCTAssertTrue(open.contains(CGPoint(x: canvas.maxX - 12, y: compact.height + 32)))
        }
    }

    @MainActor
    func testHoverReversalCancelsPendingCloseAndLeavesEditingOpen() async throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-hover-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let island = InspirationIsland()
        island.attach(to: Library(location: location), showsPanel: false)

        island.pointerEntered(true)
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(island.expanded)
        island.pointerEntered(false)

        island.pointerEntered(true)
        for _ in 0..<60 where !island.showsDrawer {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertTrue(island.showsDrawer)
        XCTAssertFalse(island.isEditing)

        island.pointerEntered(false)
        island.pointerEntered(true)
        try await Task.sleep(for: .milliseconds(175))
        XCTAssertTrue(island.showsDrawer)

        island.pointerEntered(false)
        island.open()
        island.draft = "保留正在输入的内容"
        try await Task.sleep(for: .milliseconds(175))
        XCTAssertTrue(island.isEditing)
        XCTAssertTrue(island.showsDrawer)
        XCTAssertEqual(island.draft, "保留正在输入的内容")

        island.dismiss()
        XCTAssertFalse(island.showsDrawer)
        XCTAssertEqual(island.draft, "保留正在输入的内容")
    }

    @MainActor
    func testExpandedCaptureRendersWithoutOpeningADesktopWindow() throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-render-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let island = InspirationIsland()
        island.attach(to: Library(location: location), showsPanel: false)
        island.open()
        island.draft = "午后想到的灵感\n每天的想法，自动整理进一篇 Markdown。"
        try render(island, name: "Wenye inspiration daily capture")
        XCTAssertTrue(island.library?.notes(in: InspirationTimeline.groupID).isEmpty == true)
    }

    @MainActor
    func testEmptyCaptureRendersItsPlaceholderWithoutCreatingADocument() throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-empty-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let island = InspirationIsland()
        island.attach(to: Library(location: location), showsPanel: false)
        island.open()
        try render(island, name: "Wenye inspiration empty state")
        XCTAssertTrue(island.finish())
        XCTAssertTrue(island.library?.notes(in: InspirationTimeline.groupID).isEmpty == true)
    }

    @MainActor
    func testFailedCaptureRendersAnErrorAndPreservesTheInput() throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-error-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.open()
        island.draft = "保存失败时，这段灵感依然留在这里。"
        try (Data(contentsOf: location) + Data("\n".utf8)).write(to: location)
        XCTAssertFalse(island.finish())
        XCTAssertNotNil(island.error)
        try render(island, name: "Wenye inspiration save error")
        XCTAssertEqual(island.draft, "保存失败时，这段灵感依然留在这里。")
    }

    @MainActor
    func testLongCaptureScrollsInsideTheCompactDrawer() throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-scroll-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let island = InspirationIsland()
        island.attach(to: Library(location: location), showsPanel: false)
        island.open()
        island.draft = String(repeating: "这段灵感包含多行文字。\n", count: 20)
        try render(island, name: "Wenye inspiration long capture", expectsScrolling: true)
    }

    @MainActor
    func testReopeningKeepsTheNativeEditorAndStartsWithAnEmptyDraft() throws {
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-island-reopen-\(UUID())/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let island = InspirationIsland()
        island.attach(to: Library(location: location), showsPanel: false)
        island.open()
        let view = NSHostingView(rootView: InspirationIslandView(island: island))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: island.expandedSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        let input = try XCTUnwrap(textEditors(in: view).first)
        XCTAssertTrue(window.firstResponder === input)
        input.insertText("新的灵感", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(island.draft, "新的灵感")

        XCTAssertTrue(island.finish())
        island.open()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        XCTAssertTrue(textEditors(in: view).first === input)
        XCTAssertTrue(window.firstResponder === input)
        XCTAssertTrue(island.draft.isEmpty)
        XCTAssertTrue(input.string.isEmpty)
        XCTAssertFalse(input.undoManager?.canUndo ?? true)
        XCTAssertFalse(window.isVisible)
    }

    @MainActor
    private func render(_ island: InspirationIsland, name: String, expectsScrolling: Bool = false) throws {
        let view = NSHostingView(rootView: InspirationIslandView(island: island))
        view.appearance = NSAppearance(named: .darkAqua)
        view.frame = NSRect(origin: .zero, size: island.expandedSize)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        view.displayIfNeeded()
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        let input = try XCTUnwrap(textEditors(in: view).first)
        XCTAssertEqual(input.string, island.draft)
        XCTAssertEqual(input.textContainerOrigin, NSPoint(x: 10, y: 8))
        XCTAssertEqual(input.textContainer?.lineFragmentPadding, 0)
        let scrollView = try XCTUnwrap(input.enclosingScrollView)
        XCTAssertTrue(scrollView.hasVerticalScroller)
        XCTAssertTrue((55...95).contains(scrollView.bounds.height))
        if expectsScrolling {
            let layout = try XCTUnwrap(input.layoutManager)
            let container = try XCTUnwrap(input.textContainer)
            layout.ensureLayout(for: container)
            XCTAssertGreaterThan(input.bounds.height, scrollView.contentSize.height)
        }
        let color = try XCTUnwrap(input.textColor?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(color.redComponent, 0.7)
        XCTAssertGreaterThan(color.greenComponent, 0.7)
        XCTAssertGreaterThan(color.blueComponent, 0.7)
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        XCTAssertEqual(view.bounds.size, island.expandedSize)
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func textEditors(in view: NSView) -> [NSTextView] {
        (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap { textEditors(in: $0) }
    }
}
