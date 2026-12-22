import Foundation
import Observation

struct PillSettings: Codable, Equatable {
    var look = PillAttributes.Look()
    /// How long the check mark stays, in seconds. 0 = until your next message.
    var doneSeconds = 30.0
    var answersInPill = true
    var soundWhenDone = false
    var soundWhenAsked = false

    /// Anything missing from the saved copy (like a setting added later) keeps its default.
    static func load(_ saved: Data?) -> PillSettings {
        func json(_ data: Data?) -> [String: Any] {
            data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }
        var all = json(try? JSONEncoder().encode(PillSettings()))
        for (key, value) in json(saved) {
            if let old = all[key] as? [String: Any], let new = value as? [String: Any] {
                all[key] = old.merging(new) { $1 }
            } else {
                all[key] = value
            }
        }
        return (try? JSONSerialization.data(withJSONObject: all))
            .flatMap { try? JSONDecoder().decode(PillSettings.self, from: $0) } ?? PillSettings()
    }
}

@MainActor @Observable
final class SettingsStore {
    static let shared = SettingsStore(.standard)
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var changed: (() -> Void)?

    var now: PillSettings {
        didSet {
            guard now != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(now), forKey: "settings")
            changed?()
        }
    }

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        now = .load(defaults.data(forKey: "settings"))
    }
}
