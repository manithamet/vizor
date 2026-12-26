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
        DockPresence.installMainMenu()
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

    /// Opening Vizor again (Dock, Spotlight, Finder) brings back whichever Vizor
    /// window is open (e.g. the setup guide mid-way), or else shows Settings —
    /// also the way back in when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !DockPresence.reopen() { SettingsWindowController.shared.show() }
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

    /// The Vizor mark: 11 rounded bars hanging from a flat top, their lengths
    /// tracing the visor (lenses either side of a nose dip). Same proportions as
    /// the app icon. Drawn as vectors at the screen's real resolution so it's as
    /// sharp as the system's own menu bar icons; template so it tints for light/dark.
    private static func menuBarImage() -> NSImage {
        let barHeights: [CGFloat] = [6.0, 8.6, 10, 9.6, 6.8, 4.6, 6.8, 9.6, 10, 8.6, 6.0]
        let markWidth: CGFloat = 22, markHeight: CGFloat = 10, barWidth: CGFloat = 1.36
        let gap = (markWidth - CGFloat(barHeights.count) * barWidth) / CGFloat(barHeights.count - 1)
        let image = NSImage(size: NSSize(width: markWidth, height: 18), flipped: true) { rect in
            let top = (rect.height - markHeight) / 2
            NSColor.black.setFill()
            for (i, height) in barHeights.enumerated() {
                let bar = NSRect(x: CGFloat(i) * (barWidth + gap), y: top, width: barWidth, height: height)
                NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
            }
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
        #if VIZOR_RENDER
        Render.run()   // draws every screen to PNGs and exits (render.sh)
        #else
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        #endif
    }
}
