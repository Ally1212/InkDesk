import AppKit
import SwiftUI

struct Workspace: View {
    let library: Library
    @Binding var incomingFiles: [URL]
    @State private var chat = ChatSession()
    @State private var groupID: UUID?
    @State private var noteID: UUID?
    @State private var search = ""
    @State private var preview = true
    @State private var showChat = false
    @State private var selection = ""
    @State private var scope = NoteScope.document
    @State private var activeSheet: WorkspaceSheet?
    @State private var importingMarkdown = false
    @State private var exportingMarkdown = false
    @State private var markdownExport: MarkdownFile?
    @State private var markdownExportName = ""
    @State private var fileError: String?

    private var group: NoteGroup? { library.data.groups.first { $0.id == groupID } }
    private var note: Note? { library.data.notes.first { $0.id == noteID } }
    private var visibleNotes: [Note] { library.notes(in: groupID, matching: search) }
    private var context: ChatContext? {
        guard showChat else { return nil }
        let scopedGroup = group ?? library.data.groups.first { $0.id == note?.groupID }
        let notes = scope == .group ? library.data.notes : []
        return ChatContext.make(scope: scope, note: note, selection: selection, group: scopedGroup, notes: notes)
    }

    var body: some View {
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
            HStack(spacing: 0) {
                sidebar.frame(width: 177)
                Divider()
                documentList.frame(width: 228)
                Divider()
                editor.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showChat {
                    Divider()
                    ChatPane(chat: chat, scope: $scope, context: context, canAppend: note != nil && !library.isReadOnly) {
                        appendReply($0)
                    }
                    .frame(width: 310)
                }
            }
        }
        .tint(.inkAccent)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { create(library.template(for: groupID)) } label: {
                    Label("新建文档", systemImage: "square.and.pencil")
                }
                .accessibilityIdentifier("new-note")
                .keyboardShortcut("n", modifiers: .command)
                .disabled(library.isReadOnly)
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
        .alert("Markdown 文件操作失败", isPresented: Binding(
            get: { fileError != nil },
            set: { if !$0 { fileError = nil } }
        )) {
            Button("好") { fileError = nil }
        } message: {
            Text(fileError ?? "")
        }
        .onChange(of: context) { _, value in
            if showChat { chat.updateContext(value) }
        }
        .onChange(of: noteID) {
            selection = ""
            if scope == .selection { scope = .document }
        }
        .onChange(of: preview) {
            if preview {
                selection = ""
                if scope == .selection { scope = .document }
            }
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 4) {
                sidebarButton("全部文档", icon: "tray", selected: groupID == nil) { selectGroup(nil) }
                sidebarButton("今日日记", icon: "calendar") { openDiary() }
                    .disabled(library.isReadOnly)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("分组").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { activeSheet = .group(nil) } label: {
                        Image(systemName: "plus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("新建分组")
                    .accessibilityIdentifier("new-group")
                    .help("新建分组")
                    .disabled(library.isReadOnly)
                }
                .padding(.horizontal, 10)
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(library.data.groups) { item in
                            sidebarButton(item.name, icon: "folder", selected: groupID == item.id) {
                                selectGroup(item.id)
                            }
                            .contextMenu {
                                Button("编辑分组") { activeSheet = .group(item) }
                                    .disabled(library.isReadOnly)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Divider().padding(.horizontal, 8)
            sidebarButton("导入 Markdown", icon: "square.and.arrow.down") { importingMarkdown = true }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(library.isReadOnly)
            sidebarButton("管理模板", icon: "doc.on.doc") { activeSheet = .templates }
                .disabled(library.isReadOnly)
            sidebarButton("打开笔记文件夹", icon: "folder") { NSWorkspace.shared.open(library.documentsFolder) }
                .help(library.documentsFolder.path)
        }
        .padding(12)
        .background(Color.inkSidebar)
    }

    private func sidebarButton(_ title: String, icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.inkAccent : Color.primary)
                .background(selected ? Color.inkAccent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(group?.name ?? "全部文档")
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    Menu {
                        Button("使用默认模板") { create(library.template(for: groupID)) }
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
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("从模板新建")
                    .help("从模板新建")
                    .disabled(library.isReadOnly)
                }
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索文档", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清空搜索")
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 7))
                Text("\(visibleNotes.count) 篇文档")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 16)
            Divider()
            if visibleNotes.isEmpty {
                Text(search.isEmpty ? "此处还没有文档" : "未找到匹配文档")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 22)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(visibleNotes) { item in
                        Button {
                            if noteID != item.id { showNote(item.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.displayTitle).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(snippet(item.body))
                                    .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                                Text(item.modified, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(noteID == item.id ? Color.inkAccent.opacity(0.14) : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(noteID == item.id ? .isSelected : [])
                    }
                }
                .padding(8)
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
                    Menu {
                        Button("未分组") { move(note.id, to: nil) }
                        ForEach(library.data.groups) { destination in
                            Button(destination.name) { move(note.id, to: destination.id) }
                        }
                    } label: {
                        Label(library.data.groups.first { $0.id == note.groupID }?.name ?? "未分组", systemImage: "folder")
                    }
                    .accessibilityLabel("移动文档")
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(library.isReadOnly)
                    Spacer()
                    Picker("文档显示", selection: $preview) {
                        Text("编辑").tag(false)
                        Text("预览").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 110)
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
                }
                .font(.caption)
                .padding(.horizontal, 24)
                .padding(.vertical, 13)
                Divider()
                TextField("未命名文档", text: Binding(
                    get: { library.data.notes.first { $0.id == note.id }?.title ?? "" },
                    set: { value in library.updateNote(note.id) { $0.title = value } }
                ))
                .font(.system(size: 34, weight: .semibold, design: .serif))
                .textFieldStyle(.plain)
                .accessibilityLabel("文档标题")
                .accessibilityIdentifier("note-title")
                .disabled(library.isReadOnly)
                .padding(.horizontal, 26)
                .padding(.top, 28)
                .padding(.bottom, 7)
                Group {
                    if preview {
                        MarkdownPreview(text: note.body)
                            .id(note.id)
                    } else {
                        MarkdownEditor(text: Binding(
                            get: { library.data.notes.first { $0.id == note.id }?.body ?? "" },
                            set: { value in library.updateNote(note.id) { $0.body = value } }
                        ), onSelection: { value in
                            guard noteID == note.id, !preview else { return }
                            selection = value
                        }, editable: !library.isReadOnly)
                        .accessibilityLabel("文档正文")
                        .id(note.id)
                    }
                }
                .padding(.horizontal, 26)
                Divider()
                HStack {
                    Text("Markdown")
                    Spacer()
                    Text(selection.isEmpty ? "\(note.body.count) 字符" : "已选 \(selection.count) 字符")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
            }
            .background(Color.inkPaper)
        } else {
            ContentUnavailableView {
                Label("选择或新建文档", systemImage: "doc.text")
            } actions: {
                Button("新建文档") { create(library.template(for: groupID)) }
                    .disabled(library.isReadOnly)
            }
            .background(Color.inkPaper)
        }
    }

    private func snippet(_ body: String) -> String {
        let line = body.split(whereSeparator: \.isNewline).first ?? ""
        let clean = line.trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
        return clean.isEmpty ? "空白文档" : clean
    }

    private func selectGroup(_ id: UUID?) {
        groupID = id
        search = ""
        showNote(library.notes(in: id).first?.id)
    }

    private func showNote(_ id: UUID?, editing: Bool = false) {
        noteID = id
        let hasBody = library.data.notes.first { $0.id == id }?.body.isEmpty == false
        preview = hasBody && !editing
    }

    private func create(_ template: NoteTemplate) {
        guard let id = library.createNote(group: groupID, template: template) else { return }
        search = ""
        showNote(id, editing: true)
    }

    private func importMarkdown(from url: URL) {
        guard !library.isReadOnly else { return }
        do {
            let file = try MarkdownFile.read(from: url)
            let title = url.deletingPathExtension().lastPathComponent
            guard let id = library.importMarkdown(file, title: title, group: groupID) else { return }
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
        showNote(id, editing: true)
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
