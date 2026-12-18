import SwiftUI

struct ChatReply {
    struct Block {
        let identity: Int
        let kind: PresentationIntent.Kind
        let parents: [PresentationIntent.IntentType]
        var text: AttributedString

        var listItems: [PresentationIntent.IntentType] {
            parents.filter {
                if case .listItem = $0.kind { return true }
                return false
            }
        }

        var quoteDepth: Int {
            parents.filter { $0.kind == .blockQuote }.count
        }
    }

    let blocks: [Block]

    init(_ source: String) {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
        guard let parsed = try? AttributedString(markdown: source, options: options),
              !parsed.characters.isEmpty else {
            blocks = [Block(identity: 0, kind: .paragraph, parents: [], text: AttributedString(source))]
            return
        }

        var result: [Block] = []
        for run in parsed.runs {
            let components = run.presentationIntent?.components ?? []
            let identity = components.first?.identity ?? 0
            let inline = run.inlinePresentationIntent ?? []
            var fragment = AttributedString(parsed[run.range])
            fragment.presentationIntent = nil
            if inline.contains(.softBreak) || inline.contains(.lineBreak) {
                fragment = AttributedString("\n")
            } else {
                if let url = run.link, !["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    fragment.link = nil
                }
                if inline.contains(.code) {
                    fragment.font = .system(.callout, design: .monospaced)
                }
            }

            if result.last?.identity != identity {
                result.append(Block(identity: identity, kind: components.first?.kind ?? .paragraph,
                                    parents: Array(components.dropFirst()), text: fragment))
            } else {
                result[result.count - 1].text.append(fragment)
            }
        }
        blocks = result
    }
}

struct ChatReplyView: View {
    let reply: ChatReply

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(rows, id: \.id) { row in
                switch row.content {
                case .block(let block, let marker, let text):
                    blockView(block, marker: marker, text: text)
                case .table(let columns, let cells):
                    tableView(columns: columns, cells: cells)
                }
            }
        }
        .font(.callout)
        .lineSpacing(4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Row {
        enum Content {
            case block(ChatReply.Block, marker: String?, text: AttributedString)
            case table(Int, [ChatReply.Block])
        }

        let id: Int
        var content: Content
    }

    private var rows: [Row] {
        var result: [Row] = []
        var seenListItems: Set<Int> = []
        for block in reply.blocks {
            if let table = block.parents.first(where: {
                if case .table = $0.kind { return true }
                return false
            }), case .table(let columns) = table.kind {
                if result.last?.id == table.identity, case .table(_, var cells) = result.last?.content {
                    cells.append(block)
                    result[result.count - 1].content = .table(columns.count, cells)
                } else {
                    result.append(Row(id: table.identity, content: .table(columns.count, [block])))
                }
                continue
            }

            var text = block.text
            var marker: String?
            if let item = block.listItems.first, seenListItems.insert(item.identity).inserted,
               case .listItem(let ordinal) = item.kind {
                let list = block.parents.drop(while: { $0.identity != item.identity }).dropFirst().first
                let taskPrefix = String(text.characters.prefix(4)).lowercased()
                if list?.kind == .orderedList {
                    marker = "\(ordinal)."
                } else if taskPrefix == "[ ] " || taskPrefix == "[x] " {
                    marker = taskPrefix == "[x] " ? "☑" : "☐"
                    let contentStart = text.characters.index(text.startIndex, offsetBy: 4)
                    text = AttributedString(text[contentStart...])
                } else {
                    marker = "•"
                }
            }
            result.append(Row(id: block.identity, content: .block(block, marker: marker, text: text)))
        }
        return result
    }

    private func blockView(_ block: ChatReply.Block, marker: String?, text: AttributedString) -> some View {
        let listDepth = block.listItems.count
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            if listDepth > 0 {
                listMarker(marker)
                    .foregroundStyle(Color.inkAccent)
                    .frame(minWidth: 13, alignment: .trailing)
            }
            blockContent(block.kind, text: text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(min(6, max(0, listDepth - 1))) * 12)
        .padding(.leading, block.quoteDepth > 0 ? 10 : 0)
        .overlay(alignment: .leading) {
            if block.quoteDepth > 0 {
                RoundedRectangle(cornerRadius: 1).fill(Color.inkAccent.opacity(0.42)).frame(width: 2)
            }
        }
    }

    @ViewBuilder
    private func listMarker(_ marker: String?) -> some View {
        if marker == "☑" {
            Image(systemName: "checkmark.square").accessibilityLabel("已完成")
        } else if marker == "☐" {
            Image(systemName: "square").accessibilityLabel("未完成")
        } else {
            Text(marker ?? "").monospacedDigit().accessibilityHidden(marker == nil || marker == "•")
        }
    }

    @ViewBuilder
    private func blockContent(_ kind: PresentationIntent.Kind, text: AttributedString) -> some View {
        switch kind {
        case .header(let level):
            Text(text)
                .font(.system(size: level < 3 ? 17 : 14, weight: .semibold))
                .padding(.top, 2)
                .accessibilityAddTraits(.isHeader)
                .textSelection(.enabled)
        case .codeBlock(let language):
            let code = text.characters.last == "\n" ? String(text.characters.dropLast()) : String(text.characters)
            VStack(alignment: .leading, spacing: 6) {
                if let language, !language.isEmpty {
                    Text(language).font(.caption2).foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    Text(code)
                        .font(.system(.caption, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: false)
                        .textSelection(.enabled)
                }
            }
            .padding(9)
            .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        case .thematicBreak:
            Divider()
        default:
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func tableView(columns: Int, cells: [ChatReply.Block]) -> some View {
        let groups = Dictionary(grouping: cells, by: { $0.parents.first?.identity ?? 0 })
        return ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 1, verticalSpacing: 1) {
                ForEach(groups.keys.sorted(), id: \.self) { row in
                    let rowCells = groups[row, default: []]
                    let header = rowCells.first?.parents.first?.kind == .tableHeaderRow
                    GridRow {
                        ForEach(0..<columns, id: \.self) { column in
                            tableCell(column, in: rowCells, header: header)
                        }
                    }
                }
            }
            .padding(1)
            .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func tableCell(_ column: Int, in cells: [ChatReply.Block], header: Bool) -> some View {
        let cell = cells.first {
            guard case .tableCell(let index) = $0.kind else { return false }
            return index == column
        }
        return Text(cell?.text ?? AttributedString())
            .fontWeight(header ? .semibold : .regular)
            .textSelection(.enabled)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(minWidth: 54, maxWidth: 190, alignment: .topLeading)
            .background(header ? Color.inkAccent.opacity(0.12) : Color.inkPaper)
    }
}
