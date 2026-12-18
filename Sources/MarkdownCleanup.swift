import Foundation
import JavaScriptCore

struct MarkdownCleanupChange: Sendable {
    let original: Note
    let title: String
    let body: String

    var id: UUID { original.id }
    var titleChanged: Bool { title != original.title }
    var bodyChanged: Bool { !body.utf8.elementsEqual(original.body.utf8) }
}

struct MarkdownCleanupPlan: Sendable {
    let originals: [Note]
    let changes: [MarkdownCleanupChange]

    static func updates(for notes: [Note]) -> AsyncThrowingStream<MarkdownCleanupUpdate, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let worker = Task.detached(priority: .userInitiated) {
                do {
                    let plan = try prepare(notes) { continuation.yield(.checked($0)) }
                    continuation.yield(.ready(plan))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in worker.cancel() }
        }
    }

    static func prepare(_ notes: [Note], onCheck: (Int) -> Void = { _ in }) throws -> Self {
        guard let resource = Bundle.main.url(forResource: "markdown-cleanup", withExtension: "js",
                                              subdirectory: "EditorAssets"),
              let context = JSContext() else { throw MarkdownCleanupError.parserUnavailable }
        let script = try String(contentsOf: resource, encoding: .utf8)
        context.evaluateScript(script, withSourceURL: resource)
        guard context.exception == nil, let formatter = context.objectForKeyedSubscript("WenyeMarkdownCleanup")?
            .objectForKeyedSubscript("format"), !formatter.isUndefined else {
            throw MarkdownCleanupError.parserUnavailable
        }

        var changes: [MarkdownCleanupChange] = []
        for (index, note) in notes.enumerated() {
            try Task.checkCancellation()
            let titleKey = note.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let hasPlaceholderTitle = titleKey.isEmpty ||
                titleKey.range(of: #"^(?:未命名(?:文档)?|无标题|新建文档|untitled(?: document)?)(?:[ -]?\d+)?$"#,
                               options: .regularExpression) != nil
            let canRename = hasPlaceholderTitle && !note.isInspiration && note.diaryDay == nil
            guard let output = formatter.call(withArguments: [note.body, canRename, note.isInspiration, note.title]),
                  context.exception == nil,
                  let values = output.toDictionary() as? [String: String],
                  let body = values["body"], let proposedTitle = values["title"] else {
                throw MarkdownCleanupError.invalidResult(note.displayTitle)
            }
            let title = canRename && !proposedTitle.isEmpty ? proposedTitle : note.title
            let change = MarkdownCleanupChange(original: note, title: title, body: body)
            if change.bodyChanged || change.titleChanged { changes.append(change) }
            onCheck(index + 1)
        }
        return Self(originals: notes, changes: changes)
    }
}

enum MarkdownCleanupUpdate: Sendable {
    case checked(Int)
    case ready(MarkdownCleanupPlan)
}

enum MarkdownCleanupError: LocalizedError {
    case parserUnavailable
    case invalidResult(String)
    case libraryChanged
    case readOnly
    case unsavedChanges
    case restoreFailed([String])

    var errorDescription: String? {
        switch self {
        case .parserUnavailable: return "无法加载 Markdown 整理工具。"
        case .invalidResult(let title): return "无法整理「\(title)」的 Markdown。"
        case .libraryChanged: return "整理期间笔记库已有变动，请重新点击整理。"
        case .readOnly: return "当前笔记库为只读。"
        case .unsavedChanges: return "笔记库有未保存的更改。请解决保存问题后再整理。"
        case .restoreFailed(let titles): return "整理中断，以下文档未能恢复原格式：\(titles.joined(separator: "、"))。请检查磁盘文件。"
        }
    }
}
