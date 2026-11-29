//
//  App.swift
//  Vizor — a lean Spotify player that lives in the MacBook notch.
//
//  Based on ideas and pieces of boring.notch by TheBoredTeam (GPL-3.0).
//

import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SpotifyPlayer.shared.start()
        NotchWindowController.shared.show()
        setUpStatusItem()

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

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.title = "V"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    @objc private func openSetup() { SetupWindowController.shared.show() }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister() } else { try? service.register() }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let connected = SpotifyWeb.shared.isConnected
        let status = NSMenuItem(title: connected ? "Spotify connected" : "Spotify not connected", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(withTitle: connected ? "Spotify Account…" : "Connect Spotify…", action: #selector(openSetup), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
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
