import Foundation

/// macOS caps the data of a Live Activity update at 4 KB (4096 bytes). This stays well under it,
/// because the system adds some of its own around the state.
private let limit = 3500

extension PillAttributes.ContentState {
    /// The state as it is if it's small enough, otherwise with its texts cut down until it is.
    func fitted() -> Self {
        if size <= limit { return self }
        // Find the most bytes each text may keep. Only texts over that are cut, so the longest go first.
        var low = "…".utf8.count, high = limit
        while low < high {
            let middle = (low + high + 1) / 2
            if cut(to: middle).size <= limit { low = middle } else { high = middle - 1 }
        }
        var state = cut(to: low)
        // Last resort: leave chats out of the list, and count them with the others that didn't fit.
        while state.size > limit, !state.threads.isEmpty {
            state.threads.removeLast()
            state.moreThreads += 1
        }
        return state
    }

    /// JSON is close to what the system sends.
    private var size: Int { (try? JSONEncoder().encode(self).count) ?? 0 }

    private func cut(to bytes: Int) -> Self {
        var state = self
        state.model = model.cut(to: bytes)
        state.effort = effort.cut(to: bytes)
        for index in state.threads.indices { state.threads[index].name = state.threads[index].name.cut(to: bytes) }
        if var ask = state.ask {
            ask.text = ask.text.cut(to: bytes)
            ask.options = ask.options.map { $0.cut(to: bytes) }
            state.ask = ask
        }
        return state
    }
}

private extension StringProtocol {
    /// Bytes it takes in JSON. Escapes make some characters longer, control characters most of all.
    var cost: Int {
        unicodeScalars.reduce(0) { sum, scalar in
            sum + (scalar.value < 32 ? 6 : "\"\\/".unicodeScalars.contains(scalar) ? 2 : UTF8.width(scalar))
        }
    }

    /// At most this many bytes, cut between whole characters so no emoji or letter breaks apart.
    func cut(to bytes: Int) -> String {
        if cost <= bytes { return String(self) }
        var kept = "", used = "…".utf8.count
        for character in self {
            used += String(character).cost
            if used > bytes { break }
            kept.append(character)
        }
        return kept + "…"
    }
}
