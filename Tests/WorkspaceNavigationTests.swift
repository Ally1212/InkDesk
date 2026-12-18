import AppKit
import SwiftUI
import XCTest
@testable import InkDesk

final class WorkspaceNavigationTests: XCTestCase {
    @MainActor
    func testSegmentedNavigationFitsInOneRowInADarkSidebar() throws {
        let small = try render(zoom: 0.8, name: "Sidebar at 80 percent")
        let normal = try render(name: "Segmented sidebar destinations")
        let large = try render(selected: InspirationTimeline.groupID, width: 130, zoom: 1.5,
                               appearance: .darkAqua, name: "Narrow dark sidebar")
        XCTAssertEqual(large.width, 150)
        XCTAssertTrue((54...62).contains(normal.height))
        XCTAssertLessThan(small.height, normal.height)
        XCTAssertGreaterThan(large.height, normal.height)
    }

    @MainActor
    func testWorkspaceWithManyGroupsRendersAtMinimumWindowSize() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-sidebar-many-\(UUID())")
        let defaultsName = "local.inkdesk.sidebar-tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: defaultsName)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let groups = (1...35).map { NoteGroup(name: "分组 \($0)", templateID: "blank") }
        let location = folder.appendingPathComponent("Library.json")
        try JSONEncoder().encode(LibrarySnapshot(groups: groups, notes: [], templates: [])).write(to: location)
        let library = Library(location: location)
        let view = NSHostingView(rootView: Workspace(library: library, incomingFiles: .constant([]))
            .defaultAppStorage(defaults))
        view.frame = NSRect(x: 0, y: 0, width: 1000, height: 620)
        view.appearance = NSAppearance(named: .aqua)
        try snapshot(view, name: "Minimum workspace with scrolling groups")
        XCTAssertEqual(view.bounds.size, NSSize(width: 1000, height: 620))
        XCTAssertTrue(library.data.notes.isEmpty)
    }

    @MainActor
    private func render(selected: UUID? = nil, width: CGFloat = 157, zoom: Double = 1,
                        appearance: NSAppearance.Name = .aqua, name: String) throws -> NSSize {
        let navigation = WorkspaceNavigation(selectedGroupID: selected, onSelect: { _ in },
                                             exportInspiration: nil, zoom: zoom)
        let content = NSHostingView(rootView: navigation.frame(width: width).padding(10))
        let fittingSize = content.fittingSize
        let view = NSHostingView(rootView: navigation.padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.inkSidebar).tint(.inkAccent))
        view.appearance = NSAppearance(named: appearance)
        view.frame = NSRect(x: 0, y: 0, width: width + 20, height: 340)
        try snapshot(view, name: name)
        return fittingSize
    }

    @MainActor
    private func snapshot<Content: View>(_ view: NSHostingView<Content>, name: String) throws {
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = view.appearance
        window.contentView = view
        defer { window.close() }
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
