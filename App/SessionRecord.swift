import Foundation

/// One small file per Claude Code session, written by pill-hook.
struct SessionRecord: Decodable {
    struct Question: Decodable {
        var text: String
        var options: [String]
        var multi: Bool
    }
    struct Ask: Decodable {
        var id: String
        var waiter: Int32   // The hook that is waiting for the answer
        var questions: [Question]
    }

    private enum CodingKeys: String, CodingKey { case phase, updated, ttl, pid, start, from, log, writing, idle, ask, command, asked }

    var session = ""    // The file's name
    var phase: PillAttributes.Phase
    var updated: Double
    var ttl: Double     // Seconds, 0 = until something changes
    var pid: Int32      // The Claude process, 0 = unknown
    var start: Double   // When this turn began
    var from: UInt64    // Where this turn begins in the session log
    var log: String
    var writing: Bool   // Claude is writing, not waiting on a tool
    var idle: Bool      // The reply is finished, but subagents are still going
    var ask: Ask?
    var command: String?    // The Bash command waiting for permission, if that's all that waits
    var asked: Double?      // When the question on screen came up

    /// The reply ended on a question while subagents were still going, and its time is up.
    var isLapsed: Bool { phase == .question && idle && ttl > 0 && Date().timeIntervalSince1970 - updated > ttl }

    var isLive: Bool {
        let age = Date().timeIntervalSince1970 - updated
        if ttl > 0, age > ttl { return false }
        return pid <= 0 || isRunning(pid)
    }

    /// The hook stopped waiting: the question was answered or closed in Claude itself.
    var isSettled: Bool {
        guard let ask else { return false }
        return !isRunning(ask.waiter)
    }

    private func isRunning(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno != ESRCH }
}
