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

    /// When to give up movement for a longer battery life.
    enum BatterySaver: String, CaseIterable, Identifiable {
        case never, lowPowerMode, always
        var id: String { rawValue }
        var label: String {
            switch self {
            case .never: return "Never"
            case .lowPowerMode: return "In Low Power Mode"
            case .always: return "Always"
            }
        }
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

    /// Title and artist in the open player.
    enum TitleStyle: String, CaseIterable, Identifiable {
        case white, coloured
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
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
    /// The closed notch is only as wide as the song needs, up to the text width.
    @Published var shrinkToFit: Bool { didSet { defaults.set(shrinkToFit, forKey: "shrinkToFit") } }
    @Published var titleStyle: TitleStyle { didSet { defaults.set(titleStyle.rawValue, forKey: "titleStyle") } }
    @Published var notchTextSize: Double { didSet { defaults.set(notchTextSize, forKey: "notchTextSize") } }
    /// Title in the open player; the artist scales with it.
    @Published var titleTextSize: Double { didSet { defaults.set(titleTextSize, forKey: "titleTextSize") } }
    @Published var lyricsTextSize: Double { didSet { defaults.set(lyricsTextSize, forKey: "lyricsTextSize") } }
    /// The closed notch shows the line being sung in place of the song title.
    @Published var lyricLineInNotch: Bool { didSet { defaults.set(lyricLineInNotch, forKey: "lyricLineInNotch") } }

    @Published var batterySaver: BatterySaver { didSet { defaults.set(batterySaver.rawValue, forKey: "batterySaver") } }
    @Published private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Whether Vizor is keeping still to save battery right now.
    var savesBattery: Bool { batterySaver == .always || (batterySaver == .lowPowerMode && lowPowerMode) }

    private init() {
        defaults.register(defaults: [
            "batterySaver": BatterySaver.lowPowerMode.rawValue,
            "showMenuBarIcon": true, "marqueeWidth": 90.0, "scrollSpeed": ScrollSpeed.normal.rawValue,
            "showAlbumArt": true, "discoStyle": DiscoBall.Style.album.rawValue, "discoSpins": true,
            "hideWhenPaused": false, "hoverDelay": HoverDelay.short.rawValue,
            "showArtist": true, "artistSide": ArtistSide.right.rawValue,
            "volumeSide": VolumeSide.right.rawValue,
            "progressStyle": ProgressStyle.waveform.rawValue,
            "playheadGlow": true, "timeAbovePlayhead": true, "vividAlbumColour": true,
            "showLyricsButton": true, "showDevicesButton": true, "lyricLineInNotch": false,
            "shrinkToFit": true, "titleStyle": TitleStyle.white.rawValue,
            "notchTextSize": TextSize.notchDefault, "titleTextSize": TextSize.titleDefault,
            "lyricsTextSize": TextSize.lyricsDefault,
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
        shrinkToFit = defaults.bool(forKey: "shrinkToFit")
        titleStyle = TitleStyle(rawValue: defaults.string(forKey: "titleStyle") ?? "") ?? .white
        func size(_ key: String, _ range: ClosedRange<Double>) -> Double {
            min(max(UserDefaults.standard.double(forKey: key).rounded(), range.lowerBound), range.upperBound)
        }
        notchTextSize = size("notchTextSize", TextSize.notchRange)
        titleTextSize = size("titleTextSize", TextSize.titleRange)
        lyricsTextSize = size("lyricsTextSize", TextSize.lyricsRange)
        lyricLineInNotch = defaults.bool(forKey: "lyricLineInNotch")
        batterySaver = BatterySaver(rawValue: defaults.string(forKey: "batterySaver") ?? "") ?? .lowPowerMode
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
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
            tabs.addTabViewItem(Self.tab(NotchPane(), label: "Notch", symbol: "rectangle.topthird.inset.filled"))
            tabs.addTabViewItem(Self.tab(PlayerPane(), label: "Player", symbol: "play.circle"))
            tabs.addTabViewItem(Self.tab(LyricsPane(), label: "Lyrics", symbol: "quote.bubble"))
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
    private static func tab<V: View>(_ view: V, label: String, symbol: String) -> NSTabViewItem {
        let host = NSHostingController(rootView: view
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: paneWidth))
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

/// Explains a section, under it.
private struct Footer: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A slider with its value in points beside it.
private struct PointSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step) { Text(title) }
                    .labelsHidden()
                    .accessibilityValue("\(Int(value)) points")
                Text("\(Int(value)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
    }
}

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
            } footer: {
                if !settings.showMenuBarIcon {
                    Footer("To get back here, click the gear in the player, or open Vizor again from Spotlight or Applications.")
                }
            }

            Section {
                Picker("Open on hover", selection: $settings.hoverDelay) {
                    ForEach(VizorSettings.HoverDelay.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Hide when paused", isOn: $settings.hideWhenPaused)
            } footer: {
                Footer("While hidden, point at the notch and a play button peeks out.")
            }

            Section {
                Picker("Colour", selection: $settings.textColour) {
                    ForEach(VizorSettings.TextColour.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if settings.textColour == .custom {
                    ColorPicker("Custom colour", selection: $settings.customColour, supportsOpacity: false)
                }
                if settings.textColour == .album {
                    Toggle("Vivid album colours", isOn: $settings.vividAlbumColour)
                }
            } footer: {
                Footer("For the notch text, song indicator, progress and anything switched on. Very dark colours are lightened so they stay readable.")
            }

            Section {
                Picker("Save battery", selection: $settings.batterySaver) {
                    ForEach(VizorSettings.BatterySaver.allCases) { Text($0.label).tag($0) }
                }
            } footer: {
                Footer("The player opens with a plain fade, long titles are cut short, and nothing spins, scrolls or pulses.")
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

/// The closed notch.
struct NotchPane: View {
    @ObservedObject var settings = VizorSettings.shared

    private var showsBall: Bool {
        settings.notchIndicator == .discoBall || settings.notchIndicator == .discoBallOnly
    }

    var body: some View {
        Form {
            Section {
                PointSlider(title: "Text size", value: $settings.notchTextSize, range: TextSize.notchRange)
                PointSlider(title: "Text width", value: $settings.marqueeWidth, range: 60...160, step: 10)
                Toggle("Shrink to fit short titles", isOn: $settings.shrinkToFit)
                    .disabled(settings.lyricLineInNotch)
                Picker("Scroll speed", selection: $settings.scrollSpeed) {
                    ForEach(VizorSettings.ScrollSpeed.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Footer(settings.lyricLineInNotch
                       ? "The notch keeps its full width while it shows lyrics."
                       : "Longer text scrolls.")
            }

            Section {
                Toggle("Show album art", isOn: $settings.showAlbumArt)
                Toggle("Show artist", isOn: $settings.showArtist)
                if settings.showArtist {
                    Picker("Artist side", selection: $settings.artistSide) {
                        ForEach(VizorSettings.ArtistSide.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section {
                Picker("Song indicator", selection: $settings.notchIndicator) {
                    ForEach(VizorSettings.NotchIndicator.allCases) { Text($0.label).tag($0) }
                }
                if showsBall {
                    Picker("Ball style", selection: $settings.discoStyle) {
                        ForEach(DiscoBall.Style.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Spin the ball", isOn: $settings.discoSpins)
                }
            } footer: {
                if showsBall { Footer("Turn off spinning to save battery.") }
            }
        }
        .formStyle(.grouped)
    }
}

/// The open player.
struct PlayerPane: View {
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        Form {
            Section {
                PointSlider(title: "Title size", value: $settings.titleTextSize, range: TextSize.titleRange)
                Picker("Title and artist", selection: $settings.titleStyle) {
                    ForEach(VizorSettings.TitleStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Like animation", selection: $settings.likeAnimation) {
                    ForEach(VizorSettings.LikeAnimation.allCases) { Text($0.label).tag($0) }
                }
            }

            Section {
                Picker("Progress", selection: $settings.progressStyle) {
                    ForEach(VizorSettings.ProgressStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if settings.progressStyle == .waveform {
                    Toggle("Glow around the playhead", isOn: $settings.playheadGlow)
                }
                Toggle("Time above the playhead", isOn: $settings.timeAbovePlayhead)
            }

            Section {
                Toggle("Devices button", isOn: $settings.showDevicesButton)
                Picker("Volume side", selection: $settings.volumeSide) {
                    ForEach(VizorSettings.VolumeSide.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Footer("Devices moves the music to your phone, speakers or TV, and needs the Spotify connection.")
            }
        }
        .formStyle(.grouped)
    }
}

struct LyricsPane: View {
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        Form {
            Section {
                PointSlider(title: "Text size", value: $settings.lyricsTextSize, range: TextSize.lyricsRange)
            } footer: {
                Footer("The player grows to fit larger lyrics.")
            }

            Section {
                Toggle("Lyrics button in the player", isOn: $settings.showLyricsButton)
                Toggle("Current line in the notch, instead of the title", isOn: $settings.lyricLineInNotch)
            } footer: {
                Footer("Lyrics come from LRCLIB, a free community database. Vizor sends it the song's title, artist, album and length when you open lyrics, or for every song while the notch shows them.")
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
                        .foregroundStyle(web.isConnected ? Color.goodNews : .secondary)
                    Spacer()
                    if web.isConnected {
                        Button("Disconnect") { web.disconnect() }
                    } else {
                        Button("Connect…") { SetupWindowController.shared.show() }
                    }
                }
            } footer: {
                Footer("Connecting adds the heart, repeat one and playing on other devices. Everything else works without it.")
            }
        }
        .formStyle(.grouped)
    }
}
