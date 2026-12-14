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

    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名文档" : title
    }
}

struct LibrarySnapshot: Codable {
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
                title: "欢迎使用墨笺",
                body: "在这里写下想保留的内容。\n\n## 开始写作\n\n在左栏创建分组，按 ⌘N 新建文档。你可以用 Markdown 写作，随时切换预览。\n\n## 和笔记对话\n\n打开右侧的 AI 面板，选择这台 Mac 上的 Agent。你可以发送整篇文档，也可以在编辑器里选中文字，只围绕这段内容提问。"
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

    init(location: URL) {
        self.location = location
        do {
            let stored = try Data(contentsOf: location)
            data = try JSONDecoder().decode(LibrarySnapshot.self, from: stored)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            data = .initial()
            persist()
        } catch {
            data = LibrarySnapshot(groups: [], notes: [], templates: [])
            storageError = "无法打开笔记库。请检查 \(location.path) 后重启应用。"
            isReadOnly = true
        }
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
            .sorted { $0.modified > $1.modified }
    }

    @discardableResult
    func saveGroup(id: UUID? = nil, name: String, templateID: String) -> UUID? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isReadOnly, !cleanName.isEmpty, templates.contains(where: { $0.id == templateID }) else {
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
        guard !isReadOnly else { return nil }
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
        guard !isReadOnly else { return nil }
        return insert(Note(groupID: group, title: title, body: file.text))
    }

    private func insert(_ note: Note) -> UUID {
        data.notes.append(note)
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
        change(&data.notes[index])
        data.notes[index].modified = .now
        persist()
    }

    func persist() {
        guard !isReadOnly else { return }
        do {
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(data).write(to: location, options: .atomic)
            storageError = nil
        } catch {
            storageError = "保存失败。\(error.localizedDescription)"
        }
    }
}
