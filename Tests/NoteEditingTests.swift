import Foundation
import XCTest
@testable import InkDesk

final class NoteEditingTests: XCTestCase {
    @MainActor
    func testInspirationTitleAndBodyCanBeEditedWithoutChangingItsDailyIdentity() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let id = try library.captureInspiration("修改前", at: timestamp, timeZone: zone)
        let original = try XCTUnwrap(library.data.notes.first { $0.id == id })
        let edited = original.body.replacingOccurrences(of: "修改前", with: "修改后\n> 补充内容")

        library.updateNote(id) {
            $0.title = "今天的灵感"
            $0.body = edited
            $0.id = UUID()
            $0.groupID = nil
            $0.inspirationDay = "2026-01-05"
            $0.inspirationVolume = 1
            $0.diaryDay = "2026-01-05"
        }

        XCTAssertNil(library.storageError)
        let reopened = Library(location: location, openExisting: true)
        let note = try XCTUnwrap(reopened.data.notes.first { $0.id == id })
        XCTAssertEqual(note.title, "今天的灵感")
        XCTAssertEqual(note.body, edited)
        XCTAssertEqual(note.groupID, original.groupID)
        XCTAssertEqual(note.inspirationDay, original.inspirationDay)
        XCTAssertNil(note.inspirationVolume)
        XCTAssertNil(note.diaryDay)
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        XCTAssertEqual(file.lastPathComponent, "2026-01-04.md")
        XCTAssertEqual(try Data(contentsOf: file), Data(edited.utf8))

        XCTAssertEqual(try reopened.captureInspiration("继续记录", at: timestamp + 1, timeZone: zone), id)
        let appended = try XCTUnwrap(reopened.data.notes.first { $0.id == id })
        XCTAssertEqual(appended.title, note.title)
        XCTAssertTrue(appended.body.contains("修改后\n> 补充内容"))
        XCTAssertTrue(appended.body.contains("继续记录"))
        XCTAssertEqual(InspirationTimeline.count(in: appended.body), 2)
    }

    @MainActor
    func testRemovingAnEntryAndEditingItsTimeSurvivesTheNextCapture() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let id = try library.captureInspiration("保留的内容", at: timestamp, timeZone: zone)
        _ = try library.captureInspiration("要删除的内容", at: timestamp + 20, timeZone: zone)
        let edited = "# 灵感 · 2026-01-04\n\n## 时间线\n\n### 23:00:30\n\n> 保留并修改的内容\n\n"
        library.updateNote(id) { $0.body = edited }

        let reopened = Library(location: location, openExisting: true)
        XCTAssertEqual(try reopened.captureInspiration("新记录", at: timestamp + 20, timeZone: zone), id)
        let body = try XCTUnwrap(reopened.data.notes.first { $0.id == id }).body
        XCTAssertFalse(body.contains("要删除的内容"))
        XCTAssertTrue(body.contains("保留并修改的内容"))
        XCTAssertEqual(InspirationTimeline.count(in: body), 2)
        let early = try XCTUnwrap(body.range(of: "> 新记录"))
        let late = try XCTUnwrap(body.range(of: "> 保留并修改的内容"))
        XCTAssertLessThan(early.lowerBound, late.lowerBound)
    }

    @MainActor
    func testCodeBlocksInEditedNotesAreNotMistakenForTimelineEntries() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let id = try library.captureInspiration("原始记录", at: timestamp, timeZone: zone)
        let code = "````markdown\n### 00:00:01\n```\n### 00:00:02\n````\n\n~~~md\n### 00:00:03\n~~~\n\n"
        library.updateNote(id) { $0.body += code }
        XCTAssertEqual(try library.captureInspiration("新的记录", at: timestamp + 20, timeZone: zone), id)

        let body = try XCTUnwrap(library.data.notes.first { $0.id == id }).body
        XCTAssertTrue(body.contains(code))
        XCTAssertEqual(InspirationTimeline.count(in: body), 2)
        XCTAssertTrue(body.contains("> 原始记录"))
        XCTAssertTrue(body.contains("> 新的记录"))
        XCTAssertEqual(Library(location: location, openExisting: true).data.notes.first { $0.id == id }?.body, body)
    }

    @MainActor
    func testEmptyEditedTimelineCanReceiveANewEntry() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let id = try library.captureInspiration("清空前", at: timestamp, timeZone: zone)
        library.updateNote(id) { $0.body = "" }
        XCTAssertEqual(try library.captureInspiration("清空后", at: timestamp + 1, timeZone: zone), id)
        let note = try XCTUnwrap(library.data.notes.first { $0.id == id })
        XCTAssertFalse(note.body.contains("清空前"))
        XCTAssertTrue(note.body.contains("# 灵感 · 2026-01-04"))
        XCTAssertTrue(note.body.contains("清空后"))
        XCTAssertEqual(InspirationTimeline.count(in: note.body), 1)
    }

    private func temporaryLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-editing-\(UUID())")
            .appendingPathComponent(MarkdownLibraryIndex.fileName)
    }
}
