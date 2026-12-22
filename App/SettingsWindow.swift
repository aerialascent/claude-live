import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = Self.make(.shared)
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless() // Or it can open behind the app you're in
    }

    static func make(_ store: SettingsStore) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = false // Keep the window's own title
        for page in SettingsPage.allCases {
            let controller = NSHostingController(rootView: SettingsView(store: store, page: page))
            controller.preferredContentSize = SettingsView.size
            let tab = NSTabViewItem(viewController: controller)
            tab.label = page.rawValue
            tab.image = NSImage(systemSymbolName: page.icon, accessibilityDescription: nil)
            tabs.addTabViewItem(tab)
        }
        let window = NSWindow(contentViewController: tabs)
        window.title = "Claude Live Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setContentSize(SettingsView.size) // The tabs start out at a size of their own
        return window
    }

    /// Let go of it, or the preview keeps animating behind the scenes.
    func windowWillClose(_ notification: Notification) { window = nil }

    /// An app without a Dock icon still needs a menu for Cmd+W and Cmd+Q to work.
    static func menu() -> NSMenu {
        let menu = NSMenu(), item = NSMenuItem(), app = NSMenu()
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: "Quit Claude Live", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = app
        menu.addItem(item)
        return menu
    }
}
