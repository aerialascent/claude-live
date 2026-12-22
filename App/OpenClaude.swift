import AppKit
import os

/// Brings forward whatever the chat on the pill runs in: a terminal, an editor or the desktop app.
@MainActor
func openClaude(from pid: Int32) {
    if let app = owner(of: pid) {
        // Opening it works from the background, activate() on its own may be refused
        if let url = app.bundleURL, url.pathExtension == "app" {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else {
            app.activate()
        }
    } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
        // tmux, ssh or an unknown process leads to no app
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    } else {
        log.notice("Found no app to bring forward")
    }
}

/// The first normal app among the process and its parents.
@MainActor
func owner(of pid: Int32) -> NSRunningApplication? {
    var pid = pid
    var helperOf: NSRunningApplication?
    for _ in 1...20 where pid > 1 {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
        if helperOf == nil { helperOf = appBehind(pid) }
        pid = parent(of: pid)
    }
    // A helper can be cut loose from its app, but it still sits inside the app's folder
    return helperOf
}

/// The running app a helper process belongs to, judged by where its file is.
@MainActor
private func appBehind(_ pid: Int32) -> NSRunningApplication? {
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, 4096) > 0 else { return nil }
    let path = String(cString: buffer)
    // iTerm keeps shells under a server it copies out of its bundle, which can outlive a restart
    if path.contains("/iTermServer-") {
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.googlecode.iterm2").first
    }
    // The outer app, if bundles are nested
    guard let end = path.range(of: ".app/") else { return nil }
    let bundle = String(path[..<end.lowerBound]) + ".app"
    return NSWorkspace.shared.runningApplications.first {
        $0.activationPolicy == .regular && $0.bundleURL?.path == bundle
    }
}

/// sysctl, since Terminal's login runs as root and proc_pidinfo can't read it.
private func parent(of pid: Int32) -> Int32 {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
    return info.kp_eproc.e_ppid
}
