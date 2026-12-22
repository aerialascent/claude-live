import ActivityKit
import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let pill = PillController()
    private let settings = SettingsWindow()
    private let launched = Date()
    private var killSignal: DispatchSourceSignal?
    private let quiet = CommandLine.arguments.contains("--quiet") // Started by the hook, not by you

    func applicationDidFinishLaunching(_ notification: Notification) {
        log.notice("Launched, activities enabled: \(ActivityAuthorizationInfo().areActivitiesEnabled)")
        NSApp.mainMenu = SettingsWindow.menu()
        // False when a click on the pill or an answer button started the app
        let opened = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? false
        if opened, !quiet { settings.show() }
        // pkill skips the normal quit below, so it gets its own cleanup
        signal(SIGTERM, SIG_IGN)
        let killed = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        killed.setEventHandler { [pill] in Task { @MainActor in await pill.stop(); exit(0) } }
        killed.resume()
        killSignal = killed
        Task { await pill.start() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task { await pill.stop(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    /// A click on the pill.
    func application(_ application: NSApplication, open urls: [URL]) {
        log.notice("Opened a link: \(urls.first?.host() ?? "", privacy: .public)")
        if urls.contains(where: { $0.host() == "settings" }) {
            settings.show()
        } else if pill.justRedrewAnswers {
            log.notice("Ignored it, that click was meant for an answer")
        } else {
            openClaude(from: pill.shownPid)
        }
    }

    /// Opened again from Spotlight, Finder or the Dock.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // Two hooks can start the app at the same moment, which looks like a reopen
        if quiet, Date().timeIntervalSince(launched) < 5 { return false }
        let sender = NSAppleEventManager.shared().currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value ?? 0
        // macOS' Shortcuts service does this before it runs a button. That's not you opening the app
        var path = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(sender, &path, 4096) > 0, String(cString: path).hasSuffix("/linkd") { return false }
        let from = NSRunningApplication(processIdentifier: sender)?.bundleIdentifier ?? ""
        log.notice("Reopened by \(from, privacy: .public)")
        // The menu bar should send the link above, this is just in case it doesn't
        if from == "com.apple.MenuBarAgent" { openClaude(from: pill.shownPid) } else { settings.show() }
        return false
    }
}
