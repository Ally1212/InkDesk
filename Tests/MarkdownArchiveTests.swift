import Foundation
import XCTest
@testable import InkDesk

final class MarkdownArchiveTests: XCTestCase {
    func testArchiveExportNameHandlesUnsafeAndLongGroupTitles() {
        XCTAssertEqual(MarkdownArchive.exportName(from: "../旅行\\记录:今日\n"), "／旅行＼记录：今日")
        XCTAssertEqual(MarkdownArchive.exportName(from: "...\0\n"), "文页-Markdown")
        XCTAssertLessThanOrEqual(MarkdownArchive.exportName(from: String(repeating: "长", count: 200)).utf8.count, 180)
    }

    func testArchivePreservesGroupsAndOriginalMarkdownBytes() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("wenye-archive-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let writing = NoteGroup(name: "写作", templateID: "blank")
        let journal = NoteGroup(name: "日记", templateID: "diary")
        let empty = NoteGroup(name: "空分组", templateID: "blank")
        let original = "\u{FEFF}---\r\ntitle: 旅行\r\n---\r\n# 今天 🗓️\r\n- [x] 出门\r\n"
        let snapshot = LibrarySnapshot(groups: [writing, journal, empty], notes: [
            Note(groupID: writing.id, title: "旅行.MD", body: original),
            Note(groupID: journal.id, title: "今日记录", body: "![图片](data:image/png;base64,AAAA)\n"),
            Note(title: "随手记", body: "没有分组\n")
        ], templates: [])
        let archive = try MarkdownArchive.create(from: snapshot)
        XCTAssertEqual(archive.data.prefix(4), Data([0x50, 0x4b, 0x03, 0x04]))
        let root = try extract(archive, in: work)

        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("写作/旅行.md")), Data(original.utf8))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("日记/今日记录.md"), encoding: .utf8),
                       snapshot.notes[1].body)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("未分组/随手记.md"), encoding: .utf8),
                       snapshot.notes[2].body)
        XCTAssertEqual(try markdownFiles(in: root).count, 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("空分组").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(MarkdownLibraryIndex.fileName).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: work.appendingPathComponent("extracted/__MACOSX").path))
    }

    func testArchiveDisambiguatesFileAndGroupNames() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("wenye-collision-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let first = NoteGroup(name: "项目/计划", templateID: "blank")
        let second = NoteGroup(name: "项目／计划", templateID: "blank")
        let ungrouped = NoteGroup(name: "未分组", templateID: "blank")
        let snapshot = LibrarySnapshot(groups: [first, second, ungrouped], notes: [
            Note(groupID: first.id, title: "Same.MD", body: "first"),
            Note(groupID: first.id, title: "same.md", body: "second"),
            Note(groupID: first.id, title: "Same (2)", body: "third"),
            Note(groupID: first.id, title: "Same (3)", body: "reserved suffix"),
            Note(groupID: first.id, title: "Same", body: "skips reserved suffix"),
            Note(groupID: first.id, title: "Same", body: "continues numbering"),
            Note(groupID: first.id, title: "Café", body: "composed"),
            Note(groupID: first.id, title: "Cafe\u{0301}", body: "decomposed"),
            Note(groupID: second.id, title: "Same", body: "other group"),
            Note(groupID: ungrouped.id, title: "Same", body: "named group"),
            Note(title: "Same", body: "ungrouped"),
            Note(groupID: UUID(), title: "Same", body: "missing group")
        ], templates: [])
        let root = try extract(MarkdownArchive.create(from: snapshot), in: work)
        let files = try markdownFiles(in: root)
        let bodies = try files.map { try String(contentsOf: $0, encoding: .utf8) }

        XCTAssertEqual(files.count, snapshot.notes.count)
        XCTAssertEqual(Set(bodies), Set(snapshot.notes.map(\.body)))
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("项目／计划/Same.md"), encoding: .utf8), "first")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("项目／计划/same (2).md"), encoding: .utf8), "second")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("项目／计划/Same (4).md"), encoding: .utf8), "skips reserved suffix")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("项目／计划/Same (5).md"), encoding: .utf8), "continues numbering")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("项目／计划 (2)/Same.md"), encoding: .utf8), "other group")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("未分组/Same.md"), encoding: .utf8), "named group")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("未分组 (2)/Same.md"), encoding: .utf8), "ungrouped")
    }

    func testArchiveSanitizesUnsafeAndLongNames() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("wenye-path-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let group = NoteGroup(name: "..", templateID: "blank")
        let titles = ["../", "..", ".md", "a\\b:章节", String(repeating: "长", count: 200), "bad\0title\n", "  "]
        let notes = titles.enumerated().map { index, title in
            Note(groupID: group.id, title: title, body: "body-\(index)")
        }
        let snapshot = LibrarySnapshot(groups: [group], notes: notes, templates: [])
        let root = try extract(MarkdownArchive.create(from: snapshot), in: work)
        let files = try markdownFiles(in: root)

        XCTAssertEqual(files.count, notes.count)
        XCTAssertEqual(Set(try files.map { try String(contentsOf: $0, encoding: .utf8) }), Set(notes.map(\.body)))
        for file in files {
            XCTAssertEqual(file.deletingLastPathComponent().lastPathComponent, "未命名分组")
            XCTAssertFalse(file.lastPathComponent.hasPrefix("."))
            XCTAssertFalse(file.lastPathComponent.contains("\\"))
            XCTAssertFalse(file.lastPathComponent.contains(":"))
            XCTAssertLessThanOrEqual(file.lastPathComponent.utf8.count, 255)
        }
    }

    func testArchiveCanExportOnlyTheRequestedGroup() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("wenye-scope-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let group = NoteGroup(name: "分享", templateID: "blank")
        let outside = NoteGroup(name: "私人", templateID: "blank")
        let snapshot = LibrarySnapshot(groups: [group, outside], notes: [
            Note(groupID: group.id, title: "分享笔记", body: "允许导出的内容"),
            Note(groupID: outside.id, title: "私密笔记", body: "PRIVATE_MARKER"),
            Note(title: "其他笔记", body: "OUTSIDE_MARKER")
        ], templates: [])
        let root = try extract(MarkdownArchive.create(from: snapshot, groupID: group.id), in: work)
        let files = try markdownFiles(in: root)

        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(files.first), encoding: .utf8), "允许导出的内容")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["分享"])
    }

    func testArchiveContainsOnlySelectedDocuments() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("wenye-selection-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: work) }
        let group = NoteGroup(name: "写作", templateID: "blank")
        let notes = [
            Note(groupID: group.id, title: "甲", body: "第一份\r\n"),
            Note(groupID: group.id, title: "乙", body: "未选择"),
            Note(title: "丙", body: "第三份")
        ]
        let library = LibrarySnapshot(groups: [group], notes: notes, templates: [])
        let archive = try MarkdownArchive.create(from: library, selectedIDs: [notes[0].id, notes[2].id])
        let root = try extract(archive, in: work)
        XCTAssertEqual(try markdownFiles(in: root).count, 2)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("写作/甲.md")), Data(notes[0].body.utf8))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("未分组/丙.md")), Data(notes[2].body.utf8))
        XCTAssertThrowsError(try MarkdownArchive.create(from: library, selectedIDs: []))
    }

    func testArchiveRejectsEmptyLibrariesAndEmptyGroups() {
        let group = NoteGroup(name: "空分组", templateID: "blank")
        let empty = LibrarySnapshot(groups: [group], notes: [], templates: [])
        XCTAssertThrowsError(try MarkdownArchive.create(from: empty)) { error in
            guard case MarkdownArchiveError.empty = error else { return XCTFail("预期空文档错误") }
        }
        let snapshot = LibrarySnapshot(groups: [group], notes: [Note(title: "其他", body: "内容")], templates: [])
        XCTAssertThrowsError(try MarkdownArchive.create(from: snapshot, groupID: group.id)) { error in
            guard case MarkdownArchiveError.empty = error else { return XCTFail("预期空分组错误") }
        }
    }

    private func extract(_ archive: MarkdownArchive, in work: URL) throws -> URL {
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let file = work.appendingPathComponent("notes.zip")
        try archive.data.write(to: file)
        let destination = work.appendingPathComponent("extracted", isDirectory: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", file.path, destination.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return destination.appendingPathComponent("Markdown", isDirectory: true)
    }

    private func markdownFiles(in root: URL) throws -> [URL] {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }
    }
}
