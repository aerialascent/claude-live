import ActivityKit
import AppKit
import os

@MainActor
final class PillController {
    private let home = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Claude Live")
    private var sessions: URL { home.appending(path: "sessions") }
    private var answers: URL { home.appending(path: "answers") }

    private var watchers: [DispatchSourceFileSystemObject] = []
    private var timer: Timer?
    private var activity: Activity<PillAttributes>?
    private var shown: PillAttributes.ContentState?
    private var counter: TokenCounter?
    private var frame = 0
    private var stopped = false
    private var names = ChatNames()
    private var phases: [String: PillAttributes.Phase]?
    private var settings: PillSettings { SettingsStore.shared.now }
    private var busy = false
    private var again = false
    // The Claude process of the chat on the pill, 0 when nothing is shown
    private(set) var shownPid: Int32 = 0
    // After a failed start, how long to hold off and until when
    private var retryWait = 0.0
    private var retryAt = Date.distantPast

    // Answers picked so far, by question id, because two chats can be asking at once
    private var drafts: [String: Draft] = [:]
    private struct Draft {
        var questions: [SessionRecord.Question]
        var picks: [[Int]] = []
        var picked: [Int] = []
        var done: Bool { picks.count >= questions.count }
        var halfway: Bool { !done && !(picks.isEmpty && picked.isEmpty) }
    }
    // When each question's hook was first seen to have stopped waiting
    private var settled: [String: Date] = [:]
    // Permission requests whose command has been seen running
    private var approved: Set<String> = []
    // Prompts and questions that were already there on the last look
    private var known: Set<String> = []
    // The last time the pill was surely on screen: it had just come up, or someone clicked an answer
    private var seenAt = Date.distantPast
    // The last time the answers on screen were redrawn or replaced
    private var redrawnAt = Date.distantPast

    /// macOS loses a click that lands on an answer right as it's redrawn, and opens the pill's link instead.
    /// That happens about half a second after the update.
    var justRedrewAnswers: Bool { redrawnAt.timeIntervalSinceNow > -1.5 }

    func start() async {
        for folder in [sessions, answers, Click.folder] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
        SettingsStore.shared.changed = { [weak self] in self?.refresh(beat: false) }
        _ = Click.take() // Clicks from before the app started are too old to count
        for old in Activity<PillAttributes>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        watchers = [
            watch(sessions) { [weak self] in self?.refresh(beat: false) },
            watch(Click.folder) { [weak self] in
                self?.seenAt = Date()
                for click in Click.take() { self?.answer(ask: click.ask, number: click.number, choice: click.choice) }
            },
        ]
        refresh(beat: false)
    }

    private func watch(_ folder: URL, _ changed: @escaping @MainActor () -> Void) -> DispatchSourceFileSystemObject {
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: open(folder.path, O_EVTONLY),
                                                               eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.resume()
        return source
    }

    /// Takes the pill down before the app closes. macOS would keep an empty one up forever.
    func stop() async {
        stopped = true
        timer?.invalidate()
        while busy { try? await Task.sleep(for: .milliseconds(20)) }
        for left in Activity<PillAttributes>.activities {
            await left.end(nil, dismissalPolicy: .immediate)
        }
        log.notice("Closing, pill is down")
    }

    private func refresh(beat: Bool) {
        if stopped { return }
        if busy { again = again || !beat; return }
        busy = true
        Task {
            await sync(beat: beat)
            busy = false
            if again { again = false; refresh(beat: false) }
        }
    }

