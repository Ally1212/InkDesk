import SwiftUI
import UniformTypeIdentifiers

@main
struct InkDeskApp: App {
    @AppStorage("editorZoom") private var editorZoom = 1.0
    @State private var libraryActions = LibraryActions()
    @NSApplicationDelegateAdaptor(InkDeskAppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("文档", id: "library") {
            LibraryWindow(inspirationIsland: appDelegate.inspirationIsland, libraryActions: libraryActions)
                .frame(minWidth: 1000, minHeight: 620)
        }
        .defaultSize(width: 1240, height: 770)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .newItem) {
                Button("导入 Markdown…") { libraryActions.pending = .importMarkdown }
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(appDelegate.inspirationIsland.library?.isReadOnly != false)
            }
            CommandGroup(after: .toolbar) {
                Button("记灵感") { appDelegate.inspirationIsland.open() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(appDelegate.inspirationIsland.library?.isReadOnly != false)
                Divider()
                Button("放大文档") { editorZoom = EditorZoom.stepped(editorZoom, by: 0.1) }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(EditorZoom.clamped(editorZoom) >= EditorZoom.range.upperBound)
                Button("缩小文档") { editorZoom = EditorZoom.stepped(editorZoom, by: -0.1) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(EditorZoom.clamped(editorZoom) <= EditorZoom.range.lowerBound)
                Button("恢复实际大小（100%）") { editorZoom = 1 }
                    .keyboardShortcut("0", modifiers: .command)
            }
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
                VStack(spacing: 14) {
                    Image(systemName: "folder")
                        .font(.system(size: 36))
                        .foregroundStyle(Color.inkAccent)
                    Text("选择笔记库文件夹").font(.title2.weight(.semibold))
                    Text("每篇笔记会作为 Markdown 文件保存在所选文件夹内。")
                        .foregroundStyle(.secondary)
                    if let setupError {
                        Text(setupError).foregroundStyle(.red).multilineTextAlignment(.center)
                    }
                    Button("选择文件夹…") { choosingFolder = true }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("choose-library-folder")
                }
                .padding(32)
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
    static let inkSidebar = Color(nsColor: .controlBackgroundColor)
    static let inkPaper = Color(nsColor: .textBackgroundColor)
}
