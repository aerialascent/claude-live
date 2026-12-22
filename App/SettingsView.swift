import ActivityKit
import SwiftUI

/// One tab each in the settings window.
enum SettingsPage: String, CaseIterable {
    case pill = "Pill", dropdown = "Dropdown", alerts = "Alerts"

    var icon: String {
        switch self {
        case .pill: "capsule"
        case .dropdown: "list.bullet.rectangle"
        case .alerts: "bell"
        }
    }
}

/// Settings on the left, what they change on the right.
struct SettingsView: View {
    @Bindable var store: SettingsStore
    let page: SettingsPage
    static let size = CGSize(width: 700, height: 470)
    @State private var activitiesOn = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if !activitiesOn { offNotice.zIndex(1) } // The form reaches up under it
                Form {
                    switch page {
                    case .pill: pill
                    case .dropdown: dropdown
                    case .alerts: alerts
                    }
                }
                .formStyle(.grouped)
                .scrollBounceBehavior(.basedOnSize)
                // The form's empty edges make room for the notice, so no setting gets cut off
                .padding(.vertical, activitiesOn ? 0 : -12)
                HStack {
                    Button("Reset All Settings") { store.now = PillSettings() }
                        .disabled(store.now == PillSettings())
                    Spacer()
                    // The license asks for credit where users can see it
                    Link("Made by ascent", destination: URL(string: "https://github.com/aerialascent/claude-live")!)
                        .font(.caption)
                }
                .padding([.horizontal, .bottom], 20)
            }
            .frame(width: 370)
            Divider()
            Preview(settings: store.now, page: page)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task {
            let info = ActivityAuthorizationInfo()
            activitiesOn = info.areActivitiesEnabled
            for await on in info.activityEnablementUpdates { activitiesOn = on }
        }
    }

    /// Without this the pill just never shows up and nothing says why.
    private var offNotice: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Live Activities are off")
                Text("Turn on in System Settings > Menu Bar.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
            .accessibilityLabel("Open System Settings")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    @ViewBuilder private var pill: some View {
        Section("Look") {
            Picker("Color", selection: $store.now.look.mono) {
                Text("Orange").tag(false)
                Text("Black & White").tag(true)
            }
        }
        Section("While working") {
            Picker("Next to the logo", selection: $store.now.look.timeInPill) {
                Text("Spinner").tag(false)
                Text("Time").tag(true)
            }
            .pickerStyle(.segmented)
            Toggle("Pulse the logo", isOn: $store.now.look.pulse)
        }
        Section("When it's done") {
            Picker("Keep the check mark for", selection: $store.now.doneSeconds) {
                Text("10 seconds").tag(10.0)
                Text("30 seconds").tag(30.0)
                Text("1 minute").tag(60.0)
                Text("5 minutes").tag(300.0)
                Divider()
                Text("Until my next message").tag(0.0)
            }
        }
    }

    @ViewBuilder private var dropdown: some View {
        Section("This chat") {
            line("Model", isOn: row(.model)) { Logo(state: .init(phase: .done, frame: 0, look: store.now.look), size: 17) }
            line("Effort", note: "Under the model name", isOn: $store.now.look.effort) { EmptyView() }
                .disabled(!store.now.look.rows.contains(.model))
                .opacity(store.now.look.rows.contains(.model) ? 1 : 0.5)
            line("Tokens", isOn: row(.tokens)) { Image(systemName: "dollarsign.circle.fill") }
            line("Time", isOn: row(.time)) { Image(systemName: "stopwatch.fill") }
        }
        Section("When more is going on") {
            line("Subagents", note: "Only shows when some are running", isOn: row(.agents)) { Image(systemName: "person.2.fill") }
            line("Threads", note: "A list of your open chats", isOn: row(.threads)) { Image(systemName: "list.bullet") }
        }
    }

    @ViewBuilder private var alerts: some View {
        Section("Questions") {
            Toggle(isOn: $store.now.answersInPill) {
                Text("Answer from the pill")
                Text("Shows the answers right in the dropdown")
            }
        }
        Section("Play a sound") {
            Toggle("When Claude needs you", isOn: $store.now.soundWhenAsked)
            Toggle("When it's done", isOn: $store.now.soundWhenDone)
        }
    }

    /// A switch with the same icon its line has in the dropdown.
    private func line(_ title: String, note: String = "", isOn: Binding<Bool>,
                      @ViewBuilder icon: () -> some View) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 9) {
                ZStack { icon() }
                    .foregroundStyle(store.now.look.mono ? Color.primary : .claude)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func row(_ row: PillAttributes.Look.Row) -> Binding<Bool> {
        Binding {
            store.now.look.rows.contains(row)
        } set: {
            if $0 { store.now.look.rows.insert(row) } else { store.now.look.rows.remove(row) }
        }
    }
}

/// The same views the pill uses, with made up numbers.
private struct Preview: View {
    let settings: PillSettings
    let page: SettingsPage
    @State private var opened = Date()

    var body: some View {
        Group {
            switch page {
            case .pill: TimelineView(.periodic(from: opened, by: 1)) { pills(beat(at: $0.date)) }
            case .dropdown: TimelineView(.periodic(from: opened, by: 1)) { card(working(beat(at: $0.date))) }
            case .alerts: card(asking)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.5))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func beat(at date: Date) -> Int { max(0, Int(date.timeIntervalSince(opened))) }

    private func working(_ beat: Int) -> PillAttributes.ContentState {
        .init(phase: .working, frame: beat, tokens: 12_300 + beat * 114, guessing: true, seconds: 134 + beat,
              model: "Opus 5.6", effort: "High", agents: 2,
              threads: [.init(name: "Fix the login page", phase: .working, seconds: 134 + beat),
                        .init(name: "Plan the next release", phase: .working, seconds: 41 + beat)],
              look: settings.look)
    }

    private var asking: PillAttributes.ContentState {
        var state = PillAttributes.ContentState(phase: .question, frame: 0, look: settings.look)
        if settings.answersInPill {
            state.ask = .init(id: "", number: 0, total: 1, text: "Which color should the button be?",
                              options: ["Red", "Green", "Blue"], multi: false, picked: [])
        }
        return state
    }

    private func pills(_ beat: Int) -> some View {
        VStack(spacing: 30) {
            pill(working(beat), "Working")
            pill(.init(phase: .question, frame: 0, look: settings.look), "Needs you")
            pill(.init(phase: .done, frame: 0, look: settings.look), "Done")
        }
    }

    private func pill(_ state: PillAttributes.ContentState, _ name: String) -> some View {
        VStack(spacing: 9) {
            PillFace(state: state)
                .padding(.leading, 3.75)
                .frame(height: 30)
                .background(.black, in: .capsule)
                .overlay { Capsule().inset(by: 0.5).stroke(.white.opacity(0.16)) }
                .environment(\.colorScheme, .dark)
            Text(name).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func card(_ state: PillAttributes.ContentState) -> some View {
        Dropdown(state: state)
            .background(Color(white: 0.12), in: .rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.1)) }
            .environment(\.colorScheme, .dark)
    }
}
