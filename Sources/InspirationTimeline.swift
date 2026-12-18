import Foundation

struct InspirationTimeline {
    static let groupID = UUID(uuid: (0xDC, 0xAF, 0x1A, 0xEB, 0x90, 0x74, 0x4E, 0x2F,
                                     0x9D, 0x12, 0xA0, 0x9C, 0xBA, 0x9F, 0x3B, 0x05))
    static let groupName = "灵感"

    let timestamp: Date
    var timeZone = TimeZone.current

    var day: String { formatter("yyyy-MM-dd").string(from: timestamp) }

    static func isValidDay(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
              bytes.enumerated().allSatisfy({ [4, 7].contains($0.offset) || (48...57).contains($0.element) }) else {
            return false
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value) else { return false }
        return formatter.string(from: date) == value
    }

    static func count(in body: String) -> Int {
        headings(in: body).count
    }

    static func latestPreview(in body: String) -> String? {
        guard let heading = headings(in: body).last else { return nil }
        for line in body[heading.start...].split(whereSeparator: \.isNewline).dropFirst() {
            guard line.hasPrefix(">") else { continue }
            let text = line.dropFirst().trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text }
        }
        return nil
    }

    func appending(_ text: String, to body: String) -> String {
        let headings = Self.headings(in: body)
        let prefix = headings.first.map { String(body[..<$0.start]) }
            ?? (body.isEmpty ? "# 灵感 · \(day)\n\n## 时间线\n\n" : body)
        var entries = headings.enumerated().map { index, heading in
            let end = index + 1 < headings.count ? headings[index + 1].start : body.endIndex
            return (time: heading.time, body: String(body[heading.start..<end]), order: index)
        }
        let time = formatter("HH:mm:ss").string(from: timestamp)
        let quoted = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.isEmpty ? ">" : "> \($0)" }
            .joined(separator: "\n")
        entries.append((time, "### \(time)\n\n\(quoted)\n\n", entries.count))
        entries.sort { $0.time == $1.time ? $0.order < $1.order : $0.time < $1.time }
        return Self.separated(prefix) + entries.map { Self.separated($0.body) }.joined()
    }

    private func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static func headings(in body: String) -> [(time: String, start: String.Index)] {
        var result: [(time: String, start: String.Index)] = []
        var fence: (marker: Character, length: Int)?
        for line in body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let indentation = line.prefix { $0 == " " }.count
            let content = line.dropFirst(indentation)
            if indentation <= 3, let marker = content.first, marker == "`" || marker == "~" {
                let length = content.prefix { $0 == marker }.count
                let suffix = content.dropFirst(length)
                if let current = fence {
                    if marker == current.marker, length >= current.length,
                       suffix.allSatisfy({ $0 == " " || $0 == "\t" }) {
                        fence = nil
                    }
                } else if length >= 3, marker != "`" || !suffix.contains("`") {
                    fence = (marker, length)
                }
            }
            guard fence == nil, line.hasPrefix("### ") else { continue }
            let time = String(line.dropFirst(4))
            let bytes = Array(time.utf8)
            guard bytes.count == 8, bytes[2] == 58, bytes[5] == 58,
                  bytes.enumerated().allSatisfy({ [2, 5].contains($0.offset) || (48...57).contains($0.element) }),
                  let hours = Int(time.prefix(2)), hours < 24,
                  let minutes = Int(time.dropFirst(3).prefix(2)), minutes < 60,
                  let seconds = Int(time.suffix(2)), seconds < 60 else { continue }
            result.append((time, line.startIndex))
        }
        return result
    }

    private static func separated(_ text: String) -> String {
        if text.hasSuffix("\n\n") || text.hasSuffix("\r\n\r\n") { return text }
        return text + (text.hasSuffix("\n") ? "\n" : "\n\n")
    }
}

enum InspirationSaveError: LocalizedError {
    case readOnly, empty, library(String)

    var errorDescription: String? {
        switch self {
        case .readOnly: return "当前笔记库无法写入。"
        case .empty: return "请输入灵感内容。"
        case .library(let message): return message
        }
    }
}
