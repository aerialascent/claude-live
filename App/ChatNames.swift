import Foundation

/// Finds what a chat is called. Claude Code repeats the title near the end of the log.
struct ChatNames {
    private var found: [String: (name: String, checked: Date)] = [:]

    private struct Line: Decodable { var type: String; var customTitle: String?; var lastPrompt: String? }

    mutating func name(for log: String) -> String {
        if let old = found[log], old.checked.timeIntervalSinceNow > -15 { return old.name }
        let name = Self.read(log, last: 300_000) ?? found[log]?.name ?? Self.read(log, last: 4_000_000) ?? "New chat"
        found[log] = (name, Date())
        return name
    }

    /// The newest title, or the last message if the chat has no title yet.
    private static func read(_ log: String, last size: UInt64) -> String? {
        guard let file = FileHandle(forReadingAtPath: log) else { return nil }
        defer { try? file.close() }
        guard let end = try? file.seekToEnd(), (try? file.seek(toOffset: end > size ? end - size : 0)) != nil,
              let data = try? file.readToEnd() else { return nil }
        var prompt: String?
        for line in data.split(separator: 10).reversed()
        where line.starts(with: Data(#"{"type":"custom-title""#.utf8)) || line.starts(with: Data(#"{"type":"last-prompt""#.utf8)) {
            guard let entry = try? JSONDecoder().decode(Line.self, from: Data(line)) else { continue }
            if let title = clean(entry.customTitle) { return title }
            prompt = prompt ?? clean(entry.lastPrompt)
        }
        return prompt
    }

    private static func clean(_ text: String?) -> String? {
        let text = (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : String(text.prefix(48)) // macOS caps an update at 4 KB
    }
}
