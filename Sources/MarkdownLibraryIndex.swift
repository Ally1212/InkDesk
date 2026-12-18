import Foundation

struct MarkdownLibraryIndex: Codable {
    static let fileName = ".wenye-library.json"
    static let documentsDirectory = "Markdown"
    static let inspirationsDirectory = "灵感"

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
        var inspirationVolume: Int?
        var inspirationDay: String?

        init(_ note: Note) {
            id = note.id
            groupID = note.groupID
            title = note.title
            modified = note.modified
            diaryDay = note.diaryDay
            inspirationVolume = note.inspirationVolume
            inspirationDay = note.inspirationDay
        }
    }

    init(_ snapshot: LibrarySnapshot) {
        groups = snapshot.groups
        notes = snapshot.notes.map(Entry.init)
        templates = snapshot.templates
    }

    static func file(for id: UUID, nextTo index: URL) -> URL {
        file(for: id, in: documents(nextTo: index))
    }

    static func file(for note: Note, nextTo index: URL) throws -> URL {
        try file(for: note, in: documents(nextTo: index))
    }

    private static func documents(nextTo index: URL) -> URL {
        index.deletingLastPathComponent().appending(path: documentsDirectory, directoryHint: .isDirectory)
    }

    private static func file(for id: UUID, in documents: URL) -> URL {
        documents.appending(path: id.uuidString.lowercased() + ".md", directoryHint: .notDirectory)
    }

    private static func file(for note: Note, in documents: URL) throws -> URL {
        guard let day = note.inspirationDay else { return file(for: note.id, in: documents) }
        guard InspirationTimeline.isValidDay(day), note.inspirationVolume == nil,
              note.groupID == InspirationTimeline.groupID else { throw MarkdownLibraryError.invalidIndex }
        return documents.appending(path: inspirationsDirectory, directoryHint: .isDirectory)
            .appending(path: day + ".md", directoryHint: .notDirectory)
    }

    func load(nextTo index: URL) throws -> LibrarySnapshot {
        guard formatVersion == 1 else { throw MarkdownLibraryError.unsupportedIndex }
        guard Set(notes.map(\.id)).count == notes.count else { throw MarkdownLibraryError.invalidIndex }
        let days = notes.compactMap(\.inspirationDay)
        guard Set(days).count == days.count else { throw MarkdownLibraryError.invalidIndex }
        let documents = Self.documents(nextTo: index)
        let loaded = try notes.map { entry in
            var note = Note(id: entry.id, groupID: entry.groupID, title: entry.title, body: "",
                            modified: entry.modified, diaryDay: entry.diaryDay,
                            inspirationVolume: entry.inspirationVolume, inspirationDay: entry.inspirationDay)
            let url = try Self.file(for: note, in: documents)
            let file = try MarkdownFile.read(from: url)
            note.body = file.text
            note.modified = !note.isInspiration ? entry.modified
                : (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? entry.modified
            return note
        }
        return LibrarySnapshot(groups: groups, notes: loaded, templates: templates)
    }
}

enum MarkdownLibraryError: LocalizedError {
    case unsupportedIndex, invalidIndex, indexChanged, symbolicLink, changedOutsideApp(String)
    case readOnly, deletionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedIndex: return "此笔记库由其他版本创建。"
        case .invalidIndex: return "笔记库索引格式无效。"
        case .indexChanged: return "笔记库索引已在磁盘上变动。请先保留当前未保存的内容。"
        case .symbolicLink: return "Markdown 或灵感子目录不能是符号链接。"
        case .changedOutsideApp(let title): return "「\(title)」的 Markdown 文件已在磁盘上变动。请先保留两份内容。"
        case .readOnly: return "当前笔记库无法写入，不能删除文档。"
        case .deletionFailed(let message): return message
        }
    }
}
