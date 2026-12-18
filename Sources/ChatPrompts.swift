import Foundation

struct ChatPrompt: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title = ""
    var text = ""
    var icon = "text.bubble"

    static let defaultsKey = "chatPrompts"
    static let builtIns = [
        ChatPrompt(id: "summarize", title: "提炼要点",
                   text: "请用简短的项目符号总结笔记的要点，并单独列出明确的待办事项。", icon: "list.bullet"),
        ChatPrompt(id: "review", title: "检查表达",
                   text: "请找出表意不清或可以精简的地方，逐条给出修改建议。保留原文的观点和语气。", icon: "text.magnifyingglass"),
        ChatPrompt(id: "continue", title: "继续写作",
                   text: "请延续这篇笔记的结构和语气，接着写一段。需要补充事实时，请明确标注。", icon: "pencil.line")
    ]

    static func load(_ data: Data) -> [ChatPrompt] {
        (try? JSONDecoder().decode([ChatPrompt].self, from: data)) ?? builtIns
    }

    func sanitized() -> ChatPrompt? {
        var prompt = self
        prompt.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return prompt.title.isEmpty || prompt.text.isEmpty ? nil : prompt
    }

    func inserted(into draft: String) -> String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : draft + "\n\n" + text
    }
}
