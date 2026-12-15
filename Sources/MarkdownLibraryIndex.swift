import Foundation

struct MarkdownLibraryIndex: Codable {
    static let fileName = ".wenye-library.json"
    static let documentsDirectory = "Markdown"

    var formatVersion = 1
    var groups: [NoteGroup]
    var notes: [Entry]
    var templates: [NoteTemplate]

    struct Entry: Codable {
        var id: UUID
        var groupID: UUID?
        var title: String
        var modified: Date
        var diaryDay: String?

        init(_ note: Note) {
            id = note.id
            groupID = note.groupID
            title = note.title
            modified = note.modified
            diaryDay = note.diaryDay
        }
    }

    init(_ snapshot: LibrarySnapshot) {
        groups = snapshot.groups
        notes = snapshot.notes.map(Entry.init)
        templates = snapshot.templates
    }

    static func file(for id: UUID, nextTo index: URL) -> URL {
        index.deletingLastPathComponent()
            .appendingPathComponent(documentsDirectory, isDirectory: true)
            .appendingPathComponent(id.uuidString.lowercased())
            .appendingPathExtension("md")
    }

    func load(nextTo index: URL) throws -> LibrarySnapshot {
        guard formatVersion == 1 else { throw MarkdownLibraryError.unsupportedIndex }
        guard Set(notes.map(\.id)).count == notes.count else { throw MarkdownLibraryError.invalidIndex }
        let loaded = try notes.map { entry in
            let file = try MarkdownFile.read(from: Self.file(for: entry.id, nextTo: index))
            return Note(id: entry.id, groupID: entry.groupID, title: entry.title, body: file.text,
                        modified: entry.modified, diaryDay: entry.diaryDay)
        }
        return LibrarySnapshot(groups: groups, notes: loaded, templates: templates)
    }
}

enum MarkdownLibraryError: LocalizedError {
    case unsupportedIndex, invalidIndex, indexChanged, symbolicLink, changedOutsideApp(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedIndex: return "此笔记库由其他版本创建。"
        case .invalidIndex: return "笔记库索引格式无效。"
        case .indexChanged: return "笔记库索引已在磁盘上变动。请先保留当前未保存的内容。"
        case .symbolicLink: return "Markdown 子目录不能是符号链接。"
        case .changedOutsideApp(let title): return "「\(title)」的 Markdown 文件已在磁盘上变动。请先保留两份内容。"
        }
    }
}
