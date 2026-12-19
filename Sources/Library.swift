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

struct Note: Codable, Identifiable, Sendable {
    var id = UUID()
    var groupID: UUID?
    var title: String
    var body: String
    var modified = Date()
    var diaryDay: String?
    var inspirationVolume: Int?
    var inspirationDay: String?

    var isInspiration: Bool { inspirationDay != nil || inspirationVolume != nil }

    var sidebarPreview: String {
        if isInspiration, let latest = InspirationTimeline.latestPreview(in: body) { return latest }
        var remaining = body[...]
        while !remaining.isEmpty {
            let line = remaining.prefix { !$0.isNewline }
            if let preview = Self.previewLine(line) { return preview }
            remaining = remaining[line.endIndex...].drop(while: \.isNewline)
        }
        return "空白文档"
    }

    static func previewLine(_ line: Substring) -> String? {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.contains("<") {
            // Preserve Markdown code spans and escaped tags in examples.
            text = text.replacing(#/`+[^`]+`+|\\<|(?i:<br\s*/?\s*>)/#) { match in
                match.0.first == "<" ? " " : String(match.0)
            }
            text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        if text.hasPrefix("#") {
            let content = text.drop(while: { $0 == "#" })
            if content.isEmpty || content.first?.isWhitespace == true {
                text = content.trimmingCharacters(in: .whitespaces)
            }
        }
        return text.isEmpty ? nil : text
    }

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
    private(set) var data: LibrarySnapshot {
        didSet { noteList = nil }
    }
    private(set) var storageError: String?
    private(set) var isReadOnly = false
    let location: URL
    private var dirtyBodies: Set<UUID> = []
    private var savedBodies: [UUID: String] = [:]
    private var savedIndex: Data?
    private let requireExistingFolder: Bool
    @ObservationIgnored private var noteList: NoteList?

    private struct NoteList {
        let group: UUID?
        let ordered: [Note]
        var search = ""
        var matches: [Note] = []
    }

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
        // Track the snapshot even on cache hits so SwiftUI still observes writes.
        let notes = data.notes
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: NoteList
        if let cached = noteList, cached.group == group {
            list = cached
        } else {
            let ordered = notes.filter { Self.includes($0, in: group) }.sorted {
                if group == InspirationTimeline.groupID, $0.inspirationDay != $1.inspirationDay {
                    return ($0.inspirationDay ?? "") > ($1.inspirationDay ?? "")
                }
                return $0.modified > $1.modified
            }
            list = NoteList(group: group, ordered: ordered)
            noteList = list
        }
        if search.isEmpty { return list.ordered }
        // Canonically equivalent inputs can differ in Foundation's localized matching.
        if !list.search.utf8.elementsEqual(search.utf8) {
            list.search = search
            list.matches = list.ordered.filter {
                $0.title.localizedStandardContains(search) || $0.body.localizedStandardContains(search)
            }
            noteList = list
        }
        return list.matches
    }

    func hasNotes(in group: UUID?) -> Bool {
        data.notes.contains { Self.includes($0, in: group) }
    }

    private static func includes(_ note: Note, in group: UUID?) -> Bool {
        if let group { return note.groupID == group }
        return !note.isInspiration && note.groupID != InspirationTimeline.groupID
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
        let previous = data.notes[index]
        var updated = previous
        change(&updated)
        if previous.isInspiration {
            let (title, body) = (updated.title, updated.body)
            updated = previous
            updated.title = title
            updated.body = body
        }
        if updated.body.utf8.count != previous.body.utf8.count
            || !updated.body.utf8.elementsEqual(previous.body.utf8) {
            dirtyBodies.insert(id)
        }
        updated.modified = .now
        data.notes[index] = updated
        persist()
    }

    func applyMarkdownCleanup(_ plan: MarkdownCleanupPlan) throws {
        guard !plan.changes.isEmpty else { return }
        guard !isReadOnly else { throw MarkdownCleanupError.readOnly }
        guard dirtyBodies.isEmpty, storageError == nil else { throw MarkdownCleanupError.unsavedChanges }
        let originals = Dictionary(uniqueKeysWithValues: plan.originals.map { ($0.id, $0) })
        guard data.notes.count == originals.count, data.notes.allSatisfy({ note in
            guard let original = originals[note.id] else { return false }
            return original.title == note.title && original.body.utf8.elementsEqual(note.body.utf8)
        }) else { throw MarkdownCleanupError.libraryChanged }

        try validateStorage()
        let files = try Dictionary(uniqueKeysWithValues: data.notes.map { note in
            let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true,
                  try Self.readIfPresent(file) == Data(note.body.utf8) else {
                throw MarkdownLibraryError.changedOutsideApp(note.displayTitle)
            }
            return (note.id, file)
        })

        let changes = Dictionary(uniqueKeysWithValues: plan.changes.map { ($0.id, $0) })
        var updated = data
        for index in updated.notes.indices {
            guard let change = changes[updated.notes[index].id] else { continue }
            updated.notes[index].title = change.title
            updated.notes[index].body = change.body
        }
        let encoded = try JSONEncoder().encode(MarkdownLibraryIndex(updated))

        var written: [(MarkdownCleanupChange, URL)] = []
        do {
            for change in plan.changes where change.bodyChanged {
                guard let file = files[change.id],
                      try Self.readIfPresent(file) == Data(change.original.body.utf8) else {
                    throw MarkdownLibraryError.changedOutsideApp(change.original.displayTitle)
                }
                try Data(change.body.utf8).write(to: file, options: .atomic)
                written.append((change, file))
            }
            try validateStorage()
            try encoded.write(to: location, options: .atomic)
        } catch {
            var failedRestores: [String] = []
            for (change, file) in written.reversed() {
                do {
                    guard try Self.readIfPresent(file) == Data(change.body.utf8) else {
                        throw MarkdownLibraryError.changedOutsideApp(change.original.displayTitle)
                    }
                    try Data(change.original.body.utf8).write(to: file, options: .atomic)
                } catch {
                    failedRestores.append(change.original.displayTitle)
                }
            }
            if !failedRestores.isEmpty {
                let problem = MarkdownCleanupError.restoreFailed(failedRestores)
                storageError = problem.localizedDescription
                throw problem
            }
            throw error
        }

        savedIndex = encoded
        for change in plan.changes where change.bodyChanged { savedBodies[change.id] = change.body }
        data = updated
    }

