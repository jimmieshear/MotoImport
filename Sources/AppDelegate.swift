import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let windowController = MainWindowController()

    /// Drops that arrive before the app has finished launching.
    private var pendingDrops: [URL] = []
    private var launched = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true

        windowController.onDrop = { [weak self] urls in
            self?.windowController.runImport(urls)
        }
        windowController.show()

        windowController.log("Moto Import — \(Self.timestamp())")
        windowController.log("Drop a folder on the app icon, or into the window above.")
        windowController.log("Log file: \(Config.logFileURL.path)")

        if !pendingDrops.isEmpty {
            let drops = pendingDrops
            pendingDrops.removeAll()
            windowController.runImport(drops)
        }
    }

    // MARK: - Droplet entry point

    /// Called when folders are dropped on the app icon, or opened with it.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard launched else {
            pendingDrops.append(contentsOf: urls)
            return
        }
        windowController.show()
        windowController.runImport(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        if !flag { windowController.show() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Wired to the Settings… menu item.
    @objc func showSettings(_ sender: Any?) {
        windowController.showSettings()
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
}

/// A minimal menu bar so the standard shortcuts (⌘Q, ⌘W, copy/paste in the log) work.
func buildMainMenu() -> NSMenu {
    let appName = "Moto Import"
    let main = NSMenu()

    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "About \(appName)",
                    action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                    keyEquivalent: "")
    appMenu.addItem(.separator())
    // Targets the app delegate via the responder chain.
    appMenu.addItem(withTitle: "Settings…",
                    action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Hide \(appName)",
                    action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Quit \(appName)",
                    action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    main.addItem(appItem)

    let editItem = NSMenuItem()
    let editMenu = NSMenu(title: "Edit")
    editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "Select All",
                     action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = editMenu
    main.addItem(editItem)

    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(withTitle: "Close",
                       action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowMenu.addItem(withTitle: "Minimize",
                       action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowItem.submenu = windowMenu
    main.addItem(windowItem)

    return main
}
