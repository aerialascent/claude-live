import Foundation

/// Adds up the tokens Claude wrote this turn. Reads only the new part of the log each time.
/// Claude Code saves a count only when a step is finished, so the step being written is
/// guessed from how fast the earlier ones went.
struct TokenCounter {
    let log: String
    let from: UInt64
    private(set) var speed: Double   // Tokens per second
    private var offset: UInt64
    private var rest = Data()
    private var steps: [String: Step] = [:]
    private var lastInput = 0.0
    private var lastFinish = 0.0
    private(set) var model = ""
    private(set) var effort = ""
    private(set) var tokens = 0      // Everything finished so far
    private var lookedBack = false

    private struct Step { var start: Double; var end: Double; var tokens: Int }

    init(log: String, from: UInt64, speed: Double) {
        self.log = log
        self.from = from
        self.speed = speed
        offset = from
    }

    /// This turn has no reply yet, so start with the model of the one before it.
    private mutating func lookBack() {
        lookedBack = true
        guard from > 0, let file = FileHandle(forReadingAtPath: log) else { return }
        defer { try? file.close() }
        let start = from > 400_000 ? from - 400_000 : 0
        guard (try? file.seek(toOffset: start)) != nil,
              let old = try? file.read(upToCount: Int(from - start)) else { return }
        for line in old.split(separator: 10).reversed() {
            guard let entry = try? JSONDecoder().decode(Line.self, from: Data(line)),
                  entry.isSidechain != true, let name = Self.name(entry.message?.model) else { continue }
            model = name
            effort = Self.effortName(entry.effort)
            break
        }
    }

    /// "claude-opus-5-6" becomes "Opus 5.6".
    static func name(_ id: String?) -> String? {
        guard let id, let start = id.range(of: "claude-")?.upperBound else { return nil }
        let parts = id[start...].prefix { $0 != "[" && $0 != "@" && $0 != ":" }.split(separator: "-")
        let words = parts.filter { !$0.allSatisfy(\.isNumber) && !$0.hasPrefix("v") }.map(\.capitalized)
        let version = parts.filter { $0.allSatisfy(\.isNumber) && $0.count < 5 }.joined(separator: ".")
        return (words + [version]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Claude Code writes "xhigh" as "xHigh".
    private static func effortName(_ effort: Text?) -> String {
        guard let effort = effort?.value else { return "" }
        return effort == "xhigh" ? "xHigh" : effort.capitalized
    }

    /// A value that may not be text in every version. It must never break the token count.
    private struct Text: Decodable {
        var value: String?
        init(from decoder: Decoder) { value = try? decoder.singleValueContainer().decode(String.self) }
    }

    private struct Line: Decodable {
        struct Message: Decodable {
            struct Usage: Decodable { var output_tokens: Int? }
            var id: String?
            var model: String?
            var usage: Usage?
            var stop_reason: String?
        }
        var type: String
        var timestamp: String?
        var isSidechain: Bool?
        var effort: Text?
        var message: Message?
    }

    private static let dates: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()

    /// Returns a copy that has read what's new in the log. Runs away from the main thread,
    /// because a long log takes long enough to make the app stutter.
    @concurrent func read() async -> TokenCounter {
        var updated = self
        updated.readNew()
        return updated
    }

    private mutating func readNew() {
        if !lookedBack { lookBack() }
        if let file = FileHandle(forReadingAtPath: log) {
            defer { try? file.close() }
            if (try? file.seek(toOffset: offset)) != nil, let new = try? file.readToEnd() {
                offset += UInt64(new.count)
                rest.append(new)
            }
        }
        var found = false
        var next = rest.startIndex
        while let end = rest[next...].firstIndex(of: 10) {
            let line = Data(rest[next..<end])
            next = end + 1
            guard let entry = try? JSONDecoder().decode(Line.self, from: line), entry.isSidechain != true,
                  let time = entry.timestamp.flatMap(Self.dates.date(from:))?.timeIntervalSince1970 else { continue }
            if entry.type == "user" { lastInput = time }
            guard entry.type == "assistant", let id = entry.message?.id,
                  let count = entry.message?.usage?.output_tokens else { continue }
            if let name = Self.name(entry.message?.model) { model = name; effort = Self.effortName(entry.effort) }
            // A step can span several lines that repeat the same count, so keep one per id
            var step = steps[id] ?? Step(start: lastInput, end: time, tokens: 0)
            step.tokens = max(step.tokens, count)
            step.end = max(step.end, time)
            steps[id] = step
            if entry.message?.stop_reason != nil { lastFinish = max(lastFinish, time); found = true }
        }
        // Keep only the unfinished last line. Cutting off each line as it's read would copy the rest every time
        rest = Data(rest[next...])
        if found {
            let recent = steps.values.filter { $0.start > 0 && $0.tokens > 20 && $0.end - $0.start > 0.5 }
                .sorted { $0.end < $1.end }.suffix(8)
            let time = recent.reduce(0) { $0 + $1.end - $1.start }
            if time > 5 { speed = Double(recent.reduce(0) { $0 + $1.tokens }) / time }
        }
        tokens = steps.values.reduce(0) { $0 + $1.tokens }
    }

    /// The step being written right now. Stops growing after 90 seconds, in case Claude is stuck.
    func guess(writingSince start: Double) -> Int {
        let time = Date().timeIntervalSince1970 - max(start, lastFinish)
        return Int(speed * min(90, max(0, time)))
    }
}
