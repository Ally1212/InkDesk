import AppKit
import SwiftUI
import XCTest
@testable import InkDesk

final class WorkspaceNavigationTests: XCTestCase {
    @MainActor
    func testExpandedSidebarRendersTheGroupListInCompactRows() throws {
        let groups = sampleGroups()
        let size = try render(groups: groups, selected: groups[1].id, name: "Compact sidebar")
        XCTAssertTrue((180...220).contains(size.height))
    }

    @MainActor
    func testCollapsedSidebarKeepsThePrimaryDestinationsAndAddButton() throws {
        let size = try render(groups: sampleGroups(), expanded: false, name: "Collapsed sidebar")
        XCTAssertTrue((120...150).contains(size.height))
    }

    @MainActor
    func testNarrowReadOnlySidebarSupportsDarkModeAndLongNames() throws {
        let groups = [NoteGroup(name: "一段很长的分组名称不能挤坏侧栏", templateID: "blank")]
        let size = try render(groups: groups, selected: groups[0].id, width: 140, canEdit: false,
                              appearance: .darkAqua, name: "Narrow readonly dark sidebar")
        XCTAssertEqual(size.width, 160)
        XCTAssertTrue((150...190).contains(size.height))
    }

    @MainActor
    func testEmptySidebarStillOffersNavigationAndGroupCreation() throws {
        let size = try render(groups: [], name: "Empty sidebar")
        XCTAssertTrue((150...185).contains(size.height))
    }

    @MainActor
    func testNavigationScalesItsLayoutInBothDirections() throws {
        let groups = sampleGroups()
        let small = try render(groups: groups, zoom: 0.8, name: "Sidebar at 80 percent")
        let normal = try render(groups: groups, name: "Sidebar at 100 percent")
        let large = try render(groups: groups, zoom: 1.5, name: "Sidebar at 150 percent")
        XCTAssertLessThan(small.height, normal.height)
        XCTAssertGreaterThan(large.height, normal.height)
        XCTAssertGreaterThan(large.height, small.height * 1.4)
    }

    @MainActor
    func testLargeNavigationFitsNarrowDarkAndReadOnlySidebars() throws {
        let groups = [NoteGroup(name: "放大后较长的分组名称依然可用", templateID: "blank")]
        let size = try render(groups: groups, selected: groups[0].id, width: 130, canEdit: false,
                              zoom: 1.5, appearance: .darkAqua, name: "Large narrow dark sidebar")
        XCTAssertEqual(size.width, 150)
        XCTAssertLessThan(size.height, 300)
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

    private func sampleGroups() -> [NoteGroup] {
        [NoteGroup(name: "写作", templateID: "blank"), NoteGroup(name: "日记", templateID: "diary"),
         NoteGroup(id: InspirationTimeline.groupID, name: "灵感", templateID: "blank")]
    }

    @MainActor
    private func render(groups: [NoteGroup], selected: UUID? = nil, expanded: Bool = true,
                        width: CGFloat = 157, canEdit: Bool = true,
                        zoom: Double = 1,
                        appearance: NSAppearance.Name = .aqua, name: String) throws -> NSSize {
        let navigation = WorkspaceNavigation(groups: groups, selectedGroupID: selected,
                                             groupsExpanded: .constant(expanded), canEditGroups: canEdit,
                                             onSelect: { _ in }, onEdit: { _ in }, onExport: { _ in },
                                             canExport: { _ in true }, zoom: zoom)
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
