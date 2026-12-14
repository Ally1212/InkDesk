import SwiftUI

@main
struct InkDeskApp: App {
    @State private var library: Library

    init() {
        let environment = ProcessInfo.processInfo.environment
        let appSupport = URL.applicationSupportDirectory.appendingPathComponent("InkDesk", isDirectory: true)
        let libraryFolder = environment["XCTestConfigurationFilePath"] == nil
            ? appSupport : URL.temporaryDirectory.appendingPathComponent("InkDeskTests-\(UUID())")
        let location = environment["INKDESK_LIBRARY_PATH"].map { URL(fileURLWithPath: $0) }
            ?? libraryFolder.appendingPathComponent("Library.json")
        _library = State(initialValue: Library(location: location))
    }

    var body: some Scene {
        Window("墨笺", id: "library") {
            Workspace(library: library)
                .frame(minWidth: 1000, minHeight: 620)
        }
        .defaultSize(width: 1240, height: 770)
        .windowToolbarStyle(.unified)
    }
}

extension Color {
    static let inkAccent = Color(red: 0.25, green: 0.48, blue: 0.40)
    static let inkSidebar = Color(nsColor: .controlBackgroundColor)
    static let inkPaper = Color(nsColor: .textBackgroundColor)
}
