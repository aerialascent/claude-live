import AppIntents
import os

/// Runs inside the widget when an answer button is clicked. A LiveActivityIntent would run in the app,
/// but macOS never delivers those to an app that is only signed locally.
struct AnswerIntent: AppIntent {
    static let title: LocalizedStringResource = "Answer Claude"
    static let isDiscoverable = false
    static let send = -1

    @Parameter(title: "Question") var ask: String
    @Parameter(title: "Number") var number: Int
    @Parameter(title: "Choice") var choice: Int

    init() {}
    init(ask: String, number: Int, choice: Int) {
        self.ask = ask
        self.number = number
        self.choice = choice
    }

    func perform() async throws -> some IntentResult {
        do {
            try Click(ask: ask, number: number, choice: choice).send()
            Logger(subsystem: "dev.ascent.claudelive", category: "click").notice("click sent")
        } catch {
            Logger(subsystem: "dev.ascent.claudelive", category: "click")
                .error("click failed: \(error.localizedDescription, privacy: .public)")
        }
        return .result()
    }
}

/// A click on its way from the widget to the app: one small file per click.
struct Click: Codable {
    var ask: String
    var number: Int
    var choice: Int

    /// The widget is sandboxed, so the usual home folder calls would give it a private one.
    /// Config/Widget.entitlements lets it into this one folder.
    static let folder: URL = {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(filePath: home).appending(path: "Library/Application Support/Claude Live/clicks")
    }()

    func send() throws {
        // The time comes first in the name, so clicks are read in order
        let name = String(format: "%.6f-%@.json", Date().timeIntervalSince1970, UUID().uuidString)
        try JSONEncoder().encode(self).write(to: Self.folder.appending(path: name), options: .atomic)
    }

    /// Reads every waiting click, oldest first, and clears them.
    static func take() -> [Click] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { file in
                defer { try? FileManager.default.removeItem(at: file) }
                return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Click.self, from: $0) }
            }
    }
}
