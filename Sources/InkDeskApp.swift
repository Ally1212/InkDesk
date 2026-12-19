import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct InkDeskApp: App {
    @State private var libraryActions = LibraryActions()
    @NSApplicationDelegateAdaptor(InkDeskAppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("文档", id: "library") {
            LibraryWindow(inspirationIsland: appDelegate.inspirationIsland, libraryActions: libraryActions)
                .frame(minWidth: 860, minHeight: 550)
        }
        .defaultSize(width: 1240, height: 770)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            CommandGroup(after: .newItem) {
                Button("导入 Markdown…") { libraryActions.pending = .importMarkdown }
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(appDelegate.inspirationIsland.library?.isReadOnly != false)
            }
            CommandGroup(after: .toolbar) {
                Button("记灵感") { appDelegate.inspirationIsland.open() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(appDelegate.inspirationIsland.library?.isReadOnly != false)
            }
            CommandGroup(after: .textEditing) {
                Button("搜索文档…") { libraryActions.pending = .searchDocuments }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(appDelegate.inspirationIsland.library == nil)
            }
            WorkspaceZoomCommands()
        }
        Settings {
            InkDeskSettings(island: appDelegate.inspirationIsland, libraryActions: libraryActions)
        }
    }
}

private struct LibraryWindow: View {
    let inspirationIsland: InspirationIsland
    let libraryActions: LibraryActions
    @AppStorage("libraryFolder") private var libraryFolder = ""
    @State private var library: Library?
    @State private var incomingFiles: [URL] = []
    @State private var choosingFolder = false
    @State private var setupError: String?

    var body: some View {
        Group {
            if let library {
                Workspace(library: library, incomingFiles: $incomingFiles, inspirationIsland: inspirationIsland,
                          libraryActions: libraryActions)
            } else {
                ContentUnavailableView {
                    Label("选择笔记库文件夹", systemImage: "folder")
                } description: {
                    Text("文页会把笔记保存在所选文件夹里的 Markdown 子目录。")
                } actions: {
                    Button("选择文件夹…") { choosingFolder = true }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("choose-library-folder")
                    if let setupError {
                        Label(setupError, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                }
                .tint(.inkTint)
            }
        }
        .onAppear(perform: openSavedLibrary)
        .onChange(of: library?.location, initial: true) {
            if let library { inspirationIsland.attach(to: library) }
        }
        .onOpenURL { incomingFiles.append($0) }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            do {
                let folder = try result.get()
                let access = folder.startAccessingSecurityScopedResource()
                defer { if access { folder.stopAccessingSecurityScopedResource() } }
                open(folder, existing: false)
            } catch {
                setupError = error.localizedDescription
            }
        }
    }

    private func openSavedLibrary() {
        guard library == nil else { return }
        let environment = ProcessInfo.processInfo.environment
        if let override = environment["INKDESK_LIBRARY_PATH"] {
            let location = URL(fileURLWithPath: override)
            library = retainedLibrary(at: location) ?? Library(location: location)
        } else if !libraryFolder.isEmpty {
            open(URL(fileURLWithPath: libraryFolder, isDirectory: true), existing: true)
        }
    }

    private func retainedLibrary(at location: URL) -> Library? {
        guard let attached = inspirationIsland.library, attached.location == location else { return nil }
        return attached
    }

    private func open(_ folder: URL, existing: Bool) {
        let location = folder.appendingPathComponent(MarkdownLibraryIndex.fileName)
        if existing, let attached = retainedLibrary(at: location) {
            library = attached
            return
        }
        let legacy = URL.applicationSupportDirectory
            .appendingPathComponent("InkDesk", isDirectory: true)
            .appendingPathComponent("Library.json")
        let candidate = Library(location: location, migrating: libraryFolder.isEmpty ? legacy : nil, openExisting: existing,
                                requireExistingFolder: true)
        if let error = candidate.storageError {
            setupError = error
            return
        }
        libraryFolder = folder.path
        setupError = nil
        library = candidate
    }
}

extension Color {
    static let inkAccent = Color(red: 0.25, green: 0.48, blue: 0.40)
    static let inkTint = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.53, green: 0.77, blue: 0.66, alpha: 1)
        }
        return NSColor(srgbRed: 0.25, green: 0.48, blue: 0.40, alpha: 1)
    })
    static let inkSidebar = Color(nsColor: .controlBackgroundColor)
    static let inkPaper = Color(nsColor: .textBackgroundColor)
}
