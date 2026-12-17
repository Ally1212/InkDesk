import Foundation
import Observation

struct NoteGroup: Codable, Identifiable {
    var id = UUID()
    var name: String
    var templateID: String
}

struct NoteTemplate: Codable, Identifiable {
    var id: String
    var name: String
    var title: String
    var body: String

    static let blank = NoteTemplate(id: "blank", name: "空白文档", title: "未命名文档", body: "")
    static let diary = NoteTemplate(
        id: "diary", name: "日记", title: "{{date}} 日记",
        body: "## 今日记录\n\n\n## 今天的感受\n\n\n## 明日计划\n\n"
    )
    static let meeting = NoteTemplate(
        id: "meeting", name: "会议纪要", title: "{{date}} 会议纪要",
        body: "## 参会人\n\n\n## 讨论事项\n\n\n## 决定与待办\n\n"
    )
    static let builtIns = [blank, diary, meeting]
}

struct Note: Codable, Identifiable {
    var id = UUID()
    var groupID: UUID?
    var title: String
    var body: String
    var modified = Date()
    var diaryDay: String?
    var inspirationVolume: Int?
    var inspirationDay: String?

    var isInspiration: Bool { inspirationDay != nil || inspirationVolume != nil }

    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文档" : title
    }
}

struct LibrarySnapshot: Codable {
    static let starterTitle = "开始写作"
    static let originalStarterTitle = "欢迎使用墨笺"
    static let originalStarterBody = "在这里写下想保留的内容。\n\n## 开始写作\n\n在左栏创建分组，按 ⌘N 新建文档。你可以用 Markdown 写作，随时切换预览。\n\n## 和笔记对话\n\n打开右侧的 AI 面板，选择这台 Mac 上的 Agent。你可以发送整篇文档，也可以在编辑器里选中文字，只围绕这段内容提问。"

    var groups: [NoteGroup]
    var notes: [Note]
    var templates: [NoteTemplate]

    static func initial() -> Self {
        let writing = NoteGroup(name: "写作", templateID: NoteTemplate.blank.id)
        let journal = NoteGroup(name: "日记", templateID: NoteTemplate.diary.id)
        return Self(
            groups: [writing, journal],
            notes: [Note(
                groupID: writing.id,
                title: starterTitle,
                body: "在这里写下想保留的内容。\n\n## 新建和编辑\n\n按 ⌘N 新建文档。直接在排版后的文档里书写，Markdown 标题、列表、引用、表格和代码块会即时呈现。\n\n## 和笔记对话\n\n打开右侧的「笔记对话」，可以发送整篇文档、选中文字或当前分组。"
            )],
            templates: []
        )
    }
}

@MainActor @Observable
final class Library {
    private(set) var data: LibrarySnapshot
    private(set) var storageError: String?
    private(set) var isReadOnly = false
    let location: URL
    private var dirtyBodies: Set<UUID> = []
    private var savedBodies: [UUID: String] = [:]
    private var savedIndex: Data?
    private let requireExistingFolder: Bool

    init(location: URL, migrating legacyLocation: URL? = nil, openExisting: Bool = false,
         requireExistingFolder: Bool = false) {
        self.location = location
        self.requireExistingFolder = requireExistingFolder
        data = LibrarySnapshot(groups: [], notes: [], templates: [])
        do {
            var needsSave = false
            if let stored = try Self.readIfPresent(location) {
                let decoder = JSONDecoder()
                savedIndex = stored
                if let index = try? decoder.decode(MarkdownLibraryIndex.self, from: stored) {
                    data = try index.load(nextTo: location)
                    savedBodies = Dictionary(uniqueKeysWithValues: data.notes.map { ($0.id, $0.body) })
                } else {
                    guard location.lastPathComponent != MarkdownLibraryIndex.fileName else {
                        throw MarkdownLibraryError.invalidIndex
                    }
                    data = try decoder.decode(LibrarySnapshot.self, from: stored)
                    needsSave = true
                }
            } else if !openExisting {
                if let legacyLocation, let stored = try Self.readIfPresent(legacyLocation) {
                    data = try JSONDecoder().decode(LibrarySnapshot.self, from: stored)
                } else {
                    data = .initial()
                }
                needsSave = true
            } else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            if let index = data.notes.firstIndex(where: {
                $0.title == LibrarySnapshot.originalStarterTitle && $0.body == LibrarySnapshot.originalStarterBody
            }) {
                data.notes[index].title = LibrarySnapshot.starterTitle
                needsSave = true
            }
            if savedBodies.isEmpty { dirtyBodies = Set(data.notes.map(\.id)) }
            if needsSave { persist() }
        } catch {
            storageError = "无法打开笔记库。\(error.localizedDescription)"
            isReadOnly = true
        }
    }

