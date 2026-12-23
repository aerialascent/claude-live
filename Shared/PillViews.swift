import AppIntents
import SwiftUI

extension Color {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
}

extension PillAttributes.ContentState {
    var title: String {
        switch phase {
        case .working: return chatsWorking > 1 ? "\(chatsWorking) chats working" : "Working"
        case .done: return "Done"
        case .question:
            guard let ask, ask.total > 1 else { return "Needs you" }
            return "Question \(ask.number + 1) of \(ask.total)"
        }
    }

    var accent: Color { look.mono ? .primary : .claude }

    var time: String { Self.clock(seconds) }

    static func clock(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var tokenCount: String {
        let count = switch tokens {
        case 1_000_000...: String(format: "%.2fM", Double(tokens) / 1_000_000)
        case 1000...: String(format: "%.1fk", Double(tokens) / 1000)
        default: "\(tokens)"
        }
        return (guessing ? "~" : "") + count
    }
}

/// macOS draws this at 80% in a 30pt tall pill with 3.75pt margins, so 22 is the most that fits.
struct PillFace: View {
    let state: PillAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            Logo(state: state, size: 19)
            StatusMark(state: state, size: 16)
        }
        .padding(.leading, 9)
        .padding(.trailing, 13.5) // macOS adds its own margin on the left only
    }
}

struct Dropdown: View {
    let state: PillAttributes.ContentState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Changes when something else should be on screen, like the next question.
    private var screen: String {
        state.phase.rawValue + (state.ask.map { " \($0.id) \($0.number)" } ?? "")
    }

    var body: some View {
        VStack(spacing: 11) {
            ZStack(alignment: .top) { // On top of each other, so one fades into the next in place
                if state.phase == .working {
                    Dashboard(state: state).transition(.opacity)
                } else {
                    Card(state: state).id(screen).transition(.opacity)
                }
            }
            if state.ask == nil { // Answers get the space to themselves
                Divider().padding(.leading, 38)
                SettingsRow()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: screen)
    }
}

/// Opens the settings window. Laid out like the dashboard's lines, but quieter.
struct SettingsRow: View {
    var body: some View {
        Link(destination: URL(string: "claudelive://settings")!) {
            HStack(spacing: 12) {
                Image(systemName: "gearshape.fill").font(.system(size: 17, weight: .medium)).frame(width: 26, height: 26)
                Text("Settings").font(.system(size: 15))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).opacity(0.7)
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// What Claude is up to, one line each. The settings pick which lines show.
struct Dashboard: View {
    let state: PillAttributes.ContentState
    private let iconWidth: CGFloat = 26
    private let gap: CGFloat = 12

    private var rows: [PillAttributes.Look.Row] {
        PillAttributes.Look.Row.allCases.filter {
            guard state.look.rows.contains($0) else { return false }
            switch $0 {
            case .agents: return state.agents > 0
            case .threads: return !state.threads.isEmpty
            default: return true
            }
        }
    }

    var body: some View {
        VStack(spacing: 11) {
            if rows.isEmpty { row("Working", value: "") { Logo(state: state, size: 24) } }
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                if index > 0 { Divider().padding(.leading, iconWidth + gap) }
                content(of: row)
            }
        }
    }

    @ViewBuilder private func content(of row: PillAttributes.Look.Row) -> some View {
        switch row {
        case .model:
            self.row("Model", value: state.model.isEmpty ? "Claude" : state.model,
                     footer: state.look.effort ? state.effort : "") { Logo(state: state, size: 24) }
        case .tokens: self.row("Tokens", value: state.tokenCount) { symbol("dollarsign.circle.fill") }
        case .agents: self.row("Subagents", value: "\(state.agents)") { symbol("person.2.fill") }
        case .time: self.row("Time", value: state.time) { symbol("stopwatch.fill") }
        case .threads: threads
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18, weight: .medium)).foregroundStyle(state.accent)
    }

    private func row(_ label: String, value: String, footer: String = "",
                     @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: gap) {
            icon().frame(width: iconWidth, height: 26).accessibilityHidden(true)
            Text(label).font(.system(size: 15)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(value).font(.system(size: 18, weight: .semibold))
                if !footer.isEmpty {
                    Text(footer).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            .layoutPriority(1)
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    /// A plain list of the open chats.
    private var threads: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Threads").font(.system(size: 15)).foregroundStyle(.secondary).padding(.bottom, 1)
            ForEach(Array(state.threads.enumerated()), id: \.offset) { _, thread in
                HStack(spacing: gap) {
                    Text(thread.name)
                    Spacer(minLength: 0)
                    Text(status(of: thread)).foregroundStyle(.secondary).layoutPriority(1)
                }
            }
            if state.moreThreads > 0 {
                Text("+\(state.moreThreads) more").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 14))
        .monospacedDigit()
        .lineLimit(1)
        .padding(.leading, iconWidth + gap)
    }

    private func status(of thread: PillAttributes.Thread) -> String {
        switch thread.phase {
        case .working: PillAttributes.ContentState.clock(thread.seconds)
        case .done: "Done"
        case .question: "Needs you"
        }
    }
}

/// Done, or a question with its answers.
struct Card: View {
    let state: PillAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 11) {
                Logo(state: state, size: 28)
                Text(state.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                StatusMark(state: state, size: 21)
            }
            if let ask = state.ask {
                Text(ask.text)
                    .font(.system(size: 16))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    ForEach(Array(ask.options.enumerated()), id: \.offset) { index, option in
                        Toggle(isOn: ask.picked.contains(index),
                               intent: AnswerIntent(ask: ask.id, number: ask.number, choice: index)) { Text(option) }
                            .toggleStyle(OptionStyle(multi: ask.multi, accent: state.accent))
                    }
                    if ask.multi {
                        // Stays clickable with nothing picked yet, so a quick pick and send both count
                        Toggle(isOn: false,
                               intent: AnswerIntent(ask: ask.id, number: ask.number, choice: AnswerIntent.send)) { Text("Send") }
                            .toggleStyle(SendStyle(accent: state.accent))
                    }
                }
            } else if state.phase == .question {
                Text("Click to answer in Claude").font(.system(size: 15)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One answer. These are toggles because macOS flips a toggle the moment it's clicked,
/// while a button only changes once the whole dropdown is redrawn.
struct OptionStyle: ToggleStyle {
    var multi: Bool
    var accent: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label.lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .opacity(multi || configuration.isOn ? 1 : 0)
        }
        .modifier(AnswerStyle(fill: configuration.isOn && !multi ? accent : nil))
    }
}

struct SendStyle: ToggleStyle {
    var accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity)
            .modifier(AnswerStyle(fill: accent))
            .opacity(configuration.isOn ? 0.5 : 1)
    }
}

struct AnswerStyle: ViewModifier {
    var fill: Color?
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .foregroundStyle(fill == nil ? .primary : fill == .primary && scheme == .dark ? Color.black : .white)
            .background(fill ?? .primary.opacity(0.1), in: .rect(cornerRadius: 11))
            .contentShape(.rect)
    }
}

