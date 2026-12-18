import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownFile: FileDocument {
    static let contentType = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
    static let readableContentTypes = [contentType]
    private static let extensions = ["md", "markdown"]

    let text: String

    init(text: String) {
        self.text = text
    }

    init(data: Data) throws {
        if #available(macOS 15.0, *) {
            guard let text = String(validating: data, as: UTF8.self) else {
                throw MarkdownFileError.invalidEncoding
            }
            self.text = text
        } else {
            // The compatible initializer must round-trip the bytes, including a possible BOM.
            let text = String(decoding: data, as: UTF8.self)
            guard text.utf8.elementsEqual(data) else { throw MarkdownFileError.invalidEncoding }
            self.text = text
        }
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw MarkdownFileError.invalidFile }
        try self.init(data: data)
    }

    var data: Data { Data(text.utf8) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }

    static func read(from url: URL) throws -> Self {
        guard url.isFileURL, extensions.contains(url.pathExtension.lowercased()) else {
            throw MarkdownFileError.invalidFile
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try Self(data: Data(contentsOf: url))
    }

    static func exportName(from title: String) -> String {
        let name = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        let ext = (name as NSString).pathExtension.lowercased()
        return extensions.contains(ext) ? (name as NSString).deletingPathExtension : name
    }
}

enum MarkdownFileError: LocalizedError {
    case invalidEncoding, invalidFile

    var errorDescription: String? {
        switch self {
        case .invalidEncoding: return "文件不是有效的 UTF-8 文本。请转换为 UTF-8 后再打开。"
        case .invalidFile: return "请选择 .md 或 .markdown 文件。"
        }
    }
}
