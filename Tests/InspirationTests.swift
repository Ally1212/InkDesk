import AppKit
import Foundation
import XCTest
@testable import InkDesk

final class InspirationTests: XCTestCase {
    @MainActor
    func testReturnSubmitsTheDraftExceptWhenShiftingOrComposing() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.open()
        island.draft = "回车归档"

        let frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        let panel = InspirationPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        let input = NSTextView(frame: frame)
        panel.contentView = input
        XCTAssertTrue(panel.makeFirstResponder(input))
        panel.onFinish = { island.finish() }

        func pressReturn(modifiers: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
            ))
            panel.sendEvent(event)
        }

        try pressReturn(modifiers: .shift)
        XCTAssertTrue(island.expanded)
        XCTAssertEqual(input.string, "\n")

        input.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: input.selectedRange())
        XCTAssertTrue(input.hasMarkedText())
        try pressReturn()
        XCTAssertTrue(island.expanded)

        input.unmarkText()
        try pressReturn()
        XCTAssertFalse(island.expanded)
        XCTAssertTrue(island.draft.isEmpty)
        XCTAssertEqual(library.notes(in: InspirationTimeline.groupID).count, 1)
        XCTAssertFalse(panel.isVisible)
    }

    @MainActor
    func testHoverOpensTheEditorWithoutEnteringEditingAndLeavingKeepsDraft() async throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.draft = "留待续写"
        island.pointerEntered(true)
        try await Task.sleep(for: .milliseconds(470))
        XCTAssertTrue(island.expanded)
        XCTAssertFalse(island.isEditing)
        island.pointerEntered(false)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(island.expanded)
        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID).isEmpty)

        island.pointerEntered(true)
        try await Task.sleep(for: .milliseconds(470))
        island.open()
        island.pointerEntered(false)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(island.isEditing)
        XCTAssertEqual(island.displayedDraft, "留待续写")
    }

    @MainActor
    func testEscapeKeepsTheDraftAndSavesItOnlyOnSubmit() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.open()
        island.draft = "先写半句"

        let panel = InspirationPanel(contentRect: .zero, styleMask: .borderless,
                                     backing: .buffered, defer: false)
        panel.onDismiss = { island.dismiss() }
        panel.onFinish = { XCTFail("Escape should leave the draft pending") }
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))
        panel.sendEvent(escape)
        XCTAssertFalse(island.expanded)
        XCTAssertEqual(island.draft, "先写半句")

        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID).isEmpty)

        island.open()
        XCTAssertEqual(island.displayedDraft, "先写半句")
        island.draft += "，再补完整"
        XCTAssertTrue(island.finish())
        XCTAssertTrue(island.draft.isEmpty)
        let notes = library.notes(in: InspirationTimeline.groupID)
        XCTAssertEqual(notes.count, 1)
        let body = try XCTUnwrap(notes.first).body
        XCTAssertTrue(body.contains("> 先写半句，再补完整"))
        XCTAssertEqual(InspirationTimeline.latestPreview(in: body), "先写半句，再补完整")
        let spaced = body.replacingOccurrences(of: "> 先写", with: "> <br />\n> 先写")
        XCTAssertEqual(InspirationTimeline.latestPreview(in: spaced), "先写半句，再补完整")
    }

    @MainActor
    func testRepeatedOpeningKeepsTheDraftUntilTheWindowLosesFocus() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.open()
        island.draft = "尚在输入的内容"
        island.open()
        XCTAssertTrue(island.expanded)
        XCTAssertEqual(island.draft, "尚在输入的内容")
        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID).isEmpty)

        island.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertFalse(island.expanded)
        XCTAssertTrue(island.draft.isEmpty)
        XCTAssertEqual(library.notes(in: InspirationTimeline.groupID).count, 1)
    }

    @MainActor
    func testReadOnlyLibraryDoesNotOpenTheIslandOrDiscardItsDraft() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location, openExisting: true, requireExistingFolder: true)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)

        island.open()
        XCTAssertFalse(island.expanded)

        island.draft = "保留未保存的灵感"
        XCTAssertFalse(island.finish())
        XCTAssertEqual(island.draft, "保留未保存的灵感")
        XCTAssertNotNil(island.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.deletingLastPathComponent().path))
    }

    @MainActor
    func testAllDocumentsSearchExcludesInspirationButItsOwnListCanFindIt() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let regularID = try XCTUnwrap(library.createNote(group: nil, template: .blank))
        library.updateNote(regularID) { $0.body = "共用关键词" }
        let inspirationID = try library.captureInspiration("共用关键词")

        XCTAssertFalse(library.notes(in: nil).contains { $0.id == inspirationID })
        XCTAssertEqual(library.notes(in: nil, matching: "共用关键词").map(\.id), [regularID])
        XCTAssertEqual(library.notes(in: InspirationTimeline.groupID, matching: "共用关键词").map(\.id), [inspirationID])
    }

    @MainActor
    func testCapturesMultilineEntriesByLocalDateAndReopensMarkdown() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let firstTime = Date(timeIntervalSince1970: 1_767_542_398)
        let id = try library.captureInspiration("第一条\n\n### 原样记录", at: firstTime, timeZone: zone)
        XCTAssertEqual(try library.captureInspiration("同一天", at: firstTime + 1, timeZone: zone), id)
        let rollover = firstTime + 2
        let nextDayID = try library.captureInspiration("新的一天", at: rollover, timeZone: zone)
        XCTAssertNotEqual(nextDayID, id)

        let reopened = Library(location: location, openExisting: true)
        let notes = reopened.notes(in: InspirationTimeline.groupID)
        XCTAssertEqual(notes.map(\.inspirationDay), ["2026-01-05", "2026-01-04"])
        let note = try XCTUnwrap(notes.first { $0.id == id })
        XCTAssertNil(note.inspirationVolume)
        XCTAssertEqual(note.title, "2026-01-04")
        XCTAssertEqual(note.body, """
        # 灵感 · 2026-01-04

        ## 时间线

        ### 23:59:58

        > 第一条
        >
        > ### 原样记录

        ### 23:59:59

        > 同一天


        """)
        XCTAssertEqual(InspirationTimeline.count(in: note.body), 2)
        XCTAssertTrue(notes[0].body.contains("### 00:00:00\n\n> 新的一天"))
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        XCTAssertEqual(file.lastPathComponent, "2026-01-04.md")
        XCTAssertEqual(file.deletingLastPathComponent().lastPathComponent, "灵感")
        XCTAssertEqual(try Data(contentsOf: file), Data(note.body.utf8))
        let archive = try MarkdownArchive.create(from: reopened.data, groupID: InspirationTimeline.groupID)
        let archiveURL = location.deletingLastPathComponent().appendingPathComponent("inspirations.zip")
        let exported = location.deletingLastPathComponent().appendingPathComponent("exported")
        try archive.data.write(to: archiveURL)
        let process = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"),
                                      arguments: ["-x", "-k", archiveURL.path, exported.path])
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let exportedFolder = exported.appendingPathComponent("Markdown/灵感")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: exportedFolder.path).sorted(),
                       ["2026-01-04.md", "2026-01-05.md"])
        XCTAssertEqual(try Data(contentsOf: exportedFolder.appendingPathComponent("2026-01-04.md")), Data(note.body.utf8))
    }

    @MainActor
    func testTheSameDayStaysInOneFileBeyondOneThousandEntries() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        let group = NoteGroup(id: InspirationTimeline.groupID, name: InspirationTimeline.groupName, templateID: "blank")
        let entries = (1...1_000).map { "### 10:00:00\n\n> 内容 \($0)\n\n" }
        let note = Note(groupID: group.id, title: "2026-01-04", body: "# 灵感 · 2026-01-04\n\n## 时间线\n\n" + entries.joined(),
                        inspirationDay: "2026-01-04")
        try JSONEncoder().encode(LibrarySnapshot(groups: [group], notes: [note], templates: [])).write(to: location)

        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timestamp = Date(timeIntervalSince1970: 1_767_542_398)
        XCTAssertEqual(try library.captureInspiration("第一千零一条", at: timestamp, timeZone: zone), note.id)
        let reopened = Library(location: location, openExisting: true)
        XCTAssertEqual(try reopened.captureInspiration("再记一条", at: timestamp + 1, timeZone: zone), note.id)
        let dailyNotes = reopened.notes(in: group.id)
        XCTAssertEqual(dailyNotes.count, 1)
        XCTAssertEqual(InspirationTimeline.count(in: try XCTUnwrap(dailyNotes.first).body), 1_002)
        let directory = try MarkdownLibraryIndex.file(for: note, nextTo: location).deletingLastPathComponent()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["2026-01-04.md"])
    }

    @MainActor
    func testFailedSaveKeepsDraftAndRetryCreatesOnlyOneEntry() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        XCTAssertThrowsError(try library.captureInspiration(" \n "))
        XCTAssertFalse(library.data.groups.contains { $0.id == InspirationTimeline.groupID })
        let id = try library.captureInspiration("已保存")
        let note = try XCTUnwrap(library.data.notes.first { $0.id == id })
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        try Data("外部修改".utf8).write(to: file)

        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.draft = "要保存的草稿"
        XCTAssertFalse(island.finish())
        XCTAssertEqual(island.draft, "要保存的草稿")
        XCTAssertNotNil(island.error)
        XCTAssertEqual(library.notes(in: InspirationTimeline.groupID).first?.body, note.body)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "外部修改")

        try Data(note.body.utf8).write(to: file)
        XCTAssertTrue(island.finish())
        XCTAssertTrue(island.draft.isEmpty)
        XCTAssertNil(island.error)
        XCTAssertEqual(InspirationTimeline.count(in: try String(contentsOf: file, encoding: .utf8)), 2)
    }

    @MainActor
    func testSwitchingLibrariesSavesTheDraftInItsOriginalLibrary() throws {
        let firstLocation = temporaryLibrary()
        let secondLocation = temporaryLibrary()
        defer {
            try? FileManager.default.removeItem(at: firstLocation.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: secondLocation.deletingLastPathComponent())
        }
        let first = Library(location: firstLocation)
        let second = Library(location: secondLocation)
        let island = InspirationIsland()
        island.attach(to: first, showsPanel: false)
        island.draft = "属于原笔记库"

        island.attach(to: second, showsPanel: false)

        XCTAssertTrue(island.library === second)
        XCTAssertTrue(island.draft.isEmpty)
        XCTAssertEqual(first.notes(in: InspirationTimeline.groupID).count, 1)
        XCTAssertTrue(first.notes(in: InspirationTimeline.groupID).first?.body.contains("属于原笔记库") == true)
        XCTAssertTrue(second.notes(in: InspirationTimeline.groupID).isEmpty)
    }

    @MainActor
    func testSwitchingLibrariesDoesNotDiscardADraftThatCannotBeSaved() throws {
        let firstLocation = temporaryLibrary()
        let secondLocation = temporaryLibrary()
        defer {
            try? FileManager.default.removeItem(at: firstLocation.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: secondLocation.deletingLastPathComponent())
        }
        let first = Library(location: firstLocation)
        let second = Library(location: secondLocation)
        let originalIndex = try Data(contentsOf: firstLocation)
        let externalIndex = originalIndex + Data("\n".utf8)
        try externalIndex.write(to: firstLocation)
        let island = InspirationIsland()
        island.attach(to: first, showsPanel: false)
        island.draft = "不能转移到其他笔记库的草稿"

        island.attach(to: second, showsPanel: false)

        XCTAssertTrue(island.library === first)
        XCTAssertEqual(island.draft, "不能转移到其他笔记库的草稿")
        XCTAssertNotNil(island.error)
        XCTAssertEqual(try Data(contentsOf: firstLocation), externalIndex)
        XCTAssertTrue(second.notes(in: InspirationTimeline.groupID).isEmpty)

        try originalIndex.write(to: firstLocation)
        XCTAssertTrue(island.finish())
        let reopened = Library(location: firstLocation, openExisting: true)
        XCTAssertEqual(reopened.notes(in: InspirationTimeline.groupID).count, 1)
        XCTAssertEqual(InspirationTimeline.count(in: try XCTUnwrap(reopened.notes(in: InspirationTimeline.groupID).first).body), 1)
    }

    @MainActor
    func testOutOfOrderTimesAreSortedAndSameTimeEntriesKeepTheirOrder() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let timestamp = Date(timeIntervalSince1970: 1_767_542_398 - 3_600)
        let id = try library.captureInspiration("较晚的第一条", at: timestamp + 60, timeZone: zone)
        XCTAssertEqual(try library.captureInspiration("较早的记录", at: timestamp, timeZone: zone), id)
        XCTAssertEqual(try library.captureInspiration("同秒的第二条", at: timestamp + 60, timeZone: zone), id)
        let body = try XCTUnwrap(library.notes(in: InspirationTimeline.groupID).first).body
        let early = try XCTUnwrap(body.range(of: "> 较早的记录"))
        let later = try XCTUnwrap(body.range(of: "> 较晚的第一条"))
        let sameTime = try XCTUnwrap(body.range(of: "> 同秒的第二条"))
        XCTAssertLessThan(early.lowerBound, later.lowerBound)
        XCTAssertLessThan(later.lowerBound, sameTime.lowerBound)
        XCTAssertEqual(InspirationTimeline.count(in: body), 3)
    }

    @MainActor
    func testLegacyVolumesAreKeptWithoutReceivingNewDailyEntries() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        let group = NoteGroup(id: InspirationTimeline.groupID, name: InspirationTimeline.groupName, templateID: "blank")
        let legacy = Note(groupID: group.id, title: "灵感 0001", body: "## 2026-01-04\n\n### 1 · 10:00:00\n\n> 旧内容\n\n",
                          inspirationVolume: 1)
        try JSONEncoder().encode(LibrarySnapshot(groups: [group], notes: [legacy], templates: [])).write(to: location)
        let library = Library(location: location)
        let id = try library.captureInspiration("新的按日记录")
        XCTAssertNotEqual(id, legacy.id)
        let reopened = Library(location: location, openExisting: true)
        XCTAssertEqual(reopened.data.notes.first { $0.id == legacy.id }?.body, legacy.body)
        XCTAssertNotNil(reopened.data.notes.first { $0.id == id }?.inspirationDay)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: legacy.id, nextTo: location)), Data(legacy.body.utf8))
    }

    func testDailyFilenamesRejectInvalidDatesAndPathTraversal() throws {
        let location = temporaryLibrary()
        XCTAssertTrue(InspirationTimeline.isValidDay("2024-02-29"))
        for day in ["2025-02-29", "2026-13-01", "../outside", "2026-1-04", "2026-01-04/other"] {
            XCTAssertFalse(InspirationTimeline.isValidDay(day))
            let note = Note(groupID: InspirationTimeline.groupID, title: day, body: "", inspirationDay: day)
            XCTAssertThrowsError(try MarkdownLibraryIndex.file(for: note, nextTo: location))
        }
    }

    @MainActor
    func testDailyFolderSymbolicLinksAreRejectedWithoutOverwritingFiles() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let timestamp = Date(timeIntervalSince1970: 1_767_542_398)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let id = try library.captureInspiration("原始灵感", at: timestamp, timeZone: zone)
        let note = try XCTUnwrap(library.data.notes.first { $0.id == id })
        let folder = try MarkdownLibraryIndex.file(for: note, nextTo: location).deletingLastPathComponent()
        let backup = folder.deletingLastPathComponent().appendingPathComponent("outside")
        try FileManager.default.moveItem(at: folder, to: backup)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: backup)

        XCTAssertThrowsError(try library.captureInspiration("不应写入", at: timestamp + 1, timeZone: zone))
        XCTAssertEqual(try String(contentsOf: backup.appendingPathComponent("2026-01-04.md"), encoding: .utf8), note.body)
        XCTAssertEqual(library.data.notes.first { $0.id == id }?.body, note.body)
    }

    @MainActor
    func testFirstCaptureFailureCreatesNoEmptyDayAndCanBeRetried() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let folder = library.documentsFolder.appendingPathComponent(MarkdownLibraryIndex.inspirationsDirectory)
        let originalIndex = try Data(contentsOf: location)
        try Data("阻挡目录创建".utf8).write(to: folder)
        let island = InspirationIsland()
        island.attach(to: library, showsPanel: false)
        island.open()
        island.draft = "应该保留到重试"

        XCTAssertFalse(island.finish())
        XCTAssertTrue(island.expanded)
        XCTAssertNotNil(island.error)
        XCTAssertEqual(island.draft, "应该保留到重试")
        XCTAssertFalse(library.data.groups.contains { $0.id == InspirationTimeline.groupID })
        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID).isEmpty)
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)

        try FileManager.default.removeItem(at: folder)
        XCTAssertTrue(island.finish())
        let reopened = Library(location: location, openExisting: true)
        let notes = reopened.notes(in: InspirationTimeline.groupID)
        XCTAssertEqual(notes.count, 1)
        XCTAssertTrue(try XCTUnwrap(notes.first).body.contains("> 应该保留到重试"))
    }

    private func temporaryLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-inspiration-\(UUID())")
            .appendingPathComponent("Library.json")
    }
}
