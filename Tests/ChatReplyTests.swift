import XCTest
@testable import InkDesk

final class ChatReplyTests: XCTestCase {
    func testSummaryFormattingAndOriginalTranscript() throws {
        let source = """
        **笔记要点**
        - **办公设备：** Mac mini
        - PPT 在测试中

        ### 明确待办
        7. 继续测试
           - [x] 分发测试包
        """
        let message = ChatMessage(role: .assistant, text: source)
        let reply = try XCTUnwrap(message.reply)
        XCTAssertEqual(reply.blocks.map { String($0.text.characters) },
                       ["笔记要点", "办公设备： Mac mini", "PPT 在测试中", "明确待办", "继续测试", "[x] 分发测试包"])
        XCTAssertEqual(reply.blocks[0].text.runs.first?.inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertEqual(reply.blocks[1].listItems.first?.kind, .listItem(ordinal: 1))
        XCTAssertEqual(reply.blocks[3].kind, .header(level: 3))
        XCTAssertEqual(reply.blocks[4].listItems.first?.kind, .listItem(ordinal: 7))
        XCTAssertEqual(reply.blocks[5].listItems.count, 2)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(message)) as? [String: Any])
        XCTAssertEqual(encoded["text"] as? String, source)
        XCTAssertNil(encoded["reply"])
        XCTAssertNil(ChatMessage(role: .user, text: source).reply)
    }

    func testPlainLineBreaksCodeQuotesTablesAndLinkSchemes() {
        let reply = ChatReply("""
        第一行
        第二行

        > 摘录

        ```swift
        let count = 2
        ```

        | 项目 | 状态 |
        | --- | --- |
        | PPT | 测试 |

        [网页](https://example.org) [文件](file:///tmp/test)
        """)
        XCTAssertEqual(String(reply.blocks[0].text.characters), "第一行\n第二行")
        XCTAssertEqual(reply.blocks[1].quoteDepth, 1)
        XCTAssertEqual(reply.blocks[2].kind, .codeBlock(languageHint: "swift"))
        XCTAssertEqual(String(reply.blocks[2].text.characters), "let count = 2\n")
        XCTAssertEqual(reply.blocks[3...6].map { String($0.text.characters) }, ["项目", "状态", "PPT", "测试"])
        XCTAssertEqual(reply.blocks[7].text.runs.compactMap(\.link).map(\.absoluteString), ["https://example.org"])
    }
}
