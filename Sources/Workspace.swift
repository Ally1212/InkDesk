import AppKit
import SwiftUI

struct Workspace: View {
    let library: Library
    @Binding var incomingFiles: [URL]
    @AppStorage("editorZoom") private var editorZoom = 1.0
    @AppStorage("workspaceZoom") private var workspaceZoom = 1.0
    @AppStorage("sidebarGroupsExpanded") private var sidebarGroupsExpanded = true
    @State private var chat = ChatSession()
    @State private var groupID: UUID?
    @State private var noteID: UUID?
    @State private var search = ""
    @State private var showChat = false
    @State private var selection = ""
    @State private var scope = NoteScope.document
    @State private var activeSheet: WorkspaceSheet?
    @State private var importingMarkdown = false
    @State private var exportingMarkdown = false
    @State private var markdownExport: MarkdownFile?
    @State private var markdownExportName = ""
    @State private var preparingArchive = false
    @State private var exportingArchive = false
    @State private var markdownArchive: MarkdownArchive?
    @State private var archiveExportName = ""
    @State private var exportedArchiveURL: URL?
    @State private var fileError: String?
    @State private var noteToDelete: Note?
    @State private var deletionMessage: String?
    @FocusState private var titleFocused: Bool

    private var zoom: Double { EditorZoom.clamped(editorZoom) }
    private var workspaceScale: WorkspaceScale { WorkspaceScale(zoom: workspaceZoom) }
    private var viewingInspiration: Bool { groupID == InspirationTimeline.groupID }
    private var canCreateNote: Bool { !library.isReadOnly && !viewingInspiration }
    private var canEditNote: Bool { !library.isReadOnly && note?.isInspiration != true }
    private var canEditContent: Bool { !library.isReadOnly }
    private var group: NoteGroup? { library.data.groups.first { $0.id == groupID } }
    private var note: Note? { library.data.notes.first { $0.id == noteID } }
    private var visibleNotes: [Note] { library.notes(in: groupID, matching: search) }
    private var context: ChatContext? {
        guard showChat else { return nil }
        let scopedGroup = group ?? library.data.groups.first { $0.id == note?.groupID }
        let notes = scope == .group ? library.data.notes : []
        return ChatContext.make(scope: scope, note: note, selection: selection, group: scopedGroup, notes: notes)
    }

