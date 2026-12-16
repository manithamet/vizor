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

    enum ArtistSide: String, CaseIterable, Identifiable {
        case left, right
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// Which top corner of the open player holds the volume; the gear takes the other.
    enum VolumeSide: String, CaseIterable, Identifiable {
        case left, right
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// One colour for the song title and artist (plus song indicator and progress bar).
    enum TextColour: String, CaseIterable, Identifiable {
        case album, white, custom
        var id: String { rawValue }
        var label: String {
            switch self {
            case .album: return "Album colour"
            case .white: return "White"
            case .custom: return "Custom"
            }
        }
    }

    /// What happens around the heart when you like a song.
    enum LikeAnimation: String, CaseIterable, Identifiable {
        case glow, fireworks, sparks, off
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// What sits at the far end of the closed notch.
    enum NotchIndicator: String, CaseIterable, Identifiable {
        case discoBall, discoBallOnly, ring, off
        var id: String { rawValue }
        var label: String {
            switch self {
            case .discoBall: return "Disco ball"
            case .discoBallOnly: return "Ball, no ring"
            case .ring: return "Ring"
            case .off: return "Off"
            }
        }
    }

    /// How song progress is drawn in the open player.
    enum ProgressStyle: String, CaseIterable, Identifiable {
        case waveform, bar
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    static let defaultCustomColourHex = "#1DB954"

    private let defaults = UserDefaults.standard

    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var marqueeWidth: Double { didSet { defaults.set(marqueeWidth, forKey: "marqueeWidth") } }
    @Published var scrollSpeed: ScrollSpeed { didSet { defaults.set(scrollSpeed.rawValue, forKey: "scrollSpeed") } }
    @Published var showArtist: Bool { didSet { defaults.set(showArtist, forKey: "showArtist") } }
    @Published var artistSide: ArtistSide { didSet { defaults.set(artistSide.rawValue, forKey: "artistSide") } }
    @Published var textColour: TextColour { didSet { defaults.set(textColour.rawValue, forKey: "textColour") } }
    @Published var customColour: Color { didSet { defaults.set(Self.hex(from: customColour), forKey: "customColour") } }
    @Published var showAlbumArt: Bool { didSet { defaults.set(showAlbumArt, forKey: "showAlbumArt") } }
    @Published var discoSpins: Bool { didSet { defaults.set(discoSpins, forKey: "discoSpins") } }
    @Published var discoStyle: DiscoBall.Style { didSet { defaults.set(discoStyle.rawValue, forKey: "discoStyle") } }
    @Published var notchIndicator: NotchIndicator { didSet { defaults.set(notchIndicator.rawValue, forKey: "notchIndicator") } }
    @Published var hideWhenPaused: Bool { didSet { defaults.set(hideWhenPaused, forKey: "hideWhenPaused") } }
    @Published var hoverDelay: HoverDelay { didSet { defaults.set(hoverDelay.rawValue, forKey: "hoverDelay") } }
    @Published var volumeSide: VolumeSide { didSet { defaults.set(volumeSide.rawValue, forKey: "volumeSide") } }
    @Published var progressStyle: ProgressStyle { didSet { defaults.set(progressStyle.rawValue, forKey: "progressStyle") } }
    @Published var playheadGlow: Bool { didSet { defaults.set(playheadGlow, forKey: "playheadGlow") } }
    @Published var timeAbovePlayhead: Bool { didSet { defaults.set(timeAbovePlayhead, forKey: "timeAbovePlayhead") } }
    @Published var likeAnimation: LikeAnimation { didSet { defaults.set(likeAnimation.rawValue, forKey: "likeAnimation") } }
    @Published var vividAlbumColour: Bool { didSet { defaults.set(vividAlbumColour, forKey: "vividAlbumColour") } }
    @Published var showLyricsButton: Bool { didSet { defaults.set(showLyricsButton, forKey: "showLyricsButton") } }
    @Published var showDevicesButton: Bool { didSet { defaults.set(showDevicesButton, forKey: "showDevicesButton") } }
    /// The closed notch shows the line being sung in place of the song title.
    @Published var lyricLineInNotch: Bool { didSet { defaults.set(lyricLineInNotch, forKey: "lyricLineInNotch") } }

    private init() {
        defaults.register(defaults: [
            "showMenuBarIcon": true, "marqueeWidth": 90.0, "scrollSpeed": ScrollSpeed.normal.rawValue,
            "showAlbumArt": true, "discoStyle": DiscoBall.Style.album.rawValue, "discoSpins": true,
            "hideWhenPaused": false, "hoverDelay": HoverDelay.short.rawValue,
            "showArtist": true, "artistSide": ArtistSide.right.rawValue,
            "volumeSide": VolumeSide.right.rawValue,
            "progressStyle": ProgressStyle.waveform.rawValue,
            "playheadGlow": true, "timeAbovePlayhead": true, "vividAlbumColour": true,
            "showLyricsButton": true, "showDevicesButton": true, "lyricLineInNotch": false,
        ])
        // Earlier versions had a two-way "Album colour / White" setting.
        if defaults.object(forKey: "textColour") == nil {
            let useAlbum = defaults.object(forKey: "useAlbumColour") as? Bool ?? true
            defaults.set((useAlbum ? TextColour.album : TextColour.white).rawValue, forKey: "textColour")
        }
        defaults.removeObject(forKey: "useAlbumColour")
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        marqueeWidth = min(max(defaults.double(forKey: "marqueeWidth"), 60), 160)
        scrollSpeed = ScrollSpeed(rawValue: defaults.string(forKey: "scrollSpeed") ?? "") ?? .normal
        showArtist = defaults.bool(forKey: "showArtist")
        artistSide = ArtistSide(rawValue: defaults.string(forKey: "artistSide") ?? "") ?? .right
        textColour = TextColour(rawValue: defaults.string(forKey: "textColour") ?? "") ?? .album
        customColour = Self.colour(fromHex: defaults.string(forKey: "customColour") ?? "")
            ?? Self.colour(fromHex: Self.defaultCustomColourHex)!
        showAlbumArt = defaults.bool(forKey: "showAlbumArt")
        // Earlier versions had an on/off visualizer in this spot.
        if defaults.object(forKey: "notchIndicator") == nil {
            let wasOn = defaults.object(forKey: "showVisualizer") as? Bool ?? true
            defaults.set((wasOn ? NotchIndicator.discoBall : NotchIndicator.off).rawValue, forKey: "notchIndicator")
        }
        defaults.removeObject(forKey: "showVisualizer")
        notchIndicator = NotchIndicator(rawValue: defaults.string(forKey: "notchIndicator") ?? "") ?? .discoBall
        defaults.removeObject(forKey: "discoPalette")   // replaced by the ball style
        discoSpins = defaults.bool(forKey: "discoSpins")
        discoStyle = DiscoBall.Style(rawValue: defaults.string(forKey: "discoStyle") ?? "") ?? .album
        hideWhenPaused = defaults.bool(forKey: "hideWhenPaused")
        hoverDelay = HoverDelay(rawValue: defaults.string(forKey: "hoverDelay") ?? "") ?? .short
        volumeSide = VolumeSide(rawValue: defaults.string(forKey: "volumeSide") ?? "") ?? .right
        defaults.removeObject(forKey: "playerStyle")   // the Glass/Black option was removed
        progressStyle = ProgressStyle(rawValue: defaults.string(forKey: "progressStyle") ?? "") ?? .waveform
        playheadGlow = defaults.bool(forKey: "playheadGlow")
        timeAbovePlayhead = defaults.bool(forKey: "timeAbovePlayhead")
        // Earlier versions had an on/off "Like animation" toggle.
        if defaults.object(forKey: "likeAnimation") == nil {
            let wasOn = defaults.object(forKey: "likeBurst") as? Bool ?? true
            defaults.set((wasOn ? LikeAnimation.glow : LikeAnimation.off).rawValue, forKey: "likeAnimation")
        }
        defaults.removeObject(forKey: "likeBurst")
        likeAnimation = LikeAnimation(rawValue: defaults.string(forKey: "likeAnimation") ?? "") ?? .glow
        vividAlbumColour = defaults.bool(forKey: "vividAlbumColour")
        showLyricsButton = defaults.bool(forKey: "showLyricsButton")
        showDevicesButton = defaults.bool(forKey: "showDevicesButton")
        lyricLineInNotch = defaults.bool(forKey: "lyricLineInNotch")
    }

    // MARK: - Colour storage (#RRGGBB in sRGB)

    static func hex(from colour: Color) -> String {
        // Fallback must be an RGB colour: reading components of a grey one raises.
        let ns = NSColor(colour).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(ns.redComponent), byte(ns.greenComponent), byte(ns.blueComponent))
    }

    static func colour(fromHex hex: String) -> Color? {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return Color(.sRGB,
                     red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    /// A standard Mac settings window: toolbar tabs that resize the window to fit.
    func show() {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.addTabViewItem(Self.tab(GeneralPane(), label: "General", symbol: "gearshape"))
            tabs.addTabViewItem(Self.tab(AppearancePane(), label: "Appearance", symbol: "textformat",
                                         scrollingHeight: 560))
            tabs.addTabViewItem(Self.tab(SpotifyPane(), label: "Spotify", symbol: "music.note"))

            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        if let window { DockPresence.track(window) }
        window?.makeKeyAndOrderFront(nil)
    }

    /// Each pane is as tall as its content; the window resizes to fit the
    /// selected tab (and when a pane grows, e.g. the Custom colour row).
    /// With `scrollingHeight`, the pane is that tall and scrolls (for panes with
    /// many options); without it, the pane is exactly as tall as its content.
    private static func tab<V: View>(_ view: V, label: String, symbol: String,
                                     scrollingHeight: CGFloat? = nil) -> NSTabViewItem {
        let host: NSHostingController<AnyView>
        if let scrollingHeight {
            host = NSHostingController(rootView: AnyView(view
                .frame(width: paneWidth, height: scrollingHeight)))
        } else {
            host = NSHostingController(rootView: AnyView(view
                .scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: paneWidth)))
        }
        host.sizingOptions = [.preferredContentSize]
        host.title = label
        let item = NSTabViewItem(viewController: host)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }

    static let paneWidth: CGFloat = 480
}

// MARK: - Panes

struct GeneralPane: View {
    @ObservedObject var settings = VizorSettings.shared
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) {
                        do {
                            if openAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Show icon in menu bar", isOn: $settings.showMenuBarIcon)
                if !settings.showMenuBarIcon {
                    Text("Vizor keeps running. To get back here, open the player and click the gear, or open Vizor again from Spotlight or Applications.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Behaviour") {
                Picker("Open on hover", selection: $settings.hoverDelay) {
                    ForEach(VizorSettings.HoverDelay.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Hide when paused", isOn: $settings.hideWhenPaused)
                Text("When the notch is hidden, point at it and a play button peeks out.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
    }
}

struct AppearancePane: View {
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        Form {
            Section("Text") {
                Toggle("Show artist", isOn: $settings.showArtist)
                Picker("Artist side", selection: $settings.artistSide) {
                    ForEach(VizorSettings.ArtistSide.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!settings.showArtist)
                Text(settings.showArtist
                     ? "The song title shows on the other side."
                     : "The song title scrolls across both sides of the notch.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Text width") {
                    HStack {
                        Slider(value: $settings.marqueeWidth, in: 60...160, step: 10)
                        Text("\(Int(settings.marqueeWidth)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                Picker("Scroll speed", selection: $settings.scrollSpeed) {
                    ForEach(VizorSettings.ScrollSpeed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Colour") {
                Picker("Text colour", selection: $settings.textColour) {
                    ForEach(VizorSettings.TextColour.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if settings.textColour == .custom {
                    ColorPicker("Custom colour", selection: $settings.customColour, supportsOpacity: false)
                }
                Toggle("Vivid album colours", isOn: $settings.vividAlbumColour)
                    .disabled(settings.textColour != .album)
                Text("Used for the song title and artist, the song indicator, and the progress bar. Vivid brightens the colour taken from album art so it always reads clearly.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Notch") {
                Toggle("Show album art", isOn: $settings.showAlbumArt)
                Toggle("Lyric line instead of the song title", isOn: $settings.lyricLineInNotch)
                Text("Shows the line being sung, when the song has time-synced lyrics. Lyrics are looked up on LRCLIB for every song while this is on.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Song indicator", selection: $settings.notchIndicator) {
                    ForEach(VizorSettings.NotchIndicator.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Ball style", selection: $settings.discoStyle) {
                    ForEach(DiscoBall.Style.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(settings.notchIndicator != .discoBall && settings.notchIndicator != .discoBallOnly)
                Toggle("Spin the ball", isOn: $settings.discoSpins)
                    .disabled(settings.notchIndicator != .discoBall && settings.notchIndicator != .discoBallOnly)
                Text("The disco ball turns while music plays; its ring fills as the song goes on. Album reflects mostly the album colour with a few others here and there, Club coloured stage lights, and Studio a quiet room with one warm light. Turn off spinning to save battery: the ball holds still and the ring still fills.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Player") {
                Picker("Progress", selection: $settings.progressStyle) {
                    ForEach(VizorSettings.ProgressStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Glow around the playhead", isOn: $settings.playheadGlow)
                    .disabled(settings.progressStyle != .waveform)
                Toggle("Time above the playhead", isOn: $settings.timeAbovePlayhead)
                Picker("Like animation", selection: $settings.likeAnimation) {
                    ForEach(VizorSettings.LikeAnimation.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Lyrics button", isOn: $settings.showLyricsButton)
                Text("Lyrics come from LRCLIB (lrclib.net), a free community lyrics database. When you open lyrics, the song's title, artist, album and length are sent there to find them.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Devices button", isOn: $settings.showDevicesButton)
                Text("Move the music to your phone, speakers or TV. Needs the Spotify connection.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Volume side", selection: $settings.volumeSide) {
                    ForEach(VizorSettings.VolumeSide.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("The Settings gear goes in the other top corner.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct SpotifyPane: View {
    @ObservedObject var web = SpotifyWeb.shared

    var body: some View {
        Form {
            Section {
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
                Text("Connecting enables the heart (Liked Songs), repeat one and playing on other devices. Play, skip, seek, shuffle and volume work without it.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}
