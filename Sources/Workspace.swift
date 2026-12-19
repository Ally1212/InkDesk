import AppKit
import SwiftUI

struct Workspace: View {
    let library: Library
    @Binding var incomingFiles: [URL]
    var inspirationIsland: InspirationIsland? = nil
    var libraryActions: LibraryActions? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings
    @AppStorage("editorZoom") private var editorZoom = 1.0
    @AppStorage("workspaceZoom") private var workspaceZoom = 1.0
    @SceneStorage("showsLibrarySidebar") private var showsSidebar = true
    @State private var chat = ChatSession()
    @State private var zoomRouting = WorkspaceZoomRouting()
    @State var groupID: UUID? = nil
    @State private var noteID: UUID?
    @State private var search = ""
    @State private var requestsSearchFocus = false
    @State private var showChat = false
    @State private var selection = ""
    @State private var scope = NoteScope.document
    @State private var activeSheet: WorkspaceSheet?
    @State private var importingMarkdown = false
    @State private var exportingMarkdown = false
    @State private var markdownExport: MarkdownFile?
    @State private var markdownExportName = ""
    @State private var cleanupTask: Task<Void, Never>?
    @State private var cleanupStatus: MarkdownCleanupStatus?
    @State private var preparingArchive = false
    @State private var exportingArchive = false
    @State private var markdownArchive: MarkdownArchive?
    @State private var archiveExportName = ""
    @State private var exportedArchiveURL: URL?
    @State private var fileError: String?
    @State private var notesToDelete: [Note] = []
    @State private var documentSelection: DocumentSelection?
    @State private var deletionMessage: String?
    @FocusState private var titleFocused: Bool
    @FocusState private var searchFocused: Bool

