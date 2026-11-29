//
//  SettingsWindow.swift
//  Vizor
//
//  User preferences and the Settings window.
//

import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class VizorSettings: ObservableObject {
    static let shared = VizorSettings()

    enum ScrollSpeed: String, CaseIterable, Identifiable {
        case slow, normal, fast
        var id: String { rawValue }
        var pointsPerSecond: Double { self == .slow ? 18 : (self == .fast ? 44 : 28) }
        var label: String { rawValue.capitalized }
    }

    enum HoverDelay: String, CaseIterable, Identifiable {
        case instant, short, long
        var id: String { rawValue }
        var seconds: Double { self == .instant ? 0 : (self == .long ? 0.45 : 0.12) }
        var label: String { rawValue.capitalized }
    }

    private let defaults = UserDefaults.standard

    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var marqueeWidth: Double { didSet { defaults.set(marqueeWidth, forKey: "marqueeWidth") } }
    @Published var scrollSpeed: ScrollSpeed { didSet { defaults.set(scrollSpeed.rawValue, forKey: "scrollSpeed") } }
    @Published var useAlbumColour: Bool { didSet { defaults.set(useAlbumColour, forKey: "useAlbumColour") } }
    @Published var showAlbumArt: Bool { didSet { defaults.set(showAlbumArt, forKey: "showAlbumArt") } }
    @Published var showVisualizer: Bool { didSet { defaults.set(showVisualizer, forKey: "showVisualizer") } }
    @Published var hideWhenPaused: Bool { didSet { defaults.set(hideWhenPaused, forKey: "hideWhenPaused") } }
    @Published var hoverDelay: HoverDelay { didSet { defaults.set(hoverDelay.rawValue, forKey: "hoverDelay") } }

    private init() {
        defaults.register(defaults: [
            "showMenuBarIcon": true, "marqueeWidth": 90.0, "scrollSpeed": ScrollSpeed.normal.rawValue,
            "useAlbumColour": true, "showAlbumArt": true, "showVisualizer": true,
            "hideWhenPaused": false, "hoverDelay": HoverDelay.short.rawValue,
        ])
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        marqueeWidth = min(max(defaults.double(forKey: "marqueeWidth"), 60), 160)
        scrollSpeed = ScrollSpeed(rawValue: defaults.string(forKey: "scrollSpeed") ?? "") ?? .normal
        useAlbumColour = defaults.bool(forKey: "useAlbumColour")
        showAlbumArt = defaults.bool(forKey: "showAlbumArt")
        showVisualizer = defaults.bool(forKey: "showVisualizer")
        hideWhenPaused = defaults.bool(forKey: "hideWhenPaused")
        hoverDelay = HoverDelay(rawValue: defaults.string(forKey: "hoverDelay") ?? "") ?? .short
    }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 600),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            w.title = "Vizor Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var settings = VizorSettings.shared
    @ObservedObject var web = SpotifyWeb.shared
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("General") {
                Toggle("Show V in menu bar", isOn: $settings.showMenuBarIcon)
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) {
                        do {
                            if openAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if !settings.showMenuBarIcon {
                    Text("Vizor keeps running. To get back here, hover over the notch and click the gear, or open Vizor again from Spotlight or Applications.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Notch") {
                LabeledContent("Scrolling text width") {
                    HStack {
                        Slider(value: $settings.marqueeWidth, in: 60...160, step: 10)
                        Text("\(Int(settings.marqueeWidth)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                Picker("Scroll speed", selection: $settings.scrollSpeed) {
                    ForEach(VizorSettings.ScrollSpeed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Colour", selection: $settings.useAlbumColour) {
                    Text("Album colour").tag(true)
                    Text("White").tag(false)
                }
                .pickerStyle(.segmented)
                Toggle("Show album art", isOn: $settings.showAlbumArt)
                Toggle("Show visualizer", isOn: $settings.showVisualizer)
                Toggle("Hide when paused", isOn: $settings.hideWhenPaused)
                Picker("Open on hover", selection: $settings.hoverDelay) {
                    ForEach(VizorSettings.HoverDelay.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Spotify") {
                HStack {
                    Label(web.isConnected ? "Connected" : "Not connected",
                          systemImage: web.isConnected ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(web.isConnected ? spotifyGreen : .secondary)
                    Spacer()
                    if web.isConnected {
                        Button("Disconnect") { web.disconnect() }
                    } else {
                        Button("Connect…") { SetupWindowController.shared.show() }
                    }
                }
                Text("Connecting enables the heart (Liked Songs) and repeat-one.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text("Vizor \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit Vizor", role: .destructive) { NSApp.terminate(nil) }
                        .keyboardShortcut("q", modifiers: .command)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
    }
}
