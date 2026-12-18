import AppKit
import Foundation
import XCTest
@testable import InkDesk

final class InkDeskTests: XCTestCase {
    @MainActor
    func testMarkdownFileRoundTripKeepsOriginalSource() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-markdown-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("旅行.MD")
        let original = Data([0xef, 0xbb, 0xbf]) + Data("---\r\ntitle: 日记\r\n---\r\n# 今天 🗓️\r\n- [x] 出门\r\n".utf8)
        try original.write(to: source)
        let imported = try MarkdownFile.read(from: source)
        let location = folder.appendingPathComponent("Library.json")
        let library = Library(location: location)
        let group = try XCTUnwrap(library.data.groups.first?.id)
        let id = try XCTUnwrap(library.importMarkdown(imported, title: "旅行", group: group))
        let note = try XCTUnwrap(Library(location: location).notes(in: group).first { $0.id == id })
        XCTAssertEqual(note.title, "旅行")
        XCTAssertEqual(MarkdownFile(text: note.body).data, original)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: id, nextTo: location)), original)
        XCTAssertEqual(MarkdownFile.exportName(from: "Chapter/1.MD"), "Chapter／1")
        XCTAssertThrowsError(try MarkdownFile(data: Data([0xff, 0xfe, 0xff])))
        XCTAssertThrowsError(try MarkdownFile.read(from: folder.appendingPathComponent("旅行.txt")))
    }

    func testWysiwygBootstrapEncodesMarkdownSafely() throws {
        let markdown = "# 标题\n\n</script>\u{2028}\u{2029}\"\\\n"
        let bootstrap = WysiwygEditor.Bootstrap(markdown: markdown, editable: false)
        let prefix = "window.__WENYE_BOOTSTRAP__ = "
        let script = bootstrap.script
        XCTAssertTrue(script.hasPrefix(prefix))
        XCTAssertTrue(script.hasSuffix(";"))
        XCTAssertFalse(script.contains("\u{2028}"))
        XCTAssertFalse(script.contains("\u{2029}"))

        let json = String(script.dropFirst(prefix.count).dropLast())
        let decoded = try JSONDecoder().decode(WysiwygEditor.Bootstrap.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.markdown, markdown)
        XCTAssertFalse(decoded.editable)
    }

    func testWysiwygMessagesRejectUnknownPayloads() {
        XCTAssertEqual(WysiwygMessage.parse(["type": "ready"]), .ready)
        XCTAssertEqual(WysiwygMessage.parse(["type": "markdown", "markdown": "# 新正文"]), .markdown("# 新正文"))
        XCTAssertEqual(WysiwygMessage.parse(["type": "selection", "text": "选中文字"]), .selection("选中文字"))
        XCTAssertEqual(WysiwygMessage.parse(["type": "copy", "text": "https://example.com"]), .copy("https://example.com"))
        XCTAssertEqual(WysiwygMessage.parse(["type": "error", "message": "加载失败"]), .error("加载失败"))
        XCTAssertNil(WysiwygMessage.parse(["type": "markdown"]))
        XCTAssertNil(WysiwygMessage.parse(["type": "unknown"]))
        XCTAssertNil(WysiwygMessage.parse("not a dictionary"))
    }

    func testStarterNoteDescribesUnifiedEditor() {
        let body = LibrarySnapshot.initial().notes[0].body
        XCTAssertTrue(body.contains("排版后的文档"))
        XCTAssertFalse(body.contains("点击「编辑」"))
        XCTAssertFalse(body.contains("点击「预览」"))
    }

    @MainActor
    func testCachedNotesReflectEditsMovesAndActiveQuery() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-list-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(location: folder.appending(path: MarkdownLibraryIndex.fileName))
        let group = try XCTUnwrap(library.data.groups.first?.id)
        let older = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: "café"), title: "旧文档", group: group))
        let newer = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: "CAFE"), title: "新文档", group: group))
        let query = " café "
        XCTAssertEqual(library.notes(in: group, matching: query).map(\.id), [newer, older])
        XCTAssertEqual(library.notes(in: group, matching: query).map(\.id), [newer, older])

        library.updateNote(older) { $0.title = "已编辑" }
        XCTAssertEqual(library.notes(in: group, matching: query).map(\.id), [older, newer])
        library.updateNote(older) { $0.groupID = nil }
        XCTAssertEqual(library.notes(in: group, matching: query).map(\.id), [newer])
        XCTAssertEqual(library.notes(in: nil, matching: query).map(\.id), [older, newer])
        library.updateNote(newer) { $0.body = "不同正文" }
        XCTAssertEqual(library.notes(in: nil, matching: query).map(\.id), [older])
        XCTAssertNil(library.storageError)
    }

    @MainActor
    func testRenamesOnlyTheUneditedWelcomeNote() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-starter-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.json")
        let original = Note(title: LibrarySnapshot.originalStarterTitle, body: LibrarySnapshot.originalStarterBody)
        let edited = Note(title: original.title, body: original.body + "\n我的笔记")
        let snapshot = LibrarySnapshot(groups: [], notes: [original, edited], templates: [])
        try JSONEncoder().encode(snapshot).write(to: location)

        let library = Library(location: location)
        XCTAssertEqual(library.data.notes.map(\.title), [LibrarySnapshot.starterTitle, edited.title])
        XCTAssertEqual(library.data.notes.map(\.id), [original.id, edited.id])
        XCTAssertEqual(library.data.notes.map(\.body), [original.body, edited.body])
        let saved = try JSONDecoder().decode(MarkdownLibraryIndex.self, from: Data(contentsOf: location))
        XCTAssertEqual(saved.notes.first?.title, LibrarySnapshot.starterTitle)
    }

    @MainActor
    func testMigratesLegacyNotesIntoTheChosenFolder() throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-migrate-\(UUID())")
        let chosen = workspace.appendingPathComponent("chosen")
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }
        let legacy = workspace.appendingPathComponent("Library.json")
        let location = chosen.appendingPathComponent(MarkdownLibraryIndex.fileName)
        let group = NoteGroup(name: "迁移", templateID: "custom")
        let template = NoteTemplate(id: "custom", name: "计划", title: "计划", body: "# 模板")
        let note = Note(groupID: group.id, title: "旅行", body: "# 旅行\r\n\r\n- [x] 买票\r\n")
        let original = try JSONEncoder().encode(LibrarySnapshot(groups: [group], notes: [note], templates: [template]))
        try original.write(to: legacy)
        try Data("用户已有的文件".utf8).write(to: chosen.appendingPathComponent("已有.md"))

        let library = Library(location: location, migrating: legacy, requireExistingFolder: true)
        let document = MarkdownLibraryIndex.file(for: note.id, nextTo: location)
        XCTAssertNil(library.storageError)
        XCTAssertEqual(library.template(for: group.id).id, template.id)
        XCTAssertEqual(try Data(contentsOf: document), Data(note.body.utf8))
        XCTAssertEqual(try Data(contentsOf: legacy), original)
        XCTAssertEqual(try String(contentsOf: chosen.appendingPathComponent("已有.md"), encoding: .utf8), "用户已有的文件")

        let data = try Data(contentsOf: location)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("买票"))
        library.updateNote(note.id) { $0.body += "新行\n" }
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), note.body + "新行\n")
        let reopened = Library(location: location, migrating: legacy, openExisting: true, requireExistingFolder: true)
        XCTAssertEqual(reopened.data.notes.map(\.body), [note.body + "新行\n"])
        XCTAssertEqual(reopened.data.notes.map(\.groupID), [group.id])
        XCTAssertEqual(try Data(contentsOf: legacy), original)
    }

    @MainActor
    func testPreservesExternallyChangedMarkdownAndUnavailableLibraries() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-external-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent(MarkdownLibraryIndex.fileName)
        let unavailable = Library(location: location, openExisting: true, requireExistingFolder: true)
        XCTAssertTrue(unavailable.isReadOnly)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))

        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let document = MarkdownLibraryIndex.file(for: note.id, nextTo: location)
        try Data("外部更改".utf8).write(to: document)
        library.updateNote(note.id) { $0.body = "应用内更改" }
        XCTAssertNotNil(library.storageError)
        XCTAssertEqual(library.data.notes.first?.body, "应用内更改")
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), "外部更改")
        XCTAssertEqual(Library(location: location, openExisting: true).data.notes.first?.body, "外部更改")
    }

    @MainActor
    func testGroupsTemplatesAndDocumentsRoundTrip() throws {
        let location = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdesk-library-\(UUID().uuidString)/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let templateID = try XCTUnwrap(library.saveTemplate(id: nil, name: "工作记录", title: "{{date}} 记录", body: "## 待办"))
        let groupID = try XCTUnwrap(library.saveGroup(name: "  工作  ", templateID: templateID))
        XCTAssertNil(library.saveGroup(name: "  ", templateID: templateID))
        let template = library.template(for: groupID)
        let noteID = try XCTUnwrap(library.createNote(group: groupID, template: template))
        library.updateNote(noteID) { $0.body += "\n核对账单" }
        let reloaded = Library(location: location)
        XCTAssertEqual(reloaded.data.groups.first { $0.id == groupID }?.name, "工作")
        XCTAssertEqual(reloaded.template(for: groupID).id, templateID)
        XCTAssertEqual(reloaded.notes(in: groupID, matching: "账单").map(\.id), [noteID])
        XCTAssertTrue(reloaded.notes(in: groupID).first?.title.hasSuffix(" 记录") == true)
        XCTAssertEqual(reloaded.saveGroup(id: groupID, name: "归档", templateID: templateID), groupID)
        XCTAssertEqual(reloaded.data.groups.first { $0.id == groupID }?.name, "归档")
        XCTAssertEqual(reloaded.saveTemplate(id: templateID, name: "归档模板", title: "新标题", body: ""), templateID)
        XCTAssertEqual(reloaded.template(for: groupID).title, "新标题")
        reloaded.updateNote(noteID) { $0.groupID = nil }
        XCTAssertTrue(reloaded.notes(in: groupID).isEmpty)
        XCTAssertEqual(Library(location: location).notes(in: nil, matching: "账单").first?.id, noteID)
        XCTAssertNil(reloaded.storageError)
    }

    @MainActor
    func testDiaryReusesSameDayAfterReopening() throws {
        let location = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdesk-diary-\(UUID().uuidString)/Library.json")
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try XCTUnwrap(library.openDiary(date: day))
        XCTAssertEqual(library.createNote(group: library.diaryGroupID, template: .diary, date: day), first)
        let reloaded = Library(location: location)
        XCTAssertEqual(reloaded.openDiary(date: day), first)
        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: day))
        XCTAssertNotEqual(reloaded.openDiary(date: tomorrow), first)
        let note = try XCTUnwrap(reloaded.data.notes.first { $0.id == first })
        XCTAssertEqual(note.groupID, reloaded.diaryGroupID)
        XCTAssertTrue(note.body.contains("明日计划"))
    }

    @MainActor
    func testUnreadableLibraryPreservesExistingData() throws {
        let location = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdesk-corrupt-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: location) }
        let bytes = Data("Incomplete data".utf8)
        try bytes.write(to: location)
        let library = Library(location: location)
        XCTAssertTrue(library.isReadOnly)
        XCTAssertNotNil(library.storageError)
        XCTAssertNil(library.createNote(group: nil, template: .blank))
        XCTAssertEqual(try Data(contentsOf: location), bytes)
    }

    func testScopesLimitExactlyWhatReachesThePrompt() throws {
        let group = NoteGroup(name: "甲", templateID: NoteTemplate.blank.id)
        let note = Note(groupID: group.id, title: "私有标题", body: "可分享 🗓️ 私有正文")
        let outside = Note(title: "其他范围", body: "无关正文")
        let selection = try XCTUnwrap(ChatContext.make(
            scope: .selection, note: note, selection: "可分享 🗓️", group: group, notes: [note, outside]
        ))
        let prompt = try selection.prompt(question: "改写", history: [])
        XCTAssertTrue(prompt.contains("可分享 🗓️"))
        XCTAssertFalse(prompt.contains(note.title))
        XCTAssertFalse(prompt.contains("私有正文"))
        XCTAssertFalse(prompt.contains(outside.body))
        XCTAssertNil(ChatContext.make(scope: .selection, note: note, selection: " \n", group: group, notes: []))
        XCTAssertNil(ChatContext.make(scope: .group, note: note, selection: "", group: group, notes: [outside]))

        let whole = try XCTUnwrap(ChatContext.make(scope: .document, note: note, selection: "", group: group, notes: [outside]))
        XCTAssertEqual(whole.content, "# \(note.title)\n\n\(note.body)")
        let scopedGroup = try XCTUnwrap(ChatContext.make(scope: .group, note: note, selection: "", group: group, notes: [note, outside]))
        XCTAssertEqual(scopedGroup.content, whole.content)
        let second = Note(groupID: group.id, title: "下一篇", body: "保留分隔线和原正文\r\n")
        let multiple = try XCTUnwrap(ChatContext.make(scope: .group, note: note, selection: "",
                                                     group: group, notes: [second, outside, note]))
        XCTAssertEqual(multiple.label, "甲 · 2 篇")
        XCTAssertEqual(Data(multiple.content.utf8),
                       Data("# 下一篇\n\n\(second.body)\n\n---\n\n\(whole.content)".utf8))
    }

    func testDiscoversAndExecutesCLIAdapters() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-cli-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixtures = [
            AgentKind.codex: #"{"type":"item.completed","item":{"type":"agent_message","text":"codex-ok"}}"#,
            AgentKind.claude: #"{"result":"claude-ok","is_error":false}"#,
            AgentKind.hermes: #"{"type":"result","exit_code":0,"text":"hermes-ok"}"#,
            AgentKind.kimi: "kimi-ok"
        ]
        for (kind, result) in fixtures {
            let url = directory.appendingPathComponent(kind.rawValue)
            let script = "#!/bin/sh\nIFS= read -r prompt\n[ \"$prompt\" = 'fixture prompt' ] || exit 42\nprintf '%s\\n' '\(result)'\n"
            try Data(script.utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        let agents = InstalledAgent.discover(home: directory, environment: ["PATH": directory.path])
        XCTAssertEqual(agents.map(\.kind), AgentKind.allCases)
        for agent in agents {
            XCTAssertEqual(agent.executable.deletingLastPathComponent().path, directory.path)
            let answer = try await agent.ask("fixture prompt\n")
            XCTAssertEqual(answer, "\(agent.kind.rawValue)-ok")
        }
    }

    func testAgentsReturnErrorsAndTimeout() async throws {
        let executable = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-slow-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: executable) }
        try Data("#!/bin/sh\nexec /bin/sleep 30\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let agent = InstalledAgent(kind: .codex, executable: executable)
        do {
            _ = try await agent.ask("不要发送真实数据", timeout: .milliseconds(200))
            XCTFail("预期超时")
        } catch AgentError.timeout {}
        XCTAssertThrowsError(try AgentKind.codex.reply(from: Data("{}".utf8)))
        XCTAssertThrowsError(try AgentKind.claude.reply(from: Data(#"{"result":"Login required","is_error":true}"#.utf8)))
        XCTAssertThrowsError(try AgentKind.hermes.reply(from: Data(#"{"type":"result","exit_code":0,"text":"⚠️ No reply: provider failed"}"#.utf8)))
        XCTAssertThrowsError(try AgentKind.kimi.reply(from: Data("Error code: 401".utf8)))
    }

    @MainActor
    func testAppBundlesTheBrandImageForEachSupportedAgent() {
        for kind in AgentKind.allCases {
            XCTAssertNotNil(NSImage(named: "agent-\(kind.rawValue)"), kind.title)
        }
    }

    @MainActor
    func testChatRetainsMessagesAcrossEditsToTheSameDocument() async throws {
        let executable = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-chat-\(UUID())")
        defer { try? FileManager.default.removeItem(at: executable) }
        let script = """
        #!/bin/sh
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"fixture reply"}}'
        """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let chat = ChatSession()
        chat.refresh([InstalledAgent(kind: .codex, executable: executable)])
        let noteID = UUID()
        let original = ChatContext(scope: .document, sourceID: noteID, label: "原文", content: "第一段")
        chat.input = "提炼这段"
        chat.send(context: original)
        for _ in 0..<60 where chat.running { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(chat.messages.map(\.text), ["提炼这段", "fixture reply"])

        chat.updateContext(ChatContext(scope: .document, sourceID: noteID, label: "新标题", content: "编辑后的正文"))
        XCTAssertEqual(chat.messages.count, 2)
        chat.updateContext(ChatContext(scope: .document, sourceID: UUID(), label: "另一篇", content: "不同资料"))
        XCTAssertTrue(chat.messages.isEmpty)
    }
}
