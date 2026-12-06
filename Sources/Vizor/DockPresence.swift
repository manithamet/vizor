//
//  DockPresence.swift
//  Vizor
//
//  Vizor normally lives only in the notch (an "accessory" app: no Dock icon,
//  not in ⌘Tab). While one of its windows is open — Settings or the Connect
//  Spotify guide — it becomes a regular app, so the window can't get lost
//  behind others: it shows in the Dock and ⌘Tab and gets a proper menu bar.
//  When the last window closes, it goes back to living in the notch.
//

import AppKit

@MainActor
enum DockPresence {
    /// Open Vizor windows, most recently used last.
    private static var windows: [NSWindow] = []
    private static var observed = Set<ObjectIdentifier>()

    /// Call when showing a Settings or setup window.
    static func track(_ window: NSWindow) {
        markRecent(window)
        if observed.insert(ObjectIdentifier(window)).inserted {
            let center = NotificationCenter.default
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                // The window is still visible while closing; decide once it's gone.
                DispatchQueue.main.async { MainActor.assumeIsolated { updatePolicy() } }
            }
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { note in
                guard let w = note.object as? NSWindow else { return }
                MainActor.assumeIsolated { markRecent(w) }
            }
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Brings back the open window (Dock click, Spotlight, Finder).
    /// Returns false when there's none, so the caller can open Settings.
    @discardableResult
    static func reopen() -> Bool {
        guard let window = windows.last(where: { $0.isVisible || $0.isMiniaturized }) else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    private static func markRecent(_ window: NSWindow) {
        windows.removeAll { $0 === window }
        windows.append(window)
    }

    private static func updatePolicy() {
        let anyOpen = windows.contains { $0.isVisible || $0.isMiniaturized }
        if !anyOpen && NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Menu bar

    /// The menu bar shown while Vizor is a regular app. It also routes ⌘V, ⌘C,
    /// ⌘X, ⌘A and undo to text fields even when Vizor has no visible menu bar.
    static func installMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu(title: "Vizor")
        appMenu.addItem(withTitle: "About Vizor",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…",
                                       action: #selector(MenuActions.openSettings(_:)), keyEquivalent: ",")
        settings.target = MenuActions.shared
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Vizor", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others",
                        action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All",
                        action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Vizor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, to: main)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        addSubmenu(edit, to: main)

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front",
                       action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        addSubmenu(window, to: main)

        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }

    private static func addSubmenu(_ submenu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        main.addItem(item)
    }
}

/// Target for menu items that open Vizor's own windows.
@MainActor
final class MenuActions: NSObject {
    static let shared = MenuActions()

    @objc func openSettings(_ sender: Any?) {
        SettingsWindowController.shared.show()
    }
}
