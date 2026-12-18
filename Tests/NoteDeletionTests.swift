import Foundation
import XCTest
@testable import InkDesk

final class NoteDeletionTests: XCTestCase {
    @MainActor
    func testDeleteMovesOnlyTheSelectedMarkdownToTrashAndPersistsTheRemainingNotes() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let original = try XCTUnwrap(library.data.notes.first)
        let body = "\u{FEFF}# 将删除的文档\r\n\r\n- [x] 保留原字节\r\n"
        let id = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: body), title: "将删除", group: nil))
        let file = MarkdownLibraryIndex.file(for: id, nextTo: location)
        let trashed = try XCTUnwrap(library.deleteNote(id))
        defer { try? FileManager.default.removeItem(at: trashed) }

        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: trashed), Data(body.utf8))
        XCTAssertFalse(library.data.notes.contains { $0.id == id })
        let reopened = Library(location: location, openExisting: true)
        XCTAssertNil(reopened.storageError)
        XCTAssertEqual(reopened.data.notes.map(\.id), [original.id])
        XCTAssertEqual(reopened.data.notes.first?.body, original.body)
        XCTAssertEqual(reopened.data.groups.map(\.id), library.data.groups.map(\.id))
    }

    @MainActor
    func testDeletingTheLastNoteLeavesAValidEmptyLibrary() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let id = try XCTUnwrap(library.data.notes.first?.id)
        let trashed = try XCTUnwrap(library.deleteNote(id))
        defer { try? FileManager.default.removeItem(at: trashed) }

        XCTAssertTrue(library.data.notes.isEmpty)
        let reopened = Library(location: location, openExisting: true)
        XCTAssertNil(reopened.storageError)
        XCTAssertTrue(reopened.data.notes.isEmpty)
        XCTAssertNotNil(reopened.createNote(group: nil, template: .blank))
    }

    @MainActor
    func testDailyCaptureAfterDeletingADayCreatesANewDocumentWithoutRevivingDeletedEntries() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let timestamp = Date(timeIntervalSince1970: 1_767_538_798)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let id = try library.captureInspiration("原来的内容", at: timestamp, timeZone: zone)
        XCTAssertEqual(library.notes(in: InspirationTimeline.groupID, matching: "原来的内容").map(\.id), [id])
        let trashed = try XCTUnwrap(library.deleteNote(id))
        defer { try? FileManager.default.removeItem(at: trashed) }
        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID, matching: "原来的内容").isEmpty)
        XCTAssertTrue(library.notes(in: InspirationTimeline.groupID).isEmpty)
        let reopened = Library(location: location, openExisting: true)
        let newID = try reopened.captureInspiration("重新记录", at: timestamp + 1, timeZone: zone)

        XCTAssertNotEqual(id, newID)
        let notes = Library(location: location, openExisting: true).notes(in: InspirationTimeline.groupID)
        XCTAssertEqual(notes.count, 1)
        let note = try XCTUnwrap(notes.first)
        XCTAssertTrue(note.body.contains("重新记录"))
        XCTAssertFalse(note.body.contains("原来的内容"))
        XCTAssertEqual(try MarkdownLibraryIndex.file(for: note, nextTo: location).lastPathComponent, "2026-01-04.md")
        XCTAssertTrue(try String(contentsOf: trashed, encoding: .utf8).contains("原来的内容"))
    }

    @MainActor
    func testReadOnlyLibraryAndUnknownNoteCannotBeDeleted() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let unavailable = Library(location: location, openExisting: true)
        XCTAssertTrue(unavailable.isReadOnly)
        XCTAssertThrowsError(try unavailable.deleteNote(UUID()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.deletingLastPathComponent().path))

        let library = Library(location: location)
        let originalIndex = try Data(contentsOf: location)
        XCTAssertThrowsError(try library.deleteNote(UUID()))
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)
        XCTAssertEqual(library.data.notes.count, 1)
    }

    @MainActor
    func testExternallyChangedMarkdownAndIndexAreNotDeletedOrOverwritten() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        let originalIndex = try Data(contentsOf: location)
        let external = Data("外部修改的内容".utf8)
        try external.write(to: file)

        XCTAssertThrowsError(try library.deleteNote(note.id))
        XCTAssertEqual(try Data(contentsOf: file), external)
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)
        XCTAssertEqual(library.data.notes.first?.id, note.id)

        try Data(note.body.utf8).write(to: file)
        let externalIndex = originalIndex + Data("\n".utf8)
        try externalIndex.write(to: location)
        XCTAssertThrowsError(try library.deleteNote(note.id))
        XCTAssertEqual(try Data(contentsOf: location), externalIndex)
        XCTAssertEqual(try Data(contentsOf: file), Data(note.body.utf8))
        XCTAssertEqual(library.data.notes.first?.id, note.id)
    }

    @MainActor
    func testSymbolicLinksAreNotTrashedEvenWhenTheirContentsMatch() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let file = try MarkdownLibraryIndex.file(for: note, nextTo: location)
        let external = location.deletingLastPathComponent().appendingPathComponent("outside.md")
        try FileManager.default.moveItem(at: file, to: external)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: external)

        XCTAssertThrowsError(try library.deleteNote(note.id))
        XCTAssertEqual(try Data(contentsOf: external), Data(note.body.utf8))
        XCTAssertTrue(try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
        XCTAssertEqual(library.data.notes.first?.id, note.id)
    }

    @MainActor
    func testTrashFailureLeavesTheDocumentAndIndexUntouched() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let originalIndex = try Data(contentsOf: location)
        let manager = DeletionFileManager(folder: location.deletingLastPathComponent())
        manager.failToTrash = true

        XCTAssertThrowsError(try library.deleteNote(note.id, fileManager: manager))
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: note, nextTo: location)), Data(note.body.utf8))
        XCTAssertEqual(library.data.notes.first?.id, note.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.trashURL.path))
    }

    @MainActor
    func testAnIndexConflictDuringDeletionRestoresTheMarkdownWithoutOverwritingTheIndex() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let externalIndex = try Data(contentsOf: location) + Data("\n".utf8)
        let manager = DeletionFileManager(folder: location.deletingLastPathComponent())
        manager.afterTrash = {
            do { try externalIndex.write(to: location, options: .atomic) }
            catch { XCTFail(error.localizedDescription) }
        }

        XCTAssertThrowsError(try library.deleteNote(note.id, fileManager: manager))
        XCTAssertEqual(try Data(contentsOf: location), externalIndex)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: note, nextTo: location)), Data(note.body.utf8))
        XCTAssertEqual(library.data.notes.first?.id, note.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.trashURL.path))
        XCTAssertNil(Library(location: location, openExisting: true).storageError)
    }

    @MainActor
    func testIndexWriteFailureRestoresTheMarkdownAndKeepsTheNoteVisible() throws {
        let location = temporaryLibrary()
        let folder = location.deletingLastPathComponent()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let originalIndex = try Data(contentsOf: location)
        let manager = DeletionFileManager(folder: folder)
        manager.afterTrash = {
            do { try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path) }
            catch { XCTFail(error.localizedDescription) }
        }

        XCTAssertThrowsError(try library.deleteNote(note.id, fileManager: manager))
        XCTAssertEqual(try Data(contentsOf: location), originalIndex)
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: note, nextTo: location)), Data(note.body.utf8))
        XCTAssertEqual(library.data.notes.first?.id, note.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.trashURL.path))
    }

    @MainActor
    func testFailedRollbackKeepsTheTrashedContentAndReportsItsRecoveryPath() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let note = try XCTUnwrap(library.data.notes.first)
        let externalIndex = try Data(contentsOf: location) + Data("\n".utf8)
        let manager = DeletionFileManager(folder: location.deletingLastPathComponent())
        manager.failToRestore = true
        manager.afterTrash = {
            do { try externalIndex.write(to: location, options: .atomic) }
            catch { XCTFail(error.localizedDescription) }
        }

        XCTAssertThrowsError(try library.deleteNote(note.id, fileManager: manager))
        XCTAssertEqual(try Data(contentsOf: manager.trashURL), Data(note.body.utf8))
        XCTAssertTrue(library.storageError?.contains(manager.trashURL.path) == true)
        XCTAssertEqual(library.data.notes.first?.id, note.id)
        XCTAssertEqual(try Data(contentsOf: location), externalIndex)
    }

    @MainActor
    func testBatchTrashesOnlySelectedNotesAndKeepsTheirMarkdownBytes() throws {
        let location = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: location.deletingLastPathComponent()) }
        let library = Library(location: location)
        let unselected = try XCTUnwrap(library.data.notes.first)
        let first = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: "第一篇\n"), title: "第一篇", group: nil))
        let second = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: "第二篇\r\n"), title: "第二篇", group: nil))
        let moved = try library.deleteNotes([first, second])
        defer { moved.forEach { try? FileManager.default.removeItem(at: $0) } }

        XCTAssertEqual(Set(try moved.map { try Data(contentsOf: $0) }), [Data("第一篇\n".utf8), Data("第二篇\r\n".utf8)])
        XCTAssertFalse(FileManager.default.fileExists(atPath: MarkdownLibraryIndex.file(for: first, nextTo: location).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: MarkdownLibraryIndex.file(for: second, nextTo: location).path))
        let reopened = Library(location: location, openExisting: true)
        XCTAssertNil(reopened.storageError)
        XCTAssertEqual(reopened.data.notes.map(\.id), [unselected.id])
    }

    @MainActor
    func testFailureDuringBatchRestoresTheFirstTrashedNote() throws {
        let location = temporaryLibrary()
        let folder = location.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(location: location)
        let first = try XCTUnwrap(library.data.notes.first)
        let second = try XCTUnwrap(library.importMarkdown(MarkdownFile(text: "未移动"), title: "第二篇", group: nil))
        let index = try Data(contentsOf: location)
        let manager = DeletionFileManager(folder: folder)
        manager.afterTrash = { manager.failToTrash = true }

        XCTAssertThrowsError(try library.deleteNotes([first.id, second], fileManager: manager))
        manager.afterTrash = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.trashURL.path))
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: first, nextTo: location)), Data(first.body.utf8))
        XCTAssertEqual(try Data(contentsOf: MarkdownLibraryIndex.file(for: second, nextTo: location)), Data("未移动".utf8))
        XCTAssertEqual(try Data(contentsOf: location), index)
        XCTAssertEqual(Set(library.data.notes.map(\.id)), [first.id, second])
    }

    private func temporaryLibrary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("inkdesk-deletion-\(UUID())")
            .appendingPathComponent(MarkdownLibraryIndex.fileName)
    }
}

private final class DeletionFileManager: FileManager, @unchecked Sendable {
    let trashURL: URL
    var failToTrash = false
    var failToRestore = false
    var afterTrash: (() -> Void)?

    init(folder: URL) {
        trashURL = folder.appendingPathComponent("test-trash").appendingPathComponent("document.md")
        super.init()
    }

    override func trashItem(at url: URL, resultingItemURL outResultingURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
        if failToTrash { throw CocoaError(.fileWriteNoPermission) }
        try super.createDirectory(at: trashURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try super.moveItem(at: url, to: trashURL)
        outResultingURL?.pointee = trashURL as NSURL
        afterTrash?()
    }

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if failToRestore { throw CocoaError(.fileWriteNoPermission) }
        try super.moveItem(at: srcURL, to: dstURL)
    }
}
