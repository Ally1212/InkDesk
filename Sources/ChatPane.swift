import AppKit
import SwiftUI

struct ChatPane: View {
    @Bindable var chat: ChatSession
    @Binding var scope: NoteScope
    let context: ChatContext?
    let canAppend: Bool
    let append: (String) -> Void
    @State private var showContext = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("笔记对话", systemImage: "bubble.left.and.bubble.right")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { chat.reset() } label: { Image(systemName: "square.and.pencil") }
                        .help("新对话")
                        .accessibilityLabel("新对话")
                    Button { chat.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .help("重新检测 Agent")
                        .accessibilityLabel("重新检测 Agent")
                }
                .buttonStyle(.borderless)
                Picker("使用 Agent", selection: $chat.selectedAgent) {
                    if chat.selectedAgent == nil { Text("请选择").tag(AgentKind?.none) }
                    ForEach(AgentKind.allCases) { kind in
                        let installed = chat.agents.contains { $0.kind == kind }
                        Text(installed ? kind.title : "\(kind.title)（未检测到）")
                            .tag(Optional(kind))
                            .disabled(!installed)
                    }
                }
                .disabled(chat.running)
                .accessibilityIdentifier("agent-picker")
                if let agent = chat.agent {
                    Text(agent.executable.path)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(agent.executable.path)
                } else {
                    Text("请安装并登录列表中的一个 Agent，然后点击重新检测。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Picker("发送范围", selection: $scope) {
                    ForEach(NoteScope.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .accessibilityIdentifier("scope-picker")
                if let context {
                    Button {
                        showContext = true
                    } label: {
                        Label(context.label, systemImage: "eye")
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .buttonStyle(.borderless)
                    .help("查看将发送的笔记内容")
                    .accessibilityLabel("预览发送内容")
                    .accessibilityIdentifier("context-preview")
                    .popover(isPresented: $showContext) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("将发送的笔记内容").font(.headline)
                            Text(context.label).font(.caption).foregroundStyle(.secondary)
                            ScrollView {
                                Text(context.content)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(16)
                        .frame(width: 400, height: 300)
                    }
                } else {
                    Text(scopeHint).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            Divider()
            conversation
            Divider()
            composer
        }
        .background(Color.inkSidebar.opacity(0.55))
    }

    private var scopeHint: String {
        switch scope {
        case .document: return "请先打开一篇文档。"
        case .selection: return "请在文档编辑器中选中文字。"
        case .group: return "请选择有文档的分组。"
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if chat.messages.isEmpty && chat.error == nil {
                        Text("可以请 Agent 提炼要点、检查表达，或根据笔记起草下一段。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)
                    }
                    ForEach(chat.messages) { message in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(message.role == .user ? "你" : chat.selectedAgent?.title ?? "Agent")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(message.text)
                                .font(.callout)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            if message.role == .assistant {
                                HStack(spacing: 10) {
                                    Button("复制", systemImage: "document.on.document") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(message.text, forType: .string)
                                    }
                                    Button("追加到文档", systemImage: "text.append") { append(message.text) }
                                        .disabled(!canAppend)
                                }
                                .font(.caption)
                                .buttonStyle(.borderless)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(message.role == .user ? Color.inkAccent.opacity(0.13) : Color.inkPaper,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .id(message.id)
                    }
                    if chat.running {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("等待 Agent 回复…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let error = chat.error {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("agent-error")
                    }
                    Color.clear.frame(height: 1).id("chat-end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)
            }
            .onChange(of: chat.messages.count) { proxy.scrollTo("chat-end", anchor: .bottom) }
            .onChange(of: chat.error) { proxy.scrollTo("chat-end", anchor: .bottom) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField("问这份笔记…", text: $chat.input, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.plain)
                .padding(9)
                .background(Color.inkPaper, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityLabel("提问")
                .accessibilityIdentifier("chat-input")
                .disabled(chat.running)
            HStack {
                Text("内容将交给所选 Agent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if chat.running {
                    Button("停止") { chat.stop() }
                } else {
                    Button("发送", systemImage: "arrow.up") {
                        if let context { chat.send(context: context) }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(context == nil || chat.agent == nil
                              || chat.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(12)
    }
}