    /// Every open chat that has something to show.
    private func liveRecords() -> [SessionRecord] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? []
        var records: [SessionRecord] = []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file) else { continue }
            var decoded = try? JSONDecoder().decode(SessionRecord.self, from: data)
            if decoded?.phase == .done { decoded?.ttl = settings.doneSeconds }
            // An unanswered reply stops asking after a while, but its subagents may not be done
            if decoded?.isLapsed == true { decoded?.phase = .working; decoded?.ttl = 0 }
            if var record = decoded, record.isLive, !isAbandoned(record) {
                record.session = file.deletingPathExtension().lastPathComponent
                if record.idle, record.phase == .working, runningAgents(record.session) == 0 {
                    // The last subagent finished. Claude often picks the work back up, if not it's done.
                    let folder = sessions.appending(path: "\(record.session).agents")
                    let ended = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    // One that was cut short leaves its file behind. Then the reply itself was the last to finish
                    let finished = max(ended?.timeIntervalSince1970 ?? 0, record.updated)
                    let quiet = Date().timeIntervalSince1970 - finished
                    if settings.doneSeconds > 0, quiet > settings.doneSeconds + 3 { continue }
                    if quiet > 3 { record.phase = .done; record.updated = finished + 3 }
                }
                if record.isSettled { record.phase = .working; record.ask = nil }
                if isApproved(record) { record.phase = .working }
                records.append(record)
            } else {
                try? FileManager.default.removeItem(at: file)
                try? FileManager.default.removeItem(at: file.deletingPathExtension().appendingPathExtension("agents"))
            }
        }
        for folder in files where folder.pathExtension == "agents" {
            let session = folder.deletingPathExtension().appendingPathExtension("json")
            if !files.contains(where: { $0.lastPathComponent == session.lastPathComponent }) {
                try? FileManager.default.removeItem(at: folder)
            }
        }
        return records
    }

    /// The hook stopped waiting and nothing has happened for 15 minutes. Counted from when that
    /// was first seen, because a question can be old by the time it's answered.
    private func isAbandoned(_ record: SessionRecord) -> Bool {
        guard record.isSettled, let id = record.ask?.id else { return false }
        let since = settled[id] ?? Date()
        settled[id] = since
        return since.timeIntervalSinceNow < -900
    }

    /// Claude says nothing when a command gets approved, only when it ends. A shell running it means yes.
    private func isApproved(_ record: SessionRecord) -> Bool {
        guard record.phase == .question, record.pid > 0, let command = record.command, !command.isEmpty else { return false }
        let asked = record.asked ?? 0
        let key = "\(record.session) \(asked) \(command)"
        // Once seen it stays approved. The shell is gone a moment before Claude reports that it ended
        if !approved.contains(key), isRunning(command: command, under: record.pid, since: asked) { approved.insert(key) }
        return approved.contains(key)
    }

    private func rank(_ record: SessionRecord) -> Int {
        switch record.phase { case .done: 0; case .working: 1; case .question: 2 }
    }

    /// Longest running first, finished ones last.
    private func threads(in records: [SessionRecord]) -> [PillAttributes.Thread] {
        records.sorted { (-rank($0), $0.start, $0.session) < (-rank($1), $1.start, $1.session) }.map {
            let seconds = $0.phase == .working ? max(0, Int(Date().timeIntervalSince1970 - $0.start)) : 0
            return .init(name: names.name(for: $0.log), phase: $0.phase, seconds: seconds)
        }
    }

    /// How many chats are working, or 0 if there's just one and the pill can show its time.
    private func chatsWorking(in records: [SessionRecord]) -> Int {
        let working = records.filter { record in
            // Or answered from the pill, and Claude is picking it up
            record.phase == .working || record.ask.flatMap { drafts[$0.id] }?.done == true
        }
        guard working.count == 1 else { return working.count }
        // The last one stays a "1" for a moment, so you can see that another one finished
        let justFinished = records.contains {
            $0.phase == .done && $0.updated > working[0].start && Date().timeIntervalSince1970 - $0.updated < 5
        }
        return justFinished ? 1 : 0
    }

    /// Plays a sound when a chat finishes or starts asking, if that's turned on.
    private func playSounds(for records: [SessionRecord]) {
        let old = phases
        phases = Dictionary(records.map { ($0.session, $0.phase) }) { $1 }
        guard let old else { return } // Just launched, nothing changed yet
        let changed = records.filter { old[$0.session] != $0.phase }
        if settings.soundWhenAsked, changed.contains(where: { $0.phase == .question }) {
            log.notice("Sound: needs you")
            NSSound(named: "Ping")?.play()
        } else if settings.soundWhenDone, changed.contains(where: { $0.phase == .done && old[$0.session] != nil }) {
            log.notice("Sound: done")
            NSSound(named: "Glass")?.play()
        }
    }

    private func contentState(for record: SessionRecord, in records: [SessionRecord]) -> PillAttributes.ContentState {
        var state = PillAttributes.ContentState(phase: record.phase, frame: frame, look: settings.look)
        if let ask = record.ask, settings.answersInPill || drafts[ask.id]?.picks.isEmpty == false {
            let draft = drafts[ask.id] ?? Draft(questions: ask.questions)
            drafts[ask.id] = draft
            if !draft.done {
                let question = draft.questions[draft.picks.count]
                state.ask = .init(id: ask.id, number: draft.picks.count, total: draft.questions.count,
                                  text: String(question.text.prefix(300)), // macOS caps an update at 4 KB
                                  options: question.options.map { String($0.prefix(80)) }, multi: question.multi, picked: draft.picked)
            } else {
                state.phase = .working // Answered, Claude is picking it up
            }
        }
        if state.phase == .working {
            state.tokens = counter?.tokens ?? 0
            if record.writing, let guess = counter?.guess(writingSince: record.updated), guess > 0 {
                state.tokens += guess
                state.guessing = true
            }
            state.model = counter?.model ?? ""
            state.effort = counter?.effort ?? ""
            if settings.look.rows.contains(.threads) {
                let all = threads(in: records)
                state.threads = Array(all.prefix(5))
                state.moreThreads = all.count - state.threads.count
            }
            state.agents = runningAgents(record.session)
            state.seconds = max(0, Int(Date().timeIntervalSince1970 - record.start))
            state.chatsWorking = chatsWorking(in: records)
        }
        return state
    }

    /// A subagent touches its file whenever it does something. One that went quiet for 15 minutes is gone,
    /// unless it's inside a tool: a long build can be silent for hours.
    private func runningAgents(_ session: String) -> Int {
        let folder = sessions.appending(path: "\(session).agents")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.count {
            guard let date = try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
            let inTool = (try? Data(contentsOf: $0))?.starts(with: Data("tool".utf8)) == true
            return date.timeIntervalSinceNow > (inTool ? -6 * 3600 : -900)
        }
    }

    /// A new prompt or question in this chat, and the pill may be covered. The menu bar often has room for
    /// one Live Activity and the newest gets it, so music that starts later hides the pill.
    private func shouldComeBack(for record: SessionRecord, in records: [SessionRecord]) -> Bool {
        let prompt = { (record: SessionRecord) in "\(record.session) prompt \(record.start)" }
        let question = { (record: SessionRecord) in "\(record.session) question \(record.asked ?? 0)" }
        let old = known
        known = Set(records.map(prompt) + records.filter { $0.phase == .question }.map(question))
        switch record.phase {
        case .done: return false
        case .working: if old.contains(prompt(record)) { return false }
        case .question: if old.contains(question(record)) { return false }
        }
        // Coming back closes an open dropdown, so not while someone is using it
        return seenAt.timeIntervalSinceNow < -10
    }

    /// A redraw can swallow the next click, and macOS shows a tick by itself. So new ticks alone
    /// wait until the clicking has stopped, and then get drawn in case the dropdown is opened again.
    private func canWait(_ state: PillAttributes.ContentState) -> Bool {
        var old = shown
        old?.ask?.picked = state.ask?.picked ?? []
        return old == state && seenAt.timeIntervalSinceNow > -3
    }

    private func answer(ask: String, number: Int, choice: Int) {
        // Ignore a second click on a question that has already moved on
        guard var draft = drafts[ask], number == draft.picks.count, !draft.done else { return }
        let question = draft.questions[number]
        if choice == AnswerIntent.send {
            guard question.multi, !draft.picked.isEmpty else { return }
            draft.picks.append(draft.picked.sorted())
            draft.picked = []
        } else {
            guard question.options.indices.contains(choice) else { return }
            if question.multi {
                if let index = draft.picked.firstIndex(of: choice) { draft.picked.remove(at: index) } else { draft.picked.append(choice) }
            } else {
                draft.picks.append([choice])
            }
        }
        drafts[ask] = draft
        if draft.done {
            do {
                try JSONEncoder().encode(draft.picks).write(to: answers.appending(path: "\(ask).json"), options: .atomic)
                log.notice("Answered from the pill")
            } catch {
                log.error("Could not save the answer: \(error.localizedDescription, privacy: .public)")
            }
        }
        refresh(beat: false)
    }

    private func sync(beat: Bool) async {
        let records = liveRecords()
        playSounds(for: records)
        drafts = drafts.filter { draft in records.contains { $0.ask?.id == draft.key } }
        // A question beats working, working beats done. After that, the newest chat wins,
        // but a question someone is half way through answering stays up.
        let held = { (record: SessionRecord) in self.drafts[record.ask?.id ?? ""]?.halfway == true ? 1 : 0 }
        guard let record = records.max(by: { (rank($0), held($0), $0.updated) < (rank($1), held($1), $1.updated) }) else {
            timer?.invalidate(); timer = nil
            if let activity { await activity.end(nil, dismissalPolicy: .immediate); log.notice("Ended") }
            activity = nil; shown = nil; counter = nil; shownPid = 0
            return
        }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(beat: true) }
            }
            timer?.tolerance = 0.05
        }
        if record.phase == .working, beat { frame += 1 }

        // A question needs the count too, because a click can turn it into working at any moment
        if record.phase == .working || record.ask != nil {
            if counter?.log != record.log || counter?.from != record.from {
                counter = TokenCounter(log: record.log, from: record.from, speed: counter?.speed ?? 114)
            }
            // Big logs are read away from the main thread. The app may have started closing meanwhile
            counter = await counter?.read()
            if stopped { return }
        }

        shownPid = record.pid
        let comeBack = shouldComeBack(for: record, in: records)
        let state = contentState(for: record, in: records).fitted()
        let content = ActivityContent(state: state, staleDate: nil)
        if let activity, activity.activityState == .active, !comeBack {
            guard state != shown, !canWait(state) else { return }
            if shown?.ask != nil { redrawnAt = Date() }
            await activity.update(content)
        } else {
            // Asking while it's turned off can only fail. The timer looks again every second,
            // so the pill comes up by itself once it's on.
            guard ActivityAuthorizationInfo().areActivitiesEnabled, Date() >= retryAt else { shownPid = 0; return }
            guard let started = await startActivity(content) else {
                retryWait = min(max(retryWait * 2, 2), 60)
                retryAt = Date().addingTimeInterval(retryWait)
                shownPid = 0
                return
            }
            retryWait = 0
            let old = activity
            activity = started
            seenAt = Date()
            await old?.end(nil, dismissalPolicy: .immediate) // Only now, so there is no gap
        }
        if shown?.phase != state.phase { log.notice("Phase \(state.phase.rawValue, privacy: .public)") }
        shown = state
    }
}

/// macOS only lets an app start a Live Activity while one of its windows is on screen.
/// A clear 1px panel counts and never takes focus, so show one just for the request.
@MainActor
private func startActivity(_ content: ActivityContent<PillAttributes.ContentState>) async -> Activity<PillAttributes>? {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.orderFrontRegardless()
    defer { panel.close() }

    // The system takes a moment to notice the window
    for attempt in 1...20 {
        try? await Task.sleep(for: .milliseconds(50))
        do {
            let activity = try Activity.request(attributes: PillAttributes(), content: content)
            log.notice("Started on try \(attempt)")
            return activity
        } catch ActivityAuthorizationError.visibility {
            continue
        } catch {
            log.error("Could not start: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
    log.error("Could not start: still not visible")
    return nil
}