    private var workspaceContent: some View {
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
            HSplitView {
                sidebar.frame(minWidth: workspaceScale.sidebarMinimumWidth, idealWidth: workspaceScale.sidebarIdealWidth,
                              maxWidth: workspaceScale.sidebarMaximumWidth)
                documentList.frame(minWidth: workspaceScale.listMinimumWidth, idealWidth: workspaceScale.listIdealWidth,
                                   maxWidth: workspaceScale.listMaximumWidth)
                editor.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                if showChat {
                    ChatPane(chat: chat, scope: $scope, context: context, canAppend: note != nil && canEditNote) {
                        appendReply($0)
                    }
                    .frame(minWidth: 260, idealWidth: 310, maxWidth: 500)
                }
            }
        }
        .tint(.inkAccent)
    }

    private var workspaceWithFileActions: some View {
        workspaceContent
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                WorkspaceZoomMenu(zoom: $workspaceZoom)
                Button { create(library.template(for: groupID)) } label: {
                    Label("新建文档", systemImage: "square.and.pencil")
                }
                .accessibilityIdentifier("new-note")
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!canCreateNote)
                Button {
                    showChat.toggle()
                    if showChat { chat.refresh() }
                } label: {
                    Label("笔记对话", systemImage: showChat ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right")
                }
                .accessibilityIdentifier("toggle-chat")
                .keyboardShortcut("j", modifiers: [.command, .shift])
            }
        }
        .onAppear {
            editorZoom = zoom
            workspaceZoom = workspaceScale.zoom
            if noteID == nil { showNote(visibleNotes.first?.id) }
            chat.refresh()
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
        .alert("删除这篇文档？", isPresented: Binding(
            get: { noteToDelete != nil },
            set: { if !$0 { noteToDelete = nil } }
        ), presenting: noteToDelete) { item in
            Button("取消", role: .cancel) { noteToDelete = nil }
            Button("移到废纸篓", role: .destructive) { delete(item) }
                .accessibilityIdentifier("confirm-delete-note")
        } message: { item in
            Text(item.isInspiration
                 ? "「\(item.displayTitle)」整篇灵感文档将移到废纸篓，可从 Finder 恢复 Markdown。只删除某条灵感时，请在正文中选中对应的时间和内容后删除。"
                 : "「\(item.displayTitle)」的 Markdown 文件将移到废纸篓，可从 Finder 恢复。其他文档不受影响。")
        }
        .onChange(of: context) { _, value in
            if showChat { chat.updateContext(value) }
        }
        .onChange(of: noteID) {
            selection = ""
            if scope == .selection { scope = .document }
        }
        .onChange(of: visibleNotes.first?.id) { _, first in
            if viewingInspiration && noteID == nil { showNote(first) }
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
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: workspaceScale.points(10)) {
            ScrollView {
                WorkspaceNavigation(groups: library.data.groups, selectedGroupID: groupID,
                                    groupsExpanded: $sidebarGroupsExpanded, canEditGroups: !library.isReadOnly,
                                    onSelect: selectGroup, onEdit: { activeSheet = .group($0) },
                                    onExport: { exportArchive(group: $0) },
                                    canExport: { !preparingArchive && !exportingArchive && !library.notes(in: $0.id).isEmpty },
                                    zoom: workspaceScale.zoom)
            }
            Divider()
            HStack(spacing: workspaceScale.points(8)) {
                Button { exportArchive() } label: {
                    Label(preparingArchive ? "打包中…" : "导出", systemImage: "square.and.arrow.up")
                        .font(.system(size: workspaceScale.points(12)))
                        .frame(minHeight: max(28, workspaceScale.points(30)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("e", modifiers: [.command, .shift, .option])
                .accessibilityLabel("导出全部文档")
                .accessibilityIdentifier("export-markdown-archive")
                .help("将全部笔记导出为 Markdown ZIP 压缩包")
                .disabled(preparingArchive || exportingArchive || library.data.notes.isEmpty)
                Spacer(minLength: 0)
                Menu {
                    Button("今日日记", action: openDiary)
                        .disabled(library.isReadOnly)
                    Divider()
                    Button("导入 Markdown") { importingMarkdown = true }
                        .keyboardShortcut("o", modifiers: .command)
                        .disabled(library.isReadOnly)
                    Button("管理模板") { activeSheet = .templates }
                        .disabled(library.isReadOnly)
                    Button("打开笔记文件夹") { NSWorkspace.shared.open(library.documentsFolder) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: workspaceScale.points(13)))
                        .frame(width: workspaceScale.controlSize, height: max(28, workspaceScale.points(30)))
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("更多操作")
                .accessibilityIdentifier("sidebar-more")
                .help("日记、导入与笔记库设置")
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, workspaceScale.points(8))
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
        .padding(.top, workspaceScale.points(14))
        .padding(.bottom, workspaceScale.points(8))
        .background(Color.inkSidebar)
    }

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: workspaceScale.points(12)) {
                HStack {
                    Text(viewingInspiration ? InspirationTimeline.groupName : group?.name ?? "全部文档")
                        .font(.system(size: workspaceScale.points(15), weight: .semibold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    Menu {
                        Button("使用默认模板") { create(library.template(for: groupID)) }
                        Button("今日日记", action: openDiary)
                        Divider()
                        ForEach(library.templates) { template in
                            Button(template.name) { create(template) }
                        }
                        if let group {
                            Divider()
                            Button("编辑分组") { activeSheet = .group(group) }
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: workspaceScale.points(13)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("从模板新建")
                    .help("从模板新建")
                    .disabled(!canCreateNote)
                }
                HStack(spacing: workspaceScale.points(7)) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索文档", text: $search)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("搜索文档")
                        .accessibilityIdentifier("note-search")
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清空搜索")
                    }
                }
                .font(.system(size: workspaceScale.points(13)))
                .padding(workspaceScale.points(8))
                .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: workspaceScale.points(7)))
                Text("\(visibleNotes.count) 篇文档")
                    .font(.system(size: workspaceScale.points(11)))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, workspaceScale.points(15))
            .padding(.vertical, workspaceScale.points(16))
            Divider()
            if visibleNotes.isEmpty {
                Text(search.isEmpty ? "此处还没有文档" : "未找到匹配文档")
                    .font(.system(size: workspaceScale.points(13)))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, workspaceScale.points(22))
            }
            ScrollView {
                LazyVStack(spacing: workspaceScale.points(4)) {
                    ForEach(visibleNotes) { item in
                        Button {
                            if noteID != item.id { showNote(item.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: workspaceScale.points(6)) {
                                Text(item.displayTitle)
                                    .font(.system(size: workspaceScale.points(14), weight: .semibold)).lineLimit(1)
                                Text(snippet(item.body))
                                    .font(.system(size: workspaceScale.points(11))).lineLimit(1).foregroundStyle(.secondary)
                                Text(item.modified, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                                    .font(.system(size: workspaceScale.points(10))).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(workspaceScale.points(10))
                            .background(noteID == item.id ? Color.inkAccent.opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: workspaceScale.points(8)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("document-\(item.id)")
                        .accessibilityAddTraits(noteID == item.id ? .isSelected : [])
                        .contextMenu {
                            Button("编辑文档") { edit(item) }
                                .disabled(!canEditContent)
                            Divider()
                            Button("删除文档…", role: .destructive) { noteToDelete = item }
                                .disabled(library.isReadOnly)
                        }
                    }
                }
                .padding(workspaceScale.points(8))
            }
        }
        .background(Color.inkSidebar.opacity(0.4))
        .onChange(of: search) {
            if !visibleNotes.contains(where: { $0.id == noteID }) { showNote(visibleNotes.first?.id) }
        }
    }

    @ViewBuilder private var editor: some View {
        if let note {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if note.isInspiration {
                        Label(InspirationTimeline.groupName, systemImage: "sparkle")
                            .foregroundStyle(.secondary)
                    } else {
                        Menu {
                            Button("未分组") { move(note.id, to: nil) }
                            ForEach(library.data.groups.filter { $0.id != InspirationTimeline.groupID }) { destination in
                                Button(destination.name) { move(note.id, to: destination.id) }
                            }
                        } label: {
                            Label(library.data.groups.first { $0.id == note.groupID }?.name ?? "未分组", systemImage: "folder")
                        }
                        .accessibilityLabel("移动文档")
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(!canEditNote)
                    }
                    Spacer()
                    Button { edit(note) } label: {
                        Label("编辑", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("编辑文档")
                    .accessibilityIdentifier("edit-note")
                    .help("编辑标题，或点击正文直接修改；内容自动保存")
                    .disabled(!canEditContent)
                    Button {
                        markdownExport = MarkdownFile(text: note.body)
                        markdownExportName = MarkdownFile.exportName(from: note.displayTitle)
                        exportingMarkdown = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .accessibilityLabel("导出 Markdown")
                    .accessibilityIdentifier("export-markdown")
                    .help("导出 Markdown")
                    Button(role: .destructive) { noteToDelete = note } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("删除文档")
                    .accessibilityIdentifier("delete-note")
                    .help("删除文档（移到废纸篓）")
                    .disabled(library.isReadOnly)
                }
                .font(.caption)
                .padding(.horizontal, 24)
                .padding(.vertical, 13)
                Divider()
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
                .padding(.horizontal, 26)
                .padding(.top, 28)
                .padding(.bottom, 7)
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
                    zoomControls
                    Divider().frame(height: 12)
                    Text(selection.isEmpty ? "\(note.body.count) 字符" : "已选 \(selection.count) 字符")
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
            }
            .background(Color.inkPaper)
        } else {
            ContentUnavailableView {
                if viewingInspiration {
                    Label("还没有灵感", systemImage: "sparkle")
                } else {
                    Label("选择或新建文档", systemImage: "doc.text")
                }
            } description: {
                if viewingInspiration { Text("点击屏幕顶部「记灵感」开始记录。") }
            } actions: {
                if !viewingInspiration {
                    Button("新建文档") { create(library.template(for: groupID)) }
                        .disabled(!canCreateNote)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.inkPaper)
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 8) {
            Button {
                editorZoom = EditorZoom.stepped(zoom, by: -0.1)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .accessibilityLabel("缩小文档")
            .accessibilityIdentifier("zoom-out")
            .help("缩小文档（⌘−）")
            .disabled(zoom <= EditorZoom.range.lowerBound)
            Menu {
                Button("恢复实际大小（100%）") { editorZoom = 1 }
                Divider()
                ForEach(EditorZoom.presets, id: \.self) { scale in
                    Button("\(Int((scale * 100).rounded()))%") { editorZoom = scale }
                }
            } label: {
                Text("\(Int((zoom * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(minWidth: 36)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("文档缩放")
            .accessibilityValue("\(Int((zoom * 100).rounded()))%")
            .accessibilityIdentifier("editor-zoom")
            .help("选择缩放比例，设置会自动保存")
            Button {
                editorZoom = EditorZoom.stepped(zoom, by: 0.1)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .accessibilityLabel("放大文档")
            .accessibilityIdentifier("zoom-in")
            .help("放大文档（⌘+）")
            .disabled(zoom >= EditorZoom.range.upperBound)
        }
        .buttonStyle(.borderless)
    }

    private func exportArchive(group: NoteGroup? = nil) {
        guard !preparingArchive, !exportingArchive else { return }
        let snapshot = library.data
        let groupID = group?.id
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        archiveExportName = MarkdownArchive.exportName(from: "\(group?.name ?? "文页")-Markdown-\(formatter.string(from: .now))")
        exportedArchiveURL = nil
        preparingArchive = true
        Task { @MainActor in
            defer { preparingArchive = false }
            do {
                markdownArchive = try await Task.detached(priority: .userInitiated) {
                    try MarkdownArchive.create(from: snapshot, groupID: groupID)
                }.value
                exportingArchive = true
            } catch {
                fileError = error.localizedDescription
            }
        }
    }

    private func snippet(_ body: String) -> String {
        let line = body.split(whereSeparator: \.isNewline).first ?? ""
        let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
        return clean.isEmpty ? "空白文档" : clean
    }

    private func selectGroup(_ id: UUID?) {
        if let id, id != InspirationTimeline.groupID { sidebarGroupsExpanded = true }
        groupID = id
        search = ""
        showNote(library.notes(in: id).first?.id)
    }

    private func showNote(_ id: UUID?) {
        titleFocused = false
        deletionMessage = nil
        noteID = id
    }

    private func edit(_ item: Note) {
        guard canEditContent else { return }
        showNote(item.id)
        titleFocused = true
    }

    private func delete(_ item: Note) {
        noteToDelete = nil
        let previousNotes = visibleNotes
        let previousIndex = previousNotes.firstIndex { $0.id == item.id } ?? 0
        do {
            try library.deleteNote(item.id)
            if noteID == item.id {
                let remaining = visibleNotes
                showNote(remaining.isEmpty ? nil : remaining[min(previousIndex, remaining.count - 1)].id)
            }
            deletionMessage = "已移到废纸篓"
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

    private func move(_ id: UUID, to destination: UUID?) {
        library.updateNote(id) { $0.groupID = destination }
        if groupID != nil, groupID != destination {
            groupID = destination
            search = ""
        }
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
