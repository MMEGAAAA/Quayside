import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) weak var shared: AppDelegate?

    private let dock = DockController()
    private let settings = Settings.shared
    private var status: NSStatusItem?, window: NSWindow?, bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        installMenus()
        // A restore script left behind means the last run did not end cleanly.
        MacDock.restore()
        WidgetHub.shared.start()
        WidgetHub.shared.onTimerDone = { [weak self] in
            guard let self, settings.widgets.contains(.timer) else { return }
            dock.cards.close()
            dock.showCard(.widget(.timer))
        }
        dock.start()
        settings.$replaceMacDock.removeDuplicates().sink { on in
            DispatchQueue.main.async { if on { MacDock.hide() } else { MacDock.restore() } }
        }.store(in: &bag)
        if settings.isFirstLaunch { openSettings() }
    }

    func applicationWillTerminate(_ notification: Notification) { MacDock.restore() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc func openSettings() {
        dock.cards.close()
        if window == nil {
            let view = SettingsView(settings: settings) { [weak self] in
                guard let self else { return }
                MacDock.pinnedApps().forEach { self.dock.model.pin($0) }
            }
            let new = NSWindow(contentViewController: NSHostingController(rootView: view))
            new.title = "Quayside Settings"
            new.styleMask = [.titled, .closable, .miniaturizable]
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func installMenus() {
        // Without a main menu, Cmd+C and Cmd+V do nothing in the note card.
        let main = NSMenu(), edit = NSMenu(title: "Edit"), app = NSMenu()
        app.addItem(withTitle: "Quit Quayside", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for menu in [app, edit] { let item = NSMenuItem(); item.submenu = menu; main.addItem(item) }
        NSApp.mainMenu = main

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "Quayside")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Quayside", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        self.status = status
    }
}