    private static func readIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    var documentsFolder: URL {
        location.deletingLastPathComponent().appendingPathComponent(MarkdownLibraryIndex.documentsDirectory,
                                                                    isDirectory: true)
    }
    var templates: [NoteTemplate] { NoteTemplate.builtIns + data.templates }
    var diaryGroupID: UUID? { data.groups.first { $0.templateID == NoteTemplate.diary.id }?.id }

    func template(for group: UUID?) -> NoteTemplate {
        let id = data.groups.first { $0.id == group }?.templateID
        return templates.first { $0.id == id } ?? .blank
    }

    func notes(in group: UUID?, matching query: String = "") -> [Note] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return data.notes
            .filter { note in
                (group == nil || note.groupID == group)
                    && (search.isEmpty || note.title.localizedStandardContains(search)
                        || note.body.localizedStandardContains(search))
            }
            .sorted {
                if group == InspirationTimeline.groupID, $0.inspirationDay != $1.inspirationDay {
                    return ($0.inspirationDay ?? "") > ($1.inspirationDay ?? "")
                }
                return $0.modified > $1.modified
            }
    }

    @discardableResult
    func saveGroup(id: UUID? = nil, name: String, templateID: String) -> UUID? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isReadOnly, id != InspirationTimeline.groupID, !cleanName.isEmpty,
              templates.contains(where: { $0.id == templateID }) else {
            return nil
        }
        if let id, let index = data.groups.firstIndex(where: { $0.id == id }) {
            data.groups[index].name = cleanName
            data.groups[index].templateID = templateID
            persist()
            return id
        }
        let group = NoteGroup(name: cleanName, templateID: templateID)
        data.groups.append(group)
        persist()
        return group.id
    }

    func saveTemplate(id: String?, name: String, title: String, body: String) -> String? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isReadOnly, !cleanName.isEmpty else { return nil }
        let template = NoteTemplate(id: id ?? UUID().uuidString, name: cleanName, title: title, body: body)
        if let id, let index = data.templates.firstIndex(where: { $0.id == id }) {
            data.templates[index] = template
        } else {
            guard id == nil else { return nil }
            data.templates.append(template)
        }
        persist()
        return template.id
    }

    func createNote(group: UUID?, template: NoteTemplate, date: Date = .now) -> UUID? {
        guard !isReadOnly, group != InspirationTimeline.groupID else { return nil }
        let day = dateKey(date)
        let diaryDay = template.id == NoteTemplate.diary.id ? day : nil
        if let diaryDay, let existing = data.notes.first(where: { $0.diaryDay == diaryDay && $0.groupID == group }) {
            return existing.id
        }
        return insert(Note(
            groupID: group,
            title: template.title.replacingOccurrences(of: "{{date}}", with: day),
            body: template.body.replacingOccurrences(of: "{{date}}", with: day),
            diaryDay: diaryDay
        ))
    }

    func importMarkdown(_ file: MarkdownFile, title: String, group: UUID?) -> UUID? {
        guard !isReadOnly, group != InspirationTimeline.groupID else { return nil }
        return insert(Note(groupID: group, title: title, body: file.text))
    }

    private func insert(_ note: Note) -> UUID {
        data.notes.append(note)
        dirtyBodies.insert(note.id)
        persist()
        return note.id
    }

    func openDiary(date: Date = .now) -> UUID? {
        let day = dateKey(date)
        let diaries = data.notes.filter { $0.diaryDay == day }
        let existing = diaries.first { $0.groupID == diaryGroupID } ?? diaries.first
        if let existing { return existing.id }
        return createNote(group: diaryGroupID, template: .diary, date: date)
    }

    private func dateKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    func updateNote(_ id: UUID, change: (inout Note) -> Void) {
        guard !isReadOnly, let index = data.notes.firstIndex(where: { $0.id == id }) else { return }
        let oldBody = data.notes[index].body
        var updated = data.notes[index]
        change(&updated)
        if data.notes[index].isInspiration {
            data.notes[index].title = updated.title
            data.notes[index].body = updated.body
        } else {
            data.notes[index] = updated
        }
        if !data.notes[index].body.utf8.elementsEqual(oldBody.utf8) { dirtyBodies.insert(id) }
        data.notes[index].modified = .now
        persist()
    }

    @discardableResult
    func deleteNote(_ id: UUID, fileManager: FileManager = .default) throws -> URL? {
        guard !isReadOnly else { throw MarkdownLibraryError.readOnly }
        guard let note = data.notes.first(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        if !dirtyBodies.isEmpty || storageError != nil {
            persist()
            if let storageError { throw MarkdownLibraryError.deletionFailed(storageError) }
        }
        try validateStorage()
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true,
              let expected = savedBodies[id], try Data(contentsOf: file) == Data(expected.utf8) else {
            throw MarkdownLibraryError.changedOutsideApp(note.displayTitle)
        }
        var snapshot = data
        snapshot.notes.removeAll { $0.id == id }
        let encoded = try JSONEncoder().encode(MarkdownLibraryIndex(snapshot))
        var trashedURL: NSURL?
        try fileManager.trashItem(at: file, resultingItemURL: &trashedURL)
        do {
            try validateStorage()
            try encoded.write(to: location, options: .atomic)
        } catch {
            let deletionError = error
            do {
                guard let trashedURL else { throw CocoaError(.fileNoSuchFile) }
                try fileManager.moveItem(at: trashedURL as URL, to: file)
            } catch {
                let recovery = trashedURL?.path ?? note.displayTitle
                storageError = "删除未完成，原文保留在废纸篓：\(recovery)。无法恢复原路径：\(error.localizedDescription)"
                throw MarkdownLibraryError.deletionFailed(storageError ?? deletionError.localizedDescription)
            }
            throw deletionError
        }
        data = snapshot
        savedIndex = encoded
        savedBodies.removeValue(forKey: id)
        dirtyBodies.remove(id)
        return trashedURL as URL?
    }

    @discardableResult
    func captureInspiration(_ draft: String, at timestamp: Date = .now, timeZone: TimeZone = .current) throws -> UUID {
        guard !isReadOnly else { throw InspirationSaveError.readOnly }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw InspirationSaveError.empty }

        if storageError != nil {
            persist()
            if let storageError { throw InspirationSaveError.library(storageError) }
        }
        let timeline = InspirationTimeline(timestamp: timestamp, timeZone: timeZone)
        let day = timeline.day
        guard InspirationTimeline.isValidDay(day) else { throw MarkdownLibraryError.invalidIndex }
        let index: Int
        if let existing = data.notes.firstIndex(where: { $0.inspirationDay == day }) {
            index = existing
        } else {
            let groupID = InspirationTimeline.groupID
            if !data.groups.contains(where: { $0.id == groupID }) {
                data.groups.append(NoteGroup(id: groupID, name: InspirationTimeline.groupName, templateID: NoteTemplate.blank.id))
            }
            index = data.notes.count
            _ = insert(Note(groupID: groupID, title: day, body: "", modified: timestamp, inspirationDay: day))
            if let storageError { throw InspirationSaveError.library(storageError) }
        }

        var note = data.notes[index]
        note.body = timeline.appending(text, to: note.body)
        note.modified = timestamp
        try validateStorage()
        try writeBody(note)
        data.notes[index] = note
        return note.id
    }

    func persist() {
        guard !isReadOnly else { return }
        do {
            let folder = location.deletingLastPathComponent()
            if !requireExistingFolder {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
            }
            let documents = documentsFolder
            if !FileManager.default.fileExists(atPath: documents.path) {
                try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            }
            try validateStorage()
            for note in data.notes where dirtyBodies.contains(note.id) {
                try writeBody(note)
            }
            let encoded = try JSONEncoder().encode(MarkdownLibraryIndex(data))
            try encoded.write(to: location, options: .atomic)
            savedIndex = encoded
            storageError = nil
        } catch {
            storageError = "保存失败。\(error.localizedDescription)"
        }
    }

    private func validateStorage() throws {
        guard try Self.readIfPresent(location) == savedIndex else { throw MarkdownLibraryError.indexChanged }
        if try documentsFolder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw MarkdownLibraryError.symbolicLink
        }
        let inspirations = documentsFolder.appendingPathComponent(MarkdownLibraryIndex.inspirationsDirectory)
        if FileManager.default.fileExists(atPath: inspirations.path),
           try inspirations.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw MarkdownLibraryError.symbolicLink
        }
    }

    private func writeBody(_ note: Note) throws {
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        if note.inspirationDay != nil, !FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let bytes = MarkdownFile(text: note.body).data
        let stored = try Self.readIfPresent(file)
        if stored != bytes {
            let expected = savedBodies[note.id].map { Data($0.utf8) }
            guard stored == expected else { throw MarkdownLibraryError.changedOutsideApp(note.displayTitle) }
            try bytes.write(to: file, options: .atomic)
        }
        savedBodies[note.id] = note.body
        dirtyBodies.remove(note.id)
    }
}
