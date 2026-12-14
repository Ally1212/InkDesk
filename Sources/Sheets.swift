import SwiftUI

struct GroupSheet: View {
    let group: NoteGroup?
    let templates: [NoteTemplate]
    let save: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var templateID: String

    init(group: NoteGroup?, templates: [NoteTemplate], save: @escaping (String, String) -> Void) {
        self.group = group
        self.templates = templates
        self.save = save
        _name = State(initialValue: group?.name ?? "")
        _templateID = State(initialValue: group?.templateID ?? NoteTemplate.blank.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(group == nil ? "新建分组" : "编辑分组").font(.title2.weight(.semibold))
            TextField("分组名称", text: $name)
            Picker("新建文档默认模板", selection: $templateID) {
                ForEach(templates) { item in Text(item.name).tag(item.id) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("group-default-template")
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存分组") {
                    save(name, templateID)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 390)
    }
}

struct TemplateSheet: View {
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var id: String? = NoteTemplate.blank.id
    @State private var name = NoteTemplate.blank.name
    @State private var title = NoteTemplate.blank.title
    @State private var text = NoteTemplate.blank.body

    private var builtIn: Bool { NoteTemplate.builtIns.contains { $0.id == id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("文档模板").font(.title2.weight(.semibold))
                Spacer()
                Button("新建模板", systemImage: "plus") {
                    id = nil
                    name = ""
                    title = ""
                    text = ""
                }
            }
            HStack(spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(library.templates) { item in
                            Button {
                                id = item.id
                                name = item.name
                                title = item.title
                                text = item.body
                            } label: {
                                Text(item.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(id == item.id ? Color.inkAccent.opacity(0.15) : .clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(width: 140)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    TextField("模板名称", text: $name)
                        .disabled(builtIn)
                        .accessibilityIdentifier("template-name")
                    TextField("文档标题", text: $title)
                        .disabled(builtIn)
                        .accessibilityIdentifier("template-title")
                    Text("可用 {{date}} 插入创建当天的日期。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $text)
                        .font(.system(.body, design: .monospaced))
                        .disabled(builtIn)
                        .accessibilityLabel("模板正文")
                        .accessibilityIdentifier("template-body")
                        .border(.quaternary)
                }
            }
            HStack {
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存模板") {
                    if let saved = library.saveTemplate(id: id, name: name, title: title, body: text) {
                        id = saved
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(builtIn || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 610, height: 410)
    }
}