    private var zoom: Double { EditorZoom.clamped(editorZoom) }
    private var workspaceScale: WorkspaceScale { WorkspaceScale(zoom: workspaceZoom) }
    private var viewingInspiration: Bool { groupID == InspirationTimeline.groupID }
    private var canCreateNote: Bool { !library.isReadOnly && !viewingInspiration }
    private var canEditContent: Bool { !library.isReadOnly }
    private var group: NoteGroup? { library.data.groups.first { $0.id == groupID } }
    private var note: Note? { library.data.notes.first { $0.id == noteID } }
    private var visibleNotes: [Note] { library.notes(in: groupID, matching: search) }
    private var selectedDocuments: [Note] {
        guard let documentSelection else { return [] }
        return visibleNotes.filter { documentSelection.ids.contains($0.id) }
    }
    private var context: ChatContext? {
        guard showChat else { return nil }
        let scopedGroup = group ?? library.data.groups.first { $0.id == note?.groupID }
        let notes = scope == .group ? library.data.notes : []
        return ChatContext.make(scope: scope, note: note, selection: selection, group: scopedGroup, notes: notes)
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { showsSidebar ? .all : .detailOnly },
                set: { showsSidebar = $0 != .detailOnly })
    }

    private func workspaceContent(context: ChatContext?) -> some View {
        VStack(spacing: 0) {
            if let issue = library.storageError {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle")
                    Spacer()
                    if !library.isReadOnly { Button("重试保存") { library.persist() } }
                }
                .font(.callout)
                .padding(10)
                .background(Color.orange.opacity(0.15))
            }
            NavigationSplitView(columnVisibility: sidebarVisibility) {
                sidebar
                    .background {
                        if showsSidebar {
                            WorkspaceZoomRegion(target: .sidebar, routing: zoomRouting)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) { zoomFeedback(for: .sidebar) }
                    .navigationSplitViewColumnWidth(min: workspaceScale.sidebarMinimumWidth,
                                                    ideal: workspaceScale.sidebarIdealWidth,
                                                    max: workspaceScale.sidebarMaximumWidth)
            } detail: {
                GeometryReader { geometry in
                    editor(availableWidth: geometry.size.width)
                }
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationSplitViewStyle(.balanced)
            .inspector(isPresented: $showChat) {
                ChatPane(chat: chat, scope: $scope, context: context,
                         canAppend: note != nil && canEditContent, isVisible: showChat,
                         onClose: { showChat = false }, append: appendReply,
                         openPromptSettings: { showSettings(.prompts) })
                    .inspectorColumnWidth(min: 280, ideal: 326, max: 450)
            }
        }
        .tint(.inkTint)
        .focusedSceneValue(\.workspaceZoomRouting, zoomRouting)
        .task(id: zoomRouting.feedback?.id) {
            guard let id = zoomRouting.feedback?.id else { return }
            do { try await Task.sleep(for: .seconds(1.25)) } catch { return }
            if zoomRouting.feedback?.id == id { zoomRouting.feedback = nil }
        }
    }

    private func zoomFeedback(for target: WorkspaceZoomTarget) -> some View {
        ZStack {
            if let feedback = zoomRouting.feedback, feedback.target == target {
                Text("\(target.title) \(feedback.percent)%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.primary.opacity(0.12)) }
                    .padding(10)
                    .transition(.opacity)
                    .accessibilityIdentifier("zoom-feedback")
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: zoomRouting.feedback?.target)
        .allowsHitTesting(false)
    }

    private var workspaceWithFileActions: some View {
        let context = context
        return workspaceContent(context: context)
        .toolbar {
            if !showsSidebar {
                ToolbarItem(placement: .navigation) {
                    Button("搜索文档", systemImage: "magnifyingglass") { focusLibrarySearch() }
                        .help("搜索文档（⇧⌘F）")
                        .accessibilityIdentifier("reveal-library-search")
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if let note { documentToolbar(note) }
                Button("笔记对话", systemImage: showChat ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right") {
                    showChat.toggle()
                }
                .help(showChat ? "关闭笔记对话（⇧⌘J）" : "打开笔记对话（⇧⌘J）")
                .accessibilityIdentifier("toggle-chat")
                .accessibilityAddTraits(showChat ? .isSelected : [])
                .keyboardShortcut("j", modifiers: [.command, .shift])
                Button("新建文档", systemImage: "square.and.pencil") {
                    create(library.template(for: groupID))
                }
                .accessibilityIdentifier("new-note")
                .help("新建文档（⌘N）")
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!canCreateNote)
            }
        }
        .onAppear {
            editorZoom = zoom
            workspaceZoom = workspaceScale.zoom
            if noteID == nil { showNote(visibleNotes.first?.id) }
            chat.refresh()
        }
        .onChange(of: libraryActions?.pending, initial: true) {
            guard let action = libraryActions?.pending else { return }
            libraryActions?.pending = nil
            performLibraryAction(action)
        }
        .onChange(of: incomingFiles, initial: true) { _, files in
            guard !files.isEmpty else { return }
            incomingFiles = []
            files.forEach { importMarkdown(from: $0) }
        }
        .fileImporter(isPresented: $importingMarkdown, allowedContentTypes: [MarkdownFile.contentType]) { result in
            do {
                importMarkdown(from: try result.get())
            } catch {
                fileError = error.localizedDescription
            }
        }
        .fileExporter(isPresented: $exportingMarkdown, document: markdownExport,
                      contentType: MarkdownFile.contentType, defaultFilename: markdownExportName) { result in
            if case .failure(let error) = result { fileError = error.localizedDescription }
        }
        .fileExporter(isPresented: $exportingArchive, document: markdownArchive,
                      contentType: .zip, defaultFilename: archiveExportName) { result in
            markdownArchive = nil
            switch result {
            case .success(let url): exportedArchiveURL = url
            case .failure(let error): fileError = error.localizedDescription
            }
        }
        .alert("文件操作失败", isPresented: Binding(
            get: { fileError != nil },
            set: { if !$0 { fileError = nil } }
        )) {
            Button("好") { fileError = nil }
        } message: {
            Text(fileError ?? "")
        }
    }

    var body: some View {
        workspaceWithFileActions
        .alert(notesToDelete.count > 1 ? "删除这 \(notesToDelete.count) 篇文档？" : "删除这篇文档？",
               isPresented: Binding(
            get: { !notesToDelete.isEmpty },
            set: { if !$0 { notesToDelete = [] } }
        ), presenting: notesToDelete) { items in
            Button("取消", role: .cancel) { notesToDelete = [] }
            Button("移到废纸篓", role: .destructive) { delete(items) }
                .accessibilityIdentifier("confirm-delete-note")
        } message: { items in
            if let item = items.first, items.count == 1 {
                Text(item.isInspiration
                     ? "「\(item.displayTitle)」整篇灵感文档将移到废纸篓，可从 Finder 恢复 Markdown。只删除某条灵感时，请在正文中选中对应的时间和内容后删除。"
                     : "「\(item.displayTitle)」将移到废纸篓，可从 Finder 恢复 Markdown。")
            } else {
                Text("选中的 \(items.count) 篇文档将移到废纸篓，可从 Finder 恢复 Markdown。")
            }
        }
        .onChange(of: context) { _, value in
            if showChat { chat.updateContext(value) }
        }
        .onChange(of: noteID) {
            selection = ""
            if scope == .selection { scope = .document }
        }
        .onChange(of: visibleNotes.map(\.id)) { _, ids in
            documentSelection?.restrict(to: Set(ids))
            if viewingInspiration && noteID == nil { showNote(ids.first, keepingSelection: true) }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .group(let existing):
                GroupSheet(group: existing, templates: library.templates) { name, templateID in
                    if let id = library.saveGroup(id: existing?.id, name: name, templateID: templateID) {
                        selectGroup(id)
                    }
                }
            case .templates:
                TemplateSheet(library: library)
            }
        }
        .onDisappear { cleanupTask?.cancel() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 7) {
                sidebarSearch
                WorkspaceNavigation(selectedGroupID: groupID, onSelect: selectGroup,
                                    exportInspiration: inspirationExportAction,
                                    zoom: workspaceScale.zoom)
            }
            .padding(.horizontal, 2)
            documentListHeader
            ScrollView {
                documentList.padding(.horizontal, 2)
            }
            Divider()
            if documentSelection != nil {
                selectionActions
            } else {
                sidebarActions
            }
            if let cleanupStatus {
                MarkdownCleanupStatusView(status: cleanupStatus)
                    .padding(.horizontal, workspaceScale.points(8))
            }
            if preparingArchive {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在打包 Markdown…").font(.system(size: workspaceScale.points(11)))
                }
                .padding(.horizontal, workspaceScale.points(10))
                .accessibilityIdentifier("archive-progress")
            } else if let exportedArchiveURL {
                Button("在 Finder 中查看导出") {
                    NSWorkspace.shared.activateFileViewerSelecting([exportedArchiveURL])
                }
                .font(.system(size: workspaceScale.points(11)))
                .buttonStyle(.borderless)
                .padding(.horizontal, workspaceScale.points(10))
                .help(exportedArchiveURL.path)
                .accessibilityIdentifier("reveal-markdown-archive")
            }
        }
        .padding(.horizontal, workspaceScale.points(10))
        .padding(.top, workspaceScale.points(10))
        .padding(.bottom, workspaceScale.points(8))
    }

    private var sidebarActions: some View {
        HStack(spacing: workspaceScale.points(8)) {
            Button { exportArchive() } label: {
                Label(preparingArchive ? "打包中…" : "导出", systemImage: "square.and.arrow.up")
                    .font(.system(size: workspaceScale.points(12)))
                    .frame(minHeight: max(28, workspaceScale.points(30)))
            }
            .buttonStyle(WorkspaceAccessoryStyle())
            .keyboardShortcut("e", modifiers: [.command, .shift, .option])
            .accessibilityLabel("导出全部文档")
            .accessibilityIdentifier("export-markdown-archive")
            .help("将全部笔记导出为 Markdown ZIP 压缩包")
            .disabled(preparingArchive || exportingArchive || library.data.notes.isEmpty)
            Spacer(minLength: 0)
            Button {
                runMarkdownCleanup()
            } label: {
                Image(systemName: "text.alignleft")
                    .font(.system(size: workspaceScale.points(13), weight: .medium))
                    .frame(width: workspaceScale.controlSize, height: max(28, workspaceScale.points(30)))
            }
            .buttonStyle(WorkspaceAccessoryStyle())
            .disabled(cleanupTask != nil || library.isReadOnly || library.data.notes.isEmpty)
            .accessibilityLabel("整理 Markdown")
            .accessibilityIdentifier("format-markdown-library")
            .help("快速整理笔记库中的所有 Markdown 文档")
            Button { showSettings(.display) } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: workspaceScale.points(14)))
                    .frame(width: workspaceScale.controlSize, height: max(28, workspaceScale.points(30)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(WorkspaceAccessoryStyle())
            .accessibilityLabel("设置")
            .accessibilityIdentifier("open-settings")
            .help("设置（⌘,）")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, workspaceScale.points(8))
    }

    private func showSettings(_ page: SettingsPage) {
        libraryActions?.settingsPage = page
        openSettings()
    }

    private func focusLibrarySearch() {
        if showsSidebar {
            searchFocused = true
        } else {
            requestsSearchFocus = true
            showsSidebar = true
        }
    }

    private var selectionActions: some View {
        let documents = selectedDocuments
        return HStack(spacing: 4) {
            Button("导出所选", systemImage: "square.and.arrow.up") {
                exportArchive(selection: Set(documents.map(\.id)))
            }
            .buttonStyle(WorkspaceActionStyle(emphasis: .quiet))
            .disabled(documents.isEmpty || preparingArchive || exportingArchive)
            .accessibilityIdentifier("export-selected-documents")
            Spacer(minLength: 0)
            Button(role: .destructive) {
                notesToDelete = documents
            } label: {
                Label("移到废纸篓…", systemImage: "trash")
                    .foregroundStyle(Color.red)
            }
            .buttonStyle(WorkspaceActionStyle(emphasis: .quiet))
            .disabled(documents.isEmpty || library.isReadOnly)
            .accessibilityIdentifier("trash-selected-documents")
        }
        .padding(.horizontal, workspaceScale.points(3))
    }

    private var inspirationExportAction: (() -> Void)? {
        guard !preparingArchive, !exportingArchive,
              let inspiration = library.data.groups.first(where: { $0.id == InspirationTimeline.groupID }),
              library.hasNotes(in: inspiration.id) else { return nil }
        return { exportArchive(group: inspiration) }
    }

    private var sidebarSearch: some View {
        HStack(spacing: workspaceScale.points(7)) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索文档", text: Binding(get: { search }, set: updateSearch))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit {
                    guard let match = visibleNotes.first else { return }
                    searchFocused = false
                    showNote(match.id)
                }
                .onExitCommand {
                    if search.isEmpty { searchFocused = false }
                    else { updateSearch("") }
                }
                .accessibilityLabel("搜索文档")
                .accessibilityIdentifier("note-search")
                .help("搜索文档（⇧⌘F）")
            if !search.isEmpty {
                Button { updateSearch("") } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 18, height: 18)
                }
                    .buttonStyle(WorkspaceAccessoryStyle())
                    .accessibilityLabel("清空搜索")
            }
        }
        .font(.system(size: workspaceScale.points(13)))
        .padding(workspaceScale.points(8))
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: workspaceScale.points(8)))
        .overlay {
            RoundedRectangle(cornerRadius: workspaceScale.points(7))
                .strokeBorder(Color.inkTint.opacity(searchFocused ? 0.65 : 0.08))
        }
        .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: searchFocused)
        .task(id: requestsSearchFocus) {
            guard requestsSearchFocus else { return }
            // The native sidebar attaches its focus scope during the reveal.
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            searchFocused = true
            requestsSearchFocus = false
        }
    }

    private var documentListHeader: some View {
        let notes = visibleNotes
        let count = "\(notes.count) 篇文档"
        let selectedCount = notes.count { documentSelection?.ids.contains($0.id) == true }
        return HStack(spacing: 4) {
            if documentSelection != nil {
                Text("已选 \(selectedCount) 篇")
                    .foregroundStyle(Color.inkAccent)
                    .accessibilityIdentifier("document-selection-count")
                Spacer(minLength: 0)
                Button("全选") { documentSelection?.selectAll(notes.map(\.id)) }
                    .disabled(notes.isEmpty || selectedCount == notes.count)
                    .accessibilityIdentifier("select-all-documents")
                    .padding(.trailing, 5)
                Button("完成") { documentSelection = nil }
                    .accessibilityIdentifier("finish-document-selection")
            } else {
                Text(group.map { viewingInspiration ? count : "\($0.name) · \(count)" } ?? count)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("document-list-summary")
                Spacer(minLength: 0)
                Button("多选", systemImage: "checkmark.circle") {
                    documentSelection = DocumentSelection(togglesOnClick: true)
                }
                .disabled(notes.isEmpty)
                .accessibilityIdentifier("start-document-selection")
                .help("⌘ 点击逐篇选取，⇧ 点击选取连续范围")
            }
        }
        .buttonStyle(.borderless)
        .font(.system(size: workspaceScale.points(11), weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(minHeight: workspaceScale.points(22))
    }

    private var documentList: some View {
        let notes = visibleNotes
        let selected = documentSelection.map { selection in notes.filter { selection.ids.contains($0.id) } } ?? []
        return LazyVStack(spacing: workspaceScale.points(4)) {
            if notes.isEmpty {
                Text(search.isEmpty ? "此处还没有文档" : "未找到匹配文档")
                    .font(.system(size: workspaceScale.points(13)))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, workspaceScale.points(22))
            }
            ForEach(notes) { item in
                documentRow(item, selectedDocuments: selected)
            }
        }
        .padding(.vertical, workspaceScale.points(3))
    }

    private func documentRow(_ item: Note, selectedDocuments: [Note]) -> some View {
        let selected = documentSelection?.ids.contains(item.id) ?? (noteID == item.id)
        return Button {
            activateDocument(item)
        } label: {
            HStack(spacing: workspaceScale.points(8)) {
                if documentSelection != nil {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: workspaceScale.points(15)))
                        .foregroundStyle(selected ? Color.inkAccent : .secondary)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: workspaceScale.points(4)) {
                    HStack(spacing: workspaceScale.points(6)) {
                        if item.isInspiration {
                            Image(systemName: "lightbulb")
                                .font(.system(size: workspaceScale.points(10), weight: .semibold))
                                .foregroundStyle(Color.inkAccent)
                                .accessibilityHidden(true)
                        }
                        Text(item.displayTitle)
                            .font(.system(size: workspaceScale.points(13), weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 3)
                        Text(item.modified.formatted(.dateTime.month().day().locale(Locale(identifier: "zh-Hans-CN"))))
                            .font(.system(size: workspaceScale.points(10)))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Text(item.sidebarPreview)
                        .font(.system(size: workspaceScale.points(11)))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, workspaceScale.points(10))
            .padding(.vertical, workspaceScale.points(8))
            .contentShape(Rectangle())
        }
        .buttonStyle(InkRowStyle(selected: selected, radius: workspaceScale.points(8)))
        .accessibilityIdentifier("document-\(item.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu { documentMenu(item, selected: selectedDocuments) }
    }

    @ViewBuilder
    private func documentMenu(_ item: Note, selected: [Note]) -> some View {
        if selected.count > 1 && selected.contains(where: { $0.id == item.id }) {
            Button("导出 \(selected.count) 篇…", systemImage: "square.and.arrow.up") {
                exportArchive(selection: Set(selected.map(\.id)))
            }
            .disabled(preparingArchive || exportingArchive)
            Divider()
            Button("删除 \(selected.count) 篇文档…", systemImage: "trash", role: .destructive) {
                notesToDelete = selected
            }
            .disabled(library.isReadOnly)
        } else {
            Button("重命名…", systemImage: "pencil") { edit(item) }
                .disabled(!canEditContent)
            if documentSelection?.ids.contains(item.id) != true {
                Button("选择文档", systemImage: "checkmark.circle") {
                    if var existing = documentSelection {
                        existing.select(item.id, visible: visibleNotes.map(\.id), extendingRange: false, addingRange: false)
                        documentSelection = existing
                    } else {
                        documentSelection = DocumentSelection(ids: [item.id], anchor: item.id, togglesOnClick: true)
                    }
                }
            }
            Button("导出 Markdown…", systemImage: "square.and.arrow.up") { exportMarkdown(item) }
            Divider()
            Button("删除文档…", systemImage: "trash", role: .destructive) { notesToDelete = [item] }
                .disabled(library.isReadOnly)
        }
    }

    private func activateDocument(_ item: Note) {
        let modifiers = NSApp.currentEvent?.modifierFlags ?? []
        let command = modifiers.contains(.command)
        let shift = modifiers.contains(.shift)
        guard command || shift || documentSelection?.togglesOnClick == true else {
            if noteID != item.id || documentSelection != nil { showNote(item.id) }
            return
        }
        let ids = visibleNotes.map(\.id)
        let active = noteID.flatMap { ids.contains($0) ? $0 : nil }
        var selection = documentSelection ??
            DocumentSelection(ids: active.map { [$0] } ?? [], anchor: active, togglesOnClick: false)
        selection.select(item.id, visible: ids, extendingRange: shift, addingRange: command)
        documentSelection = selection
    }

    @ViewBuilder private func documentToolbar(_ note: Note) -> some View {
        Button("修改文档标题", systemImage: "pencil") { edit(note) }
            .accessibilityIdentifier("edit-note")
            .help("修改文档标题")
            .disabled(!canEditContent)
        Button("导出 Markdown", systemImage: "square.and.arrow.up") { exportMarkdown(note) }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .accessibilityIdentifier("export-markdown")
            .help("导出当前文档（⇧⌘E）")
        Menu {
            Button("拷贝 Markdown", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.body, forType: .string)
            }
            Divider()
            Button("删除文档…", systemImage: "trash") { notesToDelete = [note] }
                .accessibilityIdentifier("delete-note")
                .disabled(library.isReadOnly)
        } label: {
            Label("更多文档操作", systemImage: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .accessibilityIdentifier("document-actions")
        .help("更多文档操作")
    }

    @ViewBuilder private func editor(availableWidth: CGFloat) -> some View {
        if let note {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    if note.isInspiration {
                        Label(InspirationTimeline.groupName, systemImage: "lightbulb")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkTint)
                    }
                    TextField("未命名文档", text: Binding(
                        get: { library.data.notes.first { $0.id == note.id }?.title ?? "" },
                        set: { value in library.updateNote(note.id) { $0.title = value } }
                    ))
                    .font(.system(size: 34 * zoom, weight: .semibold, design: .serif))
                    .textFieldStyle(.plain)
                    .accessibilityLabel("文档标题")
                    .accessibilityIdentifier("note-title")
                    .focused($titleFocused)
                    .disabled(!canEditContent)
                }
                .frame(maxWidth: 700 * zoom, alignment: .leading)
                .padding(.horizontal, min(34 * zoom, availableWidth * 0.05))
                .frame(maxWidth: .infinity)
                .padding(.top, 34)
                .padding(.bottom, 8)
                WysiwygEditor(
                    text: note.body,
                    editable: canEditContent,
                    zoom: zoom,
                    onChange: { value in
                        library.updateNote(note.id) { $0.body = value }
                    },
                    onSelection: { value in
                        guard noteID == note.id else { return }
                        selection = value
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(note.id)
                Divider()
                HStack {
                    Text(deletionMessage ?? (library.isReadOnly ? "Markdown · 只读"
                                              : library.storageError == nil ? "Markdown · 自动保存" : "Markdown · 未保存"))
                        .lineLimit(1)
                    Spacer()
                    Text(selection.isEmpty ? "\(note.body.count.formatted()) 字符" : "已选 \(selection.count.formatted()) 字符")
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
            }
            .background(Color.inkPaper)
            .background {
                WorkspaceZoomRegion(target: .document, routing: zoomRouting)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay(alignment: .bottomTrailing) { zoomFeedback(for: .document) }
        } else {
            ContentUnavailableView {
                if viewingInspiration {
                    Label("还没有灵感", systemImage: "lightbulb")
                } else {
                    Label("选择或新建文档", systemImage: "doc.text")
                }
            } description: {
                if viewingInspiration { Text("灵感按天归档，随时可以回到这里查看。") }
            } actions: {
                if viewingInspiration, let inspirationIsland {
                    Button("记第一条灵感", action: inspirationIsland.open)
                        .buttonStyle(.borderedProminent)
                        .disabled(library.isReadOnly)
                } else if !viewingInspiration {
                    Button("新建文档") { create(library.template(for: groupID)) }
                        .disabled(!canCreateNote)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.inkPaper)
        }
    }

    private func performLibraryAction(_ action: LibraryAction) {
        switch action {
        case .searchDocuments:
            focusLibrarySearch()
        case .newFromTemplate(let id):
            guard !library.isReadOnly, let template = library.templates.first(where: { $0.id == id }) else { return }
            if viewingInspiration { selectGroup(nil) }
            create(template)
        case .diary:
            if !library.isReadOnly { openDiary() }
        case .importMarkdown:
            if !library.isReadOnly { importingMarkdown = true }
        case .manageTemplates:
            if !library.isReadOnly { activeSheet = .templates }
        case .selectGroup(let id):
            if library.data.groups.contains(where: { $0.id == id }) { selectGroup(id) }
        case .newGroup:
            if !library.isReadOnly { activeSheet = .group(nil) }
        case .editGroup(let id):
            guard !library.isReadOnly, let group = library.data.groups.first(where: { $0.id == id }) else { return }
            activeSheet = .group(group)
        case .exportGroup(let id):
            guard let group = library.data.groups.first(where: { $0.id == id }), library.hasNotes(in: id) else { return }
            exportArchive(group: group)
        }
    }

    private func runMarkdownCleanup() {
        let notes = library.data.notes
        guard cleanupTask == nil, !library.isReadOnly, !notes.isEmpty else { return }
        let total = notes.count
        cleanupStatus = .checking(checked: 0, total: total, seconds: nil)
        let started = ContinuousClock.now
        cleanupTask = Task { @MainActor in
            defer { cleanupTask = nil }
            do {
                for try await update in MarkdownCleanupPlan.updates(for: notes) {
                    try Task.checkCancellation()
                    switch update {
                    case .checked(let checked):
                        let elapsed = started.duration(to: .now).components
                        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                        let remaining = seconds / Double(checked) * Double(total - checked)
                        cleanupStatus = .checking(checked: checked, total: total, seconds: max(1, Int(remaining.rounded(.up))))
                    case .ready(let plan):
                        if !plan.changes.isEmpty {
                            cleanupStatus = .saving(total: total)
                            await Task.yield()
                            try Task.checkCancellation()
                            try library.applyMarkdownCleanup(plan)
                        }
                        cleanupStatus = .finished(checked: total, changed: plan.changes.count)
                    }
                }
                if Task.isCancelled { cleanupStatus = nil }
            } catch is CancellationError {
                cleanupStatus = nil
            } catch {
                cleanupStatus = .failed(error.localizedDescription)
            }
        }
    }

    private func exportMarkdown(_ note: Note) {
        markdownExport = MarkdownFile(text: note.body)
        markdownExportName = MarkdownFile.exportName(from: note.displayTitle)
        exportingMarkdown = true
    }

    private func exportArchive(group: NoteGroup? = nil, selection: Set<UUID>? = nil) {
        guard !preparingArchive, !exportingArchive else { return }
        let snapshot = library.data
        let groupID = group?.id
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let title = selection == nil ? (group?.name ?? "文页") : "所选文档"
        archiveExportName = MarkdownArchive.exportName(from: "\(title)-Markdown-\(formatter.string(from: .now))")
        exportedArchiveURL = nil
        preparingArchive = true
        Task { @MainActor in
            defer { preparingArchive = false }
            do {
                markdownArchive = try await Task.detached(priority: .userInitiated) {
                    try MarkdownArchive.create(from: snapshot, groupID: groupID, selectedIDs: selection)
                }.value
                exportingArchive = true
            } catch {
                fileError = error.localizedDescription
            }
        }
    }

    private func selectGroup(_ id: UUID?) {
        groupID = id
        search = ""
        showNote(library.notes(in: id).first?.id)
    }

    private func updateSearch(_ value: String) {
        search = value
        if documentSelection != nil {
            documentSelection?.restrict(to: Set(visibleNotes.map(\.id)))
        }
    }

    private func showNote(_ id: UUID?, keepingSelection: Bool = false) {
        if !keepingSelection { documentSelection = nil }
        titleFocused = false
        deletionMessage = nil
        noteID = id
    }

    private func edit(_ item: Note) {
        guard canEditContent else { return }
        showNote(item.id)
        titleFocused = true
    }

    private func delete(_ items: [Note]) {
        notesToDelete = []
        let ids = Set(items.map(\.id))
        let previousIndex = visibleNotes.firstIndex { $0.id == noteID } ?? 0
        do {
            try library.deleteNotes(ids)
            let remaining = visibleNotes
            documentSelection?.restrict(to: Set(remaining.map(\.id)))
            if documentSelection?.ids.isEmpty == true { documentSelection = nil }
            if let noteID, ids.contains(noteID) {
                showNote(remaining.isEmpty ? nil : remaining[min(previousIndex, remaining.count - 1)].id,
                         keepingSelection: true)
            }
            deletionMessage = items.count > 1 ? "已将 \(items.count) 篇文档移到废纸篓" : "已移到废纸篓"
        } catch {
            fileError = error.localizedDescription
        }
    }

    private func create(_ template: NoteTemplate) {
        guard canCreateNote else { return }
        guard let id = library.createNote(group: groupID, template: template) else { return }
        search = ""
        showNote(id)
    }

    private func importMarkdown(from url: URL) {
        guard !library.isReadOnly else { return }
        do {
            let file = try MarkdownFile.read(from: url)
            let title = url.deletingPathExtension().lastPathComponent
            let destination = viewingInspiration ? nil : groupID
            guard let id = library.importMarkdown(file, title: title, group: destination) else { return }
            if viewingInspiration { groupID = nil }
            search = ""
            showNote(id)
        } catch {
            fileError = error.localizedDescription
        }
    }

    private func openDiary() {
        guard let id = library.openDiary(), let diary = library.data.notes.first(where: { $0.id == id }) else { return }
        groupID = diary.groupID
        search = ""
        showNote(id)
    }

    private func appendReply(_ text: String) {
        guard let noteID else { return }
        library.updateNote(noteID) { note in
            note.body += note.body.isEmpty ? text : "\n\n" + text
        }
    }
}

enum WorkspaceSheet: Identifiable {
    case group(NoteGroup?), templates

    var id: String {
        switch self {
        case .group(let value): return value?.id.uuidString ?? "new-group"
        case .templates: return "templates"
        }
    }
}