    @discardableResult
    func deleteNote(_ id: UUID, fileManager: FileManager = .default) throws -> URL? {
        try deleteNotes([id], fileManager: fileManager).first
    }

    @discardableResult
    func deleteNotes(_ ids: Set<UUID>, fileManager: FileManager = .default) throws -> [URL] {
        guard !isReadOnly else { throw MarkdownLibraryError.readOnly }
        guard !ids.isEmpty else { return [] }
        let notes = data.notes.filter { ids.contains($0.id) }
        guard notes.count == ids.count else { throw CocoaError(.fileNoSuchFile) }
        if !dirtyBodies.isEmpty || storageError != nil {
            persist()
            if let storageError { throw MarkdownLibraryError.deletionFailed(storageError) }
        }
        try validateStorage()
        let sources = try notes.map { note -> (note: Note, file: URL, bytes: Data) in
            let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true,
                  let expected = savedBodies[note.id].map({ Data($0.utf8) }),
                  try Data(contentsOf: file) == expected else {
                throw MarkdownLibraryError.changedOutsideApp(note.displayTitle)
            }
            return (note, file, expected)
        }
        var snapshot = data
        snapshot.notes.removeAll { ids.contains($0.id) }
        let encoded = try JSONEncoder().encode(MarkdownLibraryIndex(snapshot))
        var moved: [(name: String, file: URL, trash: URL?)] = []
        do {
            for source in sources {
                guard try Self.readIfPresent(source.file) == source.bytes else {
                    throw MarkdownLibraryError.changedOutsideApp(source.note.displayTitle)
                }
                var destination: NSURL?
                try fileManager.trashItem(at: source.file, resultingItemURL: &destination)
                moved.append((source.note.displayTitle, source.file, destination as URL?))
            }
            try validateStorage()
            try encoded.write(to: location, options: .atomic)
        } catch {
            let deletionError = error
            var failed: [String] = []
            for item in moved.reversed() {
                do {
                    guard let trash = item.trash else { throw CocoaError(.fileNoSuchFile) }
                    try fileManager.moveItem(at: trash, to: item.file)
                } catch {
                    failed.append(item.trash?.path ?? item.name)
                }
            }
            if !failed.isEmpty {
                let message = "删除未完成，以下原文保留在废纸篓：\(failed.joined(separator: "、"))。"
                storageError = message
                throw MarkdownLibraryError.deletionFailed(message)
            }
            throw deletionError
        }
        data = snapshot
        savedIndex = encoded
        for id in ids { savedBodies.removeValue(forKey: id) }
        dirtyBodies.subtract(ids)
        return moved.compactMap(\.trash)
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
        try validateStorage()
        if let index = data.notes.firstIndex(where: { $0.inspirationDay == day }) {
            var note = data.notes[index]
            note.body = timeline.appending(text, to: note.body)
            note.modified = timestamp
            try writeBody(note)
            data.notes[index] = note
            return note.id
        }

        let groupID = InspirationTimeline.groupID
        let note = Note(groupID: groupID, title: day, body: timeline.appending(text, to: ""),
                        modified: timestamp, inspirationDay: day)
        var snapshot = data
        if !snapshot.groups.contains(where: { $0.id == groupID }) {
            snapshot.groups.append(NoteGroup(id: groupID, name: InspirationTimeline.groupName,
                                             templateID: NoteTemplate.blank.id))
        }
        snapshot.notes.append(note)
        let encoded = try JSONEncoder().encode(MarkdownLibraryIndex(snapshot))
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        guard try Self.readIfPresent(file) == nil else {
            throw MarkdownLibraryError.changedOutsideApp(note.displayTitle)
        }
        try writeBody(note)
        do {
            try validateStorage()
            try encoded.write(to: location, options: .atomic)
        } catch {
            savedBodies.removeValue(forKey: note.id)
            do {
                try validateDocumentFolders()
                let bytes = MarkdownFile(text: note.body).data
                if try Self.readIfPresent(file) == bytes { try FileManager.default.removeItem(at: file) }
            } catch {
                throw InspirationSaveError.library("保存未完成。请保留草稿，并检查 \(file.path)。\(error.localizedDescription)")
            }
            throw error
        }
        savedIndex = encoded
        data = snapshot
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
            if !dirtyBodies.isEmpty {
                for note in data.notes where dirtyBodies.contains(note.id) {
                    try writeBody(note)
                }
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
        try validateDocumentFolders()
    }

    private func validateDocumentFolders() throws {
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
