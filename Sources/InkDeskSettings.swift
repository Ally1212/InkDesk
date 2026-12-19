import SwiftUI

enum LibraryAction: Equatable {
    case searchDocuments, newFromTemplate(String), diary, importMarkdown, manageTemplates
    case selectGroup(UUID), newGroup, editGroup(UUID), exportGroup(UUID)
}

@MainActor @Observable
final class LibraryActions {
    var pending: LibraryAction?
    var settingsPage = SettingsPage.display
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case display, library, prompts

    var id: Self { self }
    var title: String {
        switch self {
        case .display: "外观"
        case .library: "笔记库"
        case .prompts: "提示词"
        }
    }

    var icon: String {
        switch self {
        case .display: "textformat.size"
        case .library: "books.vertical"
        case .prompts: "text.bubble"
        }
    }
}

struct InkDeskSettings: View {
    let island: InspirationIsland
    let libraryActions: LibraryActions
    @State private var windowTitle = SettingsWindowTitle()

    var body: some View {
        HStack(spacing: 0) {
            navigation
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(libraryActions.settingsPage == .display ? "显示与缩放" : libraryActions.settingsPage.title)
                    .font(.system(size: 22, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 24)
                    .padding(.top, 21)
                    .padding(.bottom, 8)
                switch libraryActions.settingsPage {
                case .display: DisplaySettings()
                case .library: LibrarySettings(library: island.library, actions: libraryActions)
                case .prompts: PromptSettings()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .scrollContentBackground(.hidden)
            .background(Color.inkPaper)
        }
        .frame(width: 720, height: 460)
        .background(WindowAnchor(view: windowTitle))
        .tint(.inkTint)
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(SettingsPage.allCases) { page in
                let selected = page == libraryActions.settingsPage
                Button { libraryActions.settingsPage = page } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.icon)
                            .foregroundStyle(.secondary)
                            .frame(width: 17)
                            .accessibilityHidden(true)
                        Text(page.title).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(InkRowStyle(selected: selected, radius: 8))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("settings-page-\(page.rawValue)")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .padding(.top, 18)
        .frame(width: 151)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.inkSidebar)
    }
}

private struct DisplaySettings: View {
    @AppStorage("editorZoom") private var editorZoom = 1.0
    @AppStorage("workspaceZoom") private var workspaceZoom = 1.0

    var body: some View {
        Form {
            Section {
                zoomRow("侧栏", detail: "导航、搜索和文档列表", icon: "sidebar.left",
                        value: $workspaceZoom, range: WorkspaceScale.range, id: "workspace-zoom")
                zoomRow("文档", detail: "标题和正文", icon: "doc.text",
                        value: $editorZoom, range: EditorZoom.range, id: "editor-zoom")
            } footer: {
                Text("比例会记住，只影响显示。")
            }
            Section {
                LabeledContent("放大或缩小") {
                    Text("⌘+ / ⌘−").monospaced().foregroundStyle(.secondary)
                }
                LabeledContent("恢复为 100%") {
                    Text("⌘0").monospaced().foregroundStyle(.secondary)
                }
            } header: {
                Text("快捷键")
            } footer: {
                Text("将鼠标移到侧栏或文档，再按快捷键。")
            }
        }
        .formStyle(.grouped)
    }

    private func zoomRow(_ title: String, detail: String, icon: String, value: Binding<Double>,
                         range: ClosedRange<Double>, id: String) -> some View {
        let zoom = Binding(
            get: {
                let current = value.wrappedValue
                return current.isFinite ? min(max(current, range.lowerBound), range.upperBound) : 1
            },
            set: { value.wrappedValue = ($0 * 20).rounded() / 20 }
        )
        return LabeledContent {
            Slider(value: zoom, in: range)
                .accessibilityLabel("\(title)缩放")
                .accessibilityIdentifier(id)
                .frame(width: 150)
            Text("\(Int((zoom.wrappedValue * 100).rounded()))%")
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
                .accessibilityIdentifier("\(id)-percent")
            Button("重置") { value.wrappedValue = 1 }
                .disabled(zoom.wrappedValue == 1)
                .accessibilityLabel("恢复\(title)为 100%")
                .accessibilityIdentifier("\(id)-reset")
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
        }
    }
}

private struct LibrarySettings: View {
    let library: Library?
    let actions: LibraryActions
    @Environment(\.openWindow) private var openWindow
    @State private var windowAnchor = NSView()

