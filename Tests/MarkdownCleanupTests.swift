import Foundation
import XCTest
@testable import InkDesk

final class MarkdownCleanupTests: XCTestCase {
    func testSidebarPreviewSkipsEditorBreaksWithoutChangingMarkdown() {
        let markdown = "<br />\n\n \t\r\n<BR/>\r\n## 进度<br>已完成"
        let note = Note(title: "12月18日汇报", body: markdown)
        XCTAssertEqual(note.sidebarPreview, "进度 已完成")
        XCTAssertEqual(note.body, markdown)
        XCTAssertEqual(Note(title: "", body: "<br><br />\n  ").sidebarPreview, "空白文档")
        XCTAssertEqual(Note(title: "", body: "\n#\n<br /> 正文").sidebarPreview, "正文")
        XCTAssertEqual(Note(title: "", body: "C#").sidebarPreview, "C#")
        XCTAssertEqual(Note(title: "", body: "示例 `<br />`").sidebarPreview, "示例 `<br />`")
    }

    @MainActor
    func testPreviewApplyAndReopenMixedLibrary() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-cleanup-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.json")
        let library = Library(location: location)
        let reportID = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        let report = "##季度实施计划\n\n\n| 阶段 | 时间 |\n| 验证 | 一月 |\n| 开放 | 二月 |\n"
        library.updateNote(reportID) { $0.body = report }
        let reviewID = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        let review = "\u{FEFF}# 指标复盘\r\n\r\n\r\n*   核对支付成功率\r\n*   保留失败原因\r\n"
        library.updateNote(reviewID) {
            $0.title = "产品运营复盘"
            $0.body = review
        }
        let cleanID = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        let clean = "# 工程记录\n\n```swift\nlet message = \"x|y\"\n\n```\n\n> 原始说明\n"
        library.updateNote(cleanID) { $0.title = "工程手记"; $0.body = clean }
        let moment = Date(timeIntervalSince1970: 1_767_538_798)
        let capture = try library.captureInspiration("保留这条灵感和时间", at: moment)
        let info = try XCTUnwrap(library.data.notes.first(where: { $0.id == capture }))
        let originalIndex = try Data(contentsOf: location)
        let reportFile = MarkdownLibraryIndex.file(for: reportID, nextTo: location)

        let notes = library.data.notes
        var generated: MarkdownCleanupPlan?
        var latestCheck = 0
        for try await update in MarkdownCleanupPlan.updates(for: notes) {
            switch update {
            case .checked(let count):
                XCTAssertGreaterThan(count, latestCheck)
                XCTAssertLessThanOrEqual(count, notes.count)
                latestCheck = count
            case .ready(let plan):
                generated = plan
            }
        }
        let preview = try XCTUnwrap(generated)
        XCTAssertEqual(preview.originals.count, library.data.notes.count)
        XCTAssertEqual(Set(preview.changes.map(\.id)), [reportID, reviewID])
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)
        XCTAssertEqual(try Data(contentsOf: reportFile), Data(report.utf8))

        try library.applyMarkdownCleanup(preview)
        let reloaded = Library(location: location, openExisting: true)
        let formatted = try XCTUnwrap(reloaded.data.notes.first(where: { $0.id == reportID }))
        XCTAssertEqual(formatted.title, "季度实施计划")
        XCTAssertEqual(formatted.body, "| 阶段 | 时间 |\n| --- | --- |\n| 验证 | 一月 |\n| 开放 | 二月 |\n")
        XCTAssertEqual(try Data(contentsOf: reportFile), Data(formatted.body.utf8))
        let reviewed = try XCTUnwrap(reloaded.data.notes.first(where: { $0.id == reviewID }))
        XCTAssertEqual(reviewed.title, "产品运营复盘")
        XCTAssertEqual(Data(reviewed.body.utf8), Data("\u{FEFF}# 指标复盘\r\n\r\n- 核对支付成功率\r\n- 保留失败原因\r\n".utf8))
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: cleanID, nextTo: location)), Data(clean.utf8))
        XCTAssertEqual(reloaded.data.notes.first(where: { $0.id == capture })?.body, info.body)
        XCTAssertEqual(reloaded.data.notes.first(where: { $0.id == capture })?.title, info.title)
        XCTAssertTrue(try MarkdownCleanupPlan.prepare(reloaded.data.notes).changes.isEmpty)
    }

    @MainActor
    func testCleansExistingTitledNotesWithEditorBlankParagraphs() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-cleanup-breaks-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.json")
        let library = Library(location: location)
        let repeated = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        library.updateNote(repeated) {
            $0.title = "垃圾"
            $0.body = "## 垃圾\n\n<br />\n\n什么是垃圾\n\n<br />\n\n<br />\n\n我不懂\n\n"
        }
        let mixed = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        library.updateNote(mixed) {
            $0.title = "项目汇报"
            $0.body = "## 进度\n\n两个模块正常推进。\n\n检测cvev dev dfs  sdv\n\n<br />\n\n<br />\n\n## 下一步\n\n继续验证。"
        }
        let plan = try MarkdownCleanupPlan.prepare(library.data.notes)
        XCTAssertEqual(Set(plan.changes.map(\.id)), [repeated, mixed])
        XCTAssertTrue(plan.changes.allSatisfy { !$0.titleChanged })
        try library.applyMarkdownCleanup(plan)
        let saved = Library(location: location, openExisting: true)
        XCTAssertEqual(saved.data.notes.first { $0.id == repeated }?.body, "什么是垃圾\n\n我不懂\n")
        XCTAssertEqual(saved.data.notes.first { $0.id == mixed }?.body,
                       "## 进度\n\n两个模块正常推进。\n\n检测 cvev dev dfs sdv\n\n## 下一步\n\n继续验证。")
        XCTAssertTrue(try MarkdownCleanupPlan.prepare(saved.data.notes).changes.isEmpty)
    }

    @MainActor
    func testExternalChangeAndStalePreviewDoNotWriteAnyNotes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-cleanup-conflict-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appendingPathComponent("Library.json")
        let library = Library(location: location)
        let first = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        let second = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        let before = "##待排版\n\n\n内容。"
        library.updateNote(first) { $0.body = before }
        library.updateNote(second) { $0.body = before }
        let preview = try MarkdownCleanupPlan.prepare(library.data.notes)
        XCTAssertEqual(preview.changes.count, 2)

        library.updateNote(first) { $0.title = "作者手动改标题" }
        XCTAssertThrowsError(try library.applyMarkdownCleanup(preview)) { error in
            guard case MarkdownCleanupError.libraryChanged = error else { return XCTFail("\(error)") }
        }
        let fresh = try MarkdownCleanupPlan.prepare(library.data.notes)
        let external = Data("其他编辑器的新内容\n".utf8)
        let secondFile = MarkdownLibraryIndex.file(for: second, nextTo: location)
        let indexBytes = try Data(contentsOf: location)
        try external.write(to: secondFile, options: .atomic)
        XCTAssertThrowsError(try library.applyMarkdownCleanup(fresh)) { error in
            guard case MarkdownLibraryError.changedOutsideApp = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(try Data(contentsOf: location), indexBytes)
        XCTAssertEqual(try Data(contentsOf: secondFile), external)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: first, nextTo: location)), Data(before.utf8))
    }
}