/// The Claude logo. It never turns, it just breathes a little while working.
struct Logo: View {
    let state: PillAttributes.ContentState
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let small = state.look.pulse && state.phase == .working && !state.frame.isMultiple(of: 2)
        Image("Logo")
            .resizable()
            .scaledToFit()
            .foregroundStyle(state.accent)
            .frame(width: size, height: size)
            .scaleEffect(small ? 0.88 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: small)
            .accessibilityHidden(true)
    }
}

/// Spinner (or the time) while working, then a check mark or a question mark.
/// A number if more than one chat is working, which goes down as they finish.
struct StatusMark: View {
    let state: PillAttributes.ContentState
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch state.phase {
            case .working where state.chatsWorking > 0:
                text("\(state.chatsWorking)")
                    .contentTransition(.numericText(value: Double(state.chatsWorking)))
            case .working where state.look.timeInPill:
                text(state.time)
            case .working:
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(state.accent, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
                    .padding(size * 0.12)
                    .frame(width: size, height: size)
                    // Under half a turn per beat, so the system always spins it the right way
                    .rotationEffect(.degrees(Double(state.frame) * 150))
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: state.frame)
                    .transition(.opacity)
            case .done: symbol("checkmark")
            case .question: symbol("questionmark")
            }
        }
        .frame(minWidth: size)
        .frame(height: size)
        .animation(.spring(duration: 0.25), value: state.phase)
        .animation(.spring(duration: 0.25), value: state.chatsWorking)
        .accessibilityElement()
        .accessibilityLabel(state.title)
    }

    private func text(_ text: String) -> some View {
        Text(text)
            .font(.system(size: size * 0.94, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(state.accent)
            .fixedSize()
            .transition(.opacity)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.82, weight: .bold))
            .foregroundStyle(state.accent)
            .transition(.scale.combined(with: .opacity))
    }
}
