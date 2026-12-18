import AppKit
import SwiftUI

struct ChatPane: View {
    @Bindable var chat: ChatSession
    @Binding var scope: NoteScope
    let context: ChatContext?
    let canAppend: Bool
    let isVisible: Bool
    let onClose: () -> Void
    let append: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ChatPrompt.defaultsKey) private var promptData = Data()
    private enum OpenPanel: Hashable {
        case agent, scope, context, actions, prompts

        var isAboveComposer: Bool { self == .scope || self == .context || self == .prompts }
    }
    private var prompts: [ChatPrompt] { ChatPrompt.load(promptData) }
    @State private var openPanel: OpenPanel?
    @State private var composerHeight: CGFloat = 130
    @State private var nearLatest = true
    @FocusState private var composerFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            conversation
            composer
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
        }
        .background(Color.inkPaper)
        .overlay {
            GeometryReader { geometry in
                if let openPanel {
                    let alignment = panelAlignment(openPanel)
                    ZStack(alignment: alignment) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { self.openPanel = nil }
                            .accessibilityHidden(true)
                        panel(openPanel, availableWidth: geometry.size.width)
                            .padding(.horizontal, 12)
                            .padding(.top, openPanel.isAboveComposer ? 0 : 60)
                            .padding(.bottom, openPanel.isAboveComposer ? composerHeight + 4 : 0)
                            .id(openPanel)
                            .transition(WorkspaceMotion.anchoredFade(
                                at: UnitPoint(x: openPanel == .actions ? 1 : 0, y: openPanel.isAboveComposer ? 1 : 0),
                                reduceMotion: reduceMotion
                            ))
                    }
                    .onExitCommand { self.openPanel = nil }
                }
            }
            .allowsHitTesting(openPanel != nil)
            .animation(reduceMotion ? nil : WorkspaceMotion.popover, value: openPanel)
        }
        .onChange(of: isVisible) {
            if !isVisible {
                composerFocused = false
                openPanel = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                openPanel = .agent
            } label: {
                HStack(spacing: 8) {
                    AgentBadge(kind: chat.agent?.kind, size: 22)
                    Text(chat.agent?.kind.title ?? "选择 Agent")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(openPanel == .agent ? 180 : 0))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .frame(minHeight: 30)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(InkRowStyle(selected: openPanel == .agent, radius: 8, outlined: true))
            .disabled(chat.running)
            .accessibilityLabel("使用 Agent")
            .accessibilityValue(chat.agent?.kind.title ?? "未检测到")
            .accessibilityIdentifier("agent-picker")

            Spacer(minLength: 0)
            Button {
                openPanel = .actions
            } label: {
                Image(systemName: "ellipsis").frame(width: 25, height: 27)
            }
            .buttonStyle(InkRowStyle(selected: openPanel == .actions, radius: 7))
            .accessibilityLabel("更多对话操作")
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 25, height: 27)
            }
            .buttonStyle(InkRowStyle(selected: false, radius: 7))
            .accessibilityLabel("关闭笔记对话")
            .accessibilityIdentifier("close-chat")
            .help("关闭笔记对话")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
    }

    private var agentChoices: some View {
        WorkspaceChoicePanel(title: "使用 Agent", width: 248) {
            ForEach(AgentKind.allCases) { kind in
                let installed = chat.agents.first { $0.kind == kind }
                WorkspaceChoiceRow(selected: chat.agent?.kind == kind, action: {
                    guard installed != nil else { return }
                    chat.selectedAgent = kind
                    openPanel = nil
                }) {
                    AgentBadge(kind: kind, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.title).font(.system(size: 12, weight: .semibold))
                        Text(installed == nil ? "\(kind.provider) · 未检测到" : "\(kind.provider) · 已检测到")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(installed == nil)
                .help(installed?.executable.path ?? "未找到本机命令 \(kind.rawValue)")
                .accessibilityIdentifier("agent-option-\(kind.rawValue)")
            }
        }
    }

    private var contextControls: some View {
        HStack(spacing: 7) {
            Button {
                openPanel = .scope
            } label: {
                WorkspacePickerLabel(title: scope.rawValue, icon: scope.icon, expanded: openPanel == .scope)
            }
            .buttonStyle(.plain)
            .disabled(chat.running)
            .accessibilityLabel("发送范围")
            .accessibilityValue(scope.rawValue)
            .accessibilityIdentifier("scope-picker")
            .fixedSize()

            if let context {
                Button {
                    openPanel = .context
                } label: {
                    Label(context.label, systemImage: "eye")
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("查看将发送的笔记内容")
                .accessibilityLabel("预览发送内容")
                .accessibilityIdentifier("context-preview")
            } else {
                Text(scopeHint).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 1)
    }

    private func panelAlignment(_ panel: OpenPanel) -> Alignment {
        switch panel {
        case .agent: return .topLeading
        case .actions: return .topTrailing
        case .scope, .context, .prompts: return .bottomLeading
        }
    }

    @ViewBuilder
    private func panel(_ panel: OpenPanel, availableWidth: CGFloat) -> some View {
        switch panel {
        case .agent:
            agentChoices
        case .actions:
            WorkspaceChoicePanel(title: "对话操作", width: 194) {
                WorkspaceChoiceRow(selected: false, action: {
                    openPanel = nil
                    chat.reset()
                }) { Label("新对话", systemImage: "plus.bubble").font(.system(size: 12)) }
                WorkspaceChoiceRow(selected: false, action: {
                    openPanel = nil
                    chat.refresh()
                }) { Label("重新检测 Agent", systemImage: "arrow.clockwise").font(.system(size: 12)) }
                    .disabled(chat.running)
            }
        case .scope:
            WorkspaceChoicePanel(title: "这次发送的范围", width: 200) {
                ForEach(NoteScope.allCases) { item in
                    WorkspaceChoiceRow(selected: item == scope, action: {
                        scope = item
                        openPanel = nil
                    }) { Label(item.rawValue, systemImage: item.icon).font(.system(size: 12)) }
                    .accessibilityIdentifier("scope-option-\(item.rawValue)")
                }
            }
        case .prompts:
            WorkspaceChoicePanel(title: "快捷提示词", width: min(270, availableWidth - 24)) {
                if prompts.isEmpty {
                    Text("可在设置中添加提示词。")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(8)
                } else if prompts.count > 6 {
                    ScrollView { promptChoices }.frame(height: 204)
                } else {
                    promptChoices
                }
                Divider()
                SettingsLink {
                    Label("打开设置", systemImage: "gearshape").font(.caption)
                }
                .buttonStyle(WorkspaceActionStyle(emphasis: .quiet))
            }
        case .context:
            if let context {
                WorkspaceChoicePanel(title: "将发送的笔记内容", width: max(1, min(390, availableWidth - 24))) {
                    Text(context.label).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                    ScrollView {
                        Text(context.content)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                    }
                    .frame(height: 238)
                }
            }
        }
    }

    private var scopeHint: String {
        switch scope {
        case .document: return "打开一篇文档即可提问。"
        case .selection: return "在正文里选中一段文字。"
        case .group: return "选择一个有文档的分组。"
        }
    }

    private var conversation: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if chat.messages.isEmpty && chat.error == nil {
                                emptyConversation
                            }
                            ForEach(chat.messages) { message in
                                messageRow(message)
                            }
                            if chat.running {
                                Label {
                                    Text("正在等待回复").font(.caption).foregroundStyle(.secondary)
                                } icon: {
                                    ProgressView().controlSize(.mini)
                                }
                                .accessibilityIdentifier("chat-waiting")
                            }
                            if let error = chat.error {
                                Label(error, systemImage: "exclamationmark.circle")
                                    .font(.caption).foregroundStyle(.red)
                                    .textSelection(.enabled)
                                    .accessibilityIdentifier("agent-error")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("chat-end")
                            .onGeometryChange(for: Bool.self) { geometry in
                                geometry.frame(in: .named("transcript")).maxY <= viewport.size.height + 55
                            } action: { nearLatest = $0 }
                    }
                    .padding(14)
                }
                .coordinateSpace(name: "transcript")
                .onChange(of: chat.messages.last?.id) {
                    if nearLatest || chat.messages.last?.role == .user { scrollToLatest(proxy) }
                }
                .onChange(of: chat.error) {
                    if nearLatest { scrollToLatest(proxy) }
                }
                .overlay(alignment: .bottomTrailing) {
                    ZStack {
                        if !nearLatest && !chat.messages.isEmpty {
                            Button {
                                scrollToLatest(proxy)
                            } label: {
                                Label("回到最新", systemImage: "arrow.down")
                            }
                            .buttonStyle(.bordered)
                            .background(Color.inkPaper, in: Capsule())
                            .padding(10)
                            .transition(reduceMotion ? .identity : .opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: nearLatest)
                }
            }
        }
    }

    private var emptyConversation: some View {
        VStack(alignment: .leading, spacing: 8) {
            if chat.agent == nil {
                Text("连接 Agent").font(.system(size: 15, weight: .semibold))
                Text("安装并登录本机 Agent，再从对话菜单重新检测。")
                    .font(.callout).foregroundStyle(.secondary)
            } else if !prompts.isEmpty {
                Text("从这里开始").font(.system(size: 15, weight: .semibold))
                ForEach(prompts.prefix(3)) { prompt in
                    suggestion(prompt)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
    }

    private var promptChoices: some View {
        VStack(spacing: 3) {
            ForEach(prompts) { prompt in
                WorkspaceChoiceRow(selected: false, action: { insertPrompt(prompt) }) {
                    Label(prompt.title, systemImage: prompt.icon)
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
                .accessibilityIdentifier("chat-prompt-\(prompt.id)")
            }
        }
    }

    private func insertPrompt(_ prompt: ChatPrompt) {
        guard !chat.running else { return }
        openPanel = nil
        chat.input = prompt.inserted(into: chat.input)
        composerFocused = true
    }

    private func suggestion(_ prompt: ChatPrompt) -> some View {
        Button {
            insertPrompt(prompt)
        } label: {
            Label(prompt.title, systemImage: prompt.icon)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .buttonStyle(InkRowStyle(selected: false, radius: 8, outlined: true))
        .help("填入输入框")
    }

    private func messageRow(_ message: ChatMessage) -> some View {
        let isUser = message.role == .user
        return VStack(alignment: isUser ? .trailing : .leading, spacing: 7) {
            if isUser {
                Text("你").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    AgentBadge(kind: chat.agent?.kind, size: 20)
                    Text(chat.agent?.kind.title ?? "Agent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            if let reply = message.reply {
                ChatReplyView(reply: reply)
            } else {
                Text(message.text)
                    .font(.callout)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .background(Color.inkAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            }
            if !isUser {
                HStack(spacing: 10) {
                    Button("复制", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message.text, forType: .string)
                    }
                    Button("追加到文档", systemImage: "text.append") { append(message.text) }
                        .disabled(!canAppend)
                }
                .foregroundStyle(.secondary)
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .accessibilityElement(children: .contain)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            contextControls
            Divider()
            TextField("输入问题…", text: $chat.input, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.plain)
                .focused($composerFocused)
                .accessibilityLabel("提问")
                .accessibilityIdentifier("chat-input")
                .disabled(chat.running)
            HStack(spacing: 6) {
                Button("提示词", systemImage: "text.bubble") { openPanel = .prompts }
                    .buttonStyle(WorkspaceActionStyle(emphasis: openPanel == .prompts ? .selected : .quiet))
                    .disabled(chat.running)
                    .accessibilityIdentifier("chat-prompts-picker")
                Spacer()
                if chat.running {
                    Button("停止", systemImage: "stop.fill") { chat.stop() }
                        .buttonStyle(WorkspaceActionStyle(emphasis: .quiet))
                } else {
                    Button("发送", systemImage: "arrow.up") {
                        if let context {
                            chat.send(context: context)
                        }
                    }
                    .buttonStyle(WorkspaceActionStyle(emphasis: .primary))
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("发送（⌘↩）")
                    .disabled(!isVisible || context == nil || chat.agent == nil
                              || chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.inkAccent.opacity(composerFocused ? 0.48 : 0.12))
        }
        .animation(reduceMotion ? nil : WorkspaceMotion.hover, value: composerFocused)
        .padding(12)
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : WorkspaceMotion.scroll) {
            proxy.scrollTo("chat-end", anchor: .bottom)
        }
    }
}

private extension NoteScope {
    var icon: String {
        switch self {
        case .document: return "doc.text"
        case .selection: return "selection.pin.in.out"
        case .group: return "folder"
        }
    }
}

private extension AgentKind {
    var provider: String {
        switch self {
        case .codex: return "OpenAI"
        case .claude: return "Anthropic"
        case .hermes: return "Nous Research"
        case .kimi: return "Moonshot AI"
        }
    }
}

private struct AgentBadge: View {
    let kind: AgentKind?
    let size: CGFloat

    var body: some View {
        Group {
            if let kind {
                Image("agent-\(kind.rawValue)")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.27))
        .accessibilityHidden(true)
    }
}
