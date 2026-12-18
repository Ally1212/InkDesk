import AppKit
import Foundation
import WebKit

@main @MainActor
struct Performance {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task {
            do {
                if CommandLine.arguments.count > 1 {
                    let page = URL(fileURLWithPath: CommandLine.arguments[1])
                    let document = (0..<40).map { "## 段落 \($0)\n\nUTF-8 notes, $x^2$ and **bold**." }
                        .joined(separator: "\n\n")
                    for _ in 0..<8 { try await EditorLoad.measure(page, markdown: document) }
                } else {
                    try measureLibrary()
                }
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
        app.run()
    }

    static func measureLibrary() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "inkdesk-perf-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let documents = folder.appending(path: "Markdown")
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let location = folder.appending(path: ".wenye-library.json")
        let group = NoteGroup(name: "工作", templateID: "blank")
        let body = String(repeating: "中文和 Markdown **示例**。\n\n", count: 100)
        let notes = (0..<2_000).map { i in
            Note(groupID: group.id, title: "文档 \(i)",
                 body: body + (i.isMultiple(of: 20) ? "\n独特标记" : ""),
                 modified: Date(timeIntervalSinceReferenceDate: Double(i)))
        }
        let snapshot = LibrarySnapshot(groups: [group], notes: notes, templates: [])
        try JSONEncoder().encode(MarkdownLibraryIndex(snapshot)).write(to: location)
        for note in notes {
            try Data(note.body.utf8).write(to: MarkdownLibraryIndex.file(for: note.id, nextTo: location))
        }

        for i in 0..<8 {
            var library: Library!
            sample("打开 2000 篇库") {
                library = Library(location: location, openExisting: true)
                precondition(library.data.notes.count == notes.count && library.storageError == nil)
            }
            sample("同一侧栏重复读取 100 次") {
                for _ in 0..<100 { precondition(library.notes(in: nil).count == notes.count) }
            }
            sample("同一正文搜索重复读取 10 次") {
                let query = i.isMultiple(of: 2) ? "独特标记" : "  独特标记"
                for _ in 0..<10 {
                    precondition(library.notes(in: nil, matching: query).count == 100)
                }
            }
            sample("准备并生成 2000 篇分组对话原文") {
                let context = ChatContext.make(scope: .group, note: nil, selection: "", group: group, notes: notes)
                let markdown = context?.content ?? ""
                precondition(markdown.hasPrefix("# 文档 0\n\n") && markdown.utf8.count > 6_800_000)
            }
            sample("准备 2000 篇分组对话上下文") {
                let context = ChatContext.make(scope: .group, note: nil, selection: "", group: group, notes: notes)
                precondition(context?.label == "工作 · 2000 篇")
            }
            sample("正文修改并写入 Markdown 和索引") {
                library.updateNote(notes[i].id) { $0.body += "\n\(i)" }
                precondition(library.storageError == nil)
            }
        }

        let duplicates = (0..<800).map { _ in Note(groupID: group.id, title: "未命名文档", body: "你好") }
        let export = LibrarySnapshot(groups: [group], notes: duplicates, templates: [])
        for _ in 0..<6 {
            try sample("ZIP 导出 800 篇同名文档") {
                let archive = try MarkdownArchive.create(from: export)
                precondition(archive.data.count > 800)
            }
        }
    }

    static func sample<T>(_ name: String, _ run: () throws -> T) rethrows -> T {
        let start = DispatchTime.now()
        let result = try run()
        report(name, start: start)
        return result
    }

    static func report(_ name: String, start: DispatchTime) {
        let millis = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
        print("\(name)\t\(String(format: "%.3f", millis))")
    }
}

@MainActor
private final class EditorLoad: NSObject, WKScriptMessageHandler {
    var event: WysiwygMessage?

    static func measure(_ page: URL, markdown: String) async throws {
        let observer = EditorLoad()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let scripts = configuration.userContentController
        scripts.add(observer, name: "wenyeEditor")
        scripts.addUserScript(WKUserScript(
            source: WysiwygEditor.Bootstrap(markdown: markdown, editable: true).script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        defer { scripts.removeScriptMessageHandler(forName: "wenyeEditor") }

        let start = DispatchTime.now()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 640), configuration: configuration)
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        for _ in 0..<1_500 {
            switch observer.event {
            case .ready:
                let ready = try await view.evaluateJavaScript("""
                    document.querySelectorAll('.ProseMirror h2').length === 40
                      && document.querySelectorAll('.ProseMirror .katex').length === 40
                    """) as? Bool
                guard ready == true else { throw CocoaError(.fileReadCorruptFile) }
                let fontLoaded = try await view.callAsyncJavaScript("""
                    return (await document.fonts.load('16px KaTeX_Main'))
                        .some(face => face.status === 'loaded')
                    """, arguments: [:], in: nil, contentWorld: .page) as? Bool
                guard fontLoaded == true else { throw CocoaError(.fileReadCorruptFile) }
                Performance.report("WebKit 加载 40 段与公式", start: start)
                return
            case .error(let reason): throw NSError(domain: reason, code: 1)
            default: try await Task.sleep(for: .milliseconds(5))
            }
        }
        throw CocoaError(.fileReadUnknown)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        switch WysiwygMessage.parse(message.body) {
        case .ready: event = .ready
        case .error(let reason): event = .error(reason)
        default: break
        }
    }
}
