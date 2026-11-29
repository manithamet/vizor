//
//  App.swift
//  Vizor — a lean Spotify player that lives in the MacBook notch.
//
//  Licensed under the GPL-3.0 (see LICENSE and README credits).
//

import AppKit
import Combine
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        SpotifyPlayer.shared.start()
        NotchWindowController.shared.show()

        VizorSettings.shared.$showMenuBarIcon
            .receive(on: RunLoop.main)
            .sink { [weak self] show in self?.setStatusItemVisible(show) }
            .store(in: &cancellables)

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didSetUpLaunchAtLogin") {
            try? SMAppService.mainApp.register()
            defaults.set(true, forKey: "didSetUpLaunchAtLogin")
        }
        if !SpotifyWeb.shared.isConnected && !defaults.bool(forKey: "didShowSetup") {
            defaults.set(true, forKey: "didShowSetup")
            SetupWindowController.shared.show()
        }
    }

    /// Opening Vizor again (Finder, Spotlight, Dock) shows Settings — the way back
    /// in when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    // MARK: - Menu bar

    private func setStatusItemVisible(_ visible: Bool) {
        if visible, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = Self.menuBarImage()
            item.button?.setAccessibilityLabel("Vizor")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
        } else if !visible, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    /// A vector "V" drawn at the screen's real resolution, so it's as sharp as
    /// the system's own menu bar icons. Template so it tints for light/dark.
    private static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            var font = NSFont.systemFont(ofSize: 15, weight: .black)
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            let text = NSAttributedString(string: "V", attributes: [.font: font, .foregroundColor: NSColor.black])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2 + 0.5))
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func openSetup() { SetupWindowController.shared.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let connected = SpotifyWeb.shared.isConnected
        let status = NSMenuItem(title: connected ? "Spotify connected" : "Spotify not connected", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if !connected {
            menu.addItem(withTitle: "Connect Spotify…", action: #selector(openSetup), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Vizor", action: #selector(quit), keyEquivalent: "q").target = self
    }
}

@main
enum VizorMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
