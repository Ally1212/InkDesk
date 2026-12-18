import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownArchive: FileDocument {
    static let readableContentTypes: [UTType] = [.zip]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func exportName(from title: String) -> String {
        component(title, fallback: "文页-Markdown")
    }

    static func create(from snapshot: LibrarySnapshot, groupID: UUID? = nil, selectedIDs: Set<UUID>? = nil) throws -> Self {
        let notes = snapshot.notes.filter { note in
            (groupID == nil || note.groupID == groupID) && (selectedIDs?.contains(note.id) ?? true)
        }
        guard !notes.isEmpty else { throw MarkdownArchiveError.empty }
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("wenye-export-\(UUID())", isDirectory: true)
        try manager.createDirectory(at: work, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: work) }
        let documents = work.appendingPathComponent("Markdown", isDirectory: true)
        try manager.createDirectory(at: documents, withIntermediateDirectories: false)

        var usedFolders = Set<String>()
        var folders: [UUID: String] = [:]
        let groupIDs = Set(notes.compactMap(\.groupID))
        for group in snapshot.groups where groupIDs.contains(group.id) {
            folders[group.id] = uniqueName(component(group.name, fallback: "未命名分组"), used: &usedFolders)
        }
        let ungroupedFolder = uniqueName("未分组", used: &usedFolders)
        var usedFiles: [String: Set<String>] = [:]
        for note in notes {
            try Task.checkCancellation()
            let folderName = note.groupID.flatMap { folders[$0] } ?? ungroupedFolder
            let folder = documents.appendingPathComponent(folderName, isDirectory: true)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let baseName = component(MarkdownFile.exportName(from: note.displayTitle), fallback: "未命名文档")
            let name = uniqueName(baseName, used: &usedFiles[folderName, default: []])
            let file = folder.appendingPathComponent(name).appendingPathExtension("md")
            try MarkdownFile(text: note.body).data.write(to: file)
        }

        let archive = work.appendingPathComponent("notes.zip")
        let errorFile = work.appendingPathComponent("stderr")
        try Data().write(to: errorFile)
        let errors = try FileHandle(forWritingTo: errorFile)
        defer { try? errors.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--norsrc", "--keepParent", documents.path, archive.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            let reason = String(decoding: try Data(contentsOf: errorFile), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw MarkdownArchiveError.compressionFailed(reason)
        }
        return Self(data: try Data(contentsOf: archive))
    }

    private static func component(_ title: String, fallback: String) -> String {
        let clean = title
            .replacingOccurrences(of: "/", with: "／")
            .replacingOccurrences(of: "\\", with: "＼")
            .replacingOccurrences(of: ":", with: "：")
            .components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var name = ""
        var byteCount = 0
        for character in clean {
            let count = String(character).utf8.count
            guard byteCount + count <= 180 else { break }
            name.append(character)
            byteCount += count
        }
        return name.isEmpty ? fallback : name
    }

    private static func uniqueName(_ base: String, used: inout Set<String>) -> String {
        var name = base
        var suffix = 2
        while !used.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted {
            name = "\(base) (\(suffix))"
            suffix += 1
        }
        return name
    }
}

enum MarkdownArchiveError: LocalizedError {
    case empty, compressionFailed(String)

    var errorDescription: String? {
        switch self {
        case .empty: return "没有可导出的文档。"
        case .compressionFailed(let reason): return "无法创建 Markdown 压缩包。\(reason)"
        }
    }
}