    var body: some View {
        if let library {
            Form {
                Section("文档") {
                    libraryRow("今日日记", icon: "calendar", button: "打开", id: "settings-diary",
                               action: .diary, disabled: library.isReadOnly)
                    libraryRow("导入 Markdown", icon: "square.and.arrow.down", button: "选择文件…",
                               id: "settings-import", action: .importMarkdown, disabled: library.isReadOnly)
                    LabeledContent {
                        Button("在 Finder 中打开") { NSWorkspace.shared.open(library.documentsFolder) }
                    } label: {
                        Label("笔记文件夹", systemImage: "folder")
                    }
                }
                Section("模板") {
                    LabeledContent {
                        Menu("选取模板") {
                            ForEach(library.templates) { template in
                                Button(template.name) { perform(.newFromTemplate(template.id)) }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(library.isReadOnly)
                    } label: {
                        Label("从模板新建", systemImage: "doc.badge.plus")
                    }
                    libraryRow("管理模板", icon: "doc.on.doc", button: "管理…", id: "settings-templates",
                               action: .manageTemplates, disabled: library.isReadOnly)
                }
                Section("分组") {
                    libraryRow("新建分组", icon: "folder.badge.plus", button: "新建…", id: "settings-new-group",
                               action: .newGroup, disabled: library.isReadOnly)
                    ForEach(library.data.groups.filter { $0.id != InspirationTimeline.groupID }) { group in
                        LabeledContent {
                            Button("打开") { perform(.selectGroup(group.id)) }
                                .accessibilityLabel("打开\(group.name)")
                            Menu {
                                Button("编辑分组…") { perform(.editGroup(group.id)) }
                                    .disabled(library.isReadOnly)
                                Button("导出为 Markdown ZIP…") { perform(.exportGroup(group.id)) }
                                    .disabled(library.notes(in: group.id).isEmpty)
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .accessibilityLabel("\(group.name)分组操作")
                        } label: {
                            Label(group.name, systemImage: "folder")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .background(WindowAnchor(view: windowAnchor))
        } else {
            ContentUnavailableView("尚未打开笔记库", systemImage: "books.vertical")
        }
    }

    private func libraryRow(_ title: String, icon: String, button: String, id: String,
                            action: LibraryAction, disabled: Bool) -> some View {
        LabeledContent {
            Button(button) { perform(action) }
                .disabled(disabled)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        } label: {
            Label(title, systemImage: icon)
        }
    }

    private func perform(_ action: LibraryAction) {
        windowAnchor.window?.orderOut(nil)
        openWindow(id: "library")
        actions.pending = action
    }
}

private struct WindowAnchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class SettingsWindowTitle: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.title = "文页设置"
    }
}

private struct PromptSettings: View {
    @AppStorage(ChatPrompt.defaultsKey) private var promptData = Data()
    @State private var draft: ChatPrompt?
    @State private var confirmRestore = false

    private var prompts: [ChatPrompt] { ChatPrompt.load(promptData) }

    var body: some View {
        Form {
            Section {
                if prompts.isEmpty {
                    Text("还没有提示词").foregroundStyle(.secondary)
                }
                ForEach(prompts) { prompt in
                    LabeledContent {
                        Button("编辑") { draft = prompt }
                            .accessibilityLabel("编辑\(prompt.title)")
                            .accessibilityIdentifier("edit-prompt-\(prompt.id)")
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(prompt.title).fontWeight(.medium).lineLimit(1)
                                Text(prompt.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        } icon: {
                            Image(systemName: prompt.icon)
                        }
                    }
                }
                HStack {
                    Button("新增提示词", systemImage: "plus") { draft = ChatPrompt() }
                        .accessibilityIdentifier("add-prompt")
                    Spacer()
                    Button("恢复内置提示词", systemImage: "arrow.counterclockwise") { confirmRestore = true }
                        .disabled(prompts == ChatPrompt.builtIns)
                }
            } header: {
                Text("快捷提示词")
            } footer: {
                Text("在笔记对话中选取提示词，即可填入草稿。")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $draft) { prompt in
            PromptEditor(prompt: prompt, isEditing: prompts.contains(where: { $0.id == prompt.id })) { updated in
                var items = prompts
                if let index = items.firstIndex(where: { $0.id == prompt.id }) {
                    if let updated { items[index] = updated }
                    else { items.remove(at: index) }
                } else if let updated {
                    items.append(updated)
                }
                if let data = try? JSONEncoder().encode(items) { promptData = data }
                draft = nil
            }
        }
        .confirmationDialog("恢复内置提示词？", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("恢复", role: .destructive) { promptData = Data() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("自定义提示词和对内置提示词的修改将被清除。")
        }
    }
}

private struct PromptEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var prompt: ChatPrompt
    let isEditing: Bool
    let save: (ChatPrompt?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? "编辑提示词" : "新增提示词")
                .font(.title3.weight(.semibold))
            TextField("名称", text: $prompt.title, prompt: Text("例如：整理会议纪要"))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("prompt-title")
            VStack(alignment: .leading, spacing: 6) {
                Text("发送到草稿的内容").font(.callout).foregroundStyle(.secondary)
                TextEditor(text: $prompt.text)
                    .font(.body)
                    .frame(minHeight: 124)
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .background(Color.inkPaper, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
                    .accessibilityLabel("提示词内容")
                    .accessibilityIdentifier("prompt-text")
            }
            HStack {
                if isEditing {
                    Button("删除", role: .destructive) { save(nil) }
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if let valid = prompt.sanitized() { save(valid) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(prompt.sanitized() == nil)
                .accessibilityIdentifier("save-prompt")
            }
        }
        .padding(22)
        .frame(width: 450)
    }
}
