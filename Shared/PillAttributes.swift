import ActivityKit

struct PillAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable {
        case working, done, question
    }

    /// The question on screen right now, if it can be answered from the pill.
    struct Ask: Codable, Hashable {
        var id: String
        var number: Int
        var total: Int
        var text: String
        var options: [String]
        var multi: Bool
        var picked: [Int]
    }

    /// One open chat.
    struct Thread: Codable, Hashable {
        var name: String
        var phase: Phase
        var seconds = 0
    }

    /// How it should look. Comes from the settings window and travels with each update,
    /// because the widget can't read the app's settings itself.
    struct Look: Codable, Hashable {
        enum Row: String, Codable, CaseIterable {
            case model, tokens, agents, time, threads
        }
        var timeInPill = false
        var mono = false
        var pulse = true
        var effort = true
        var rows = Set(Row.allCases)
    }

    struct ContentState: Codable, Hashable {
        var phase: Phase
        /// Goes up once a second while working. The system animates between values,
        /// which is what keeps the logo and spinner moving.
        var frame: Int
        var tokens = 0
        /// True while part of the count is a live guess for the step being written.
        var guessing = false
        var seconds = 0
        var model = ""
        var effort = ""
        /// Subagents running right now.
        var agents = 0
        /// How many chats are working, if the pill should say that instead of one chat's time.
        var chatsWorking = 0
        var threads: [Thread] = []
        /// Chats that didn't fit in the list.
        var moreThreads = 0
        var ask: Ask?
        var look = Look()
    }
}
