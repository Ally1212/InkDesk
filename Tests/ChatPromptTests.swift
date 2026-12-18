import XCTest
@testable import InkDesk

final class ChatPromptTests: XCTestCase {
    func testDefaultsDistinguishMissingFromAnEmptySavedCollection() throws {
        XCTAssertEqual(ChatPrompt.load(Data()), ChatPrompt.builtIns)
        XCTAssertEqual(ChatPrompt.load(Data("{".utf8)), ChatPrompt.builtIns)
        XCTAssertEqual(ChatPrompt.load(try JSONEncoder().encode([ChatPrompt]())), [])
    }

    func testPromptRoundTripsAndInsertionPreservesExistingDraft() throws {
        let draft = ChatPrompt(title: " 会议纪要 ", text: " 请提取待办和负责人。\n")
        let prompt = try XCTUnwrap(draft.sanitized())
        XCTAssertEqual(ChatPrompt.load(try JSONEncoder().encode([prompt])), [prompt])
        XCTAssertEqual(prompt.title, "会议纪要")
        XCTAssertEqual(prompt.inserted(into: " \n"), "请提取待办和负责人。")
        XCTAssertEqual(prompt.inserted(into: "把周会和复盘分开。"), "把周会和复盘分开。\n\n请提取待办和负责人。")
        XCTAssertNil(ChatPrompt(title: "会议纪要", text: " ").sanitized())
    }
}
