//
//  Render.swift
//  Vizor
//
//  Draws Vizor's real views to PNGs with made-up songs, so a design can be
//  looked at (and compared with DESIGN.md) without installing the app.
//  Run ./render.sh. It is compiled only with VIZOR_RENDER, so none of this is
//  in the app itself, and it never reads the Keychain, talks to Spotify or
//  LRCLIB, or touches Vizor's saved settings.
//

#if VIZOR_RENDER
import AppKit
import SwiftUI

@MainActor
enum Render {
    private static let player = SpotifyPlayer.shared
    private static let model = NotchModel.shared
    private static let settings = VizorSettings.shared

    private static var outDir = URL(fileURLWithPath: ".")
    private static var filter = ""

    static func run() {
        // Settings are saved under the process name. render.sh runs a copy called
        // "vizor-render", so clearing them here can't reach the real app's.
        let name = ProcessInfo.processInfo.processName
        guard name == "vizor-render", Bundle.main.bundleIdentifier == nil else {
            print("Use ./render.sh"); exit(1)
        }
        UserDefaults.standard.removePersistentDomain(forName: name)
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }

        let args = CommandLine.arguments
        if args.count > 1 { outDir = URL(fileURLWithPath: args[1], isDirectory: true) }
        if args.count > 2 { filter = args[2] }
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: .darkAqua)

        // A 14-inch MacBook Pro's camera housing.
        model.notchWidth = 185
        model.notchHeight = 32
        SpotifyWeb.shared.setSample(connected: true)
        scenes()
    }

    // MARK: - Scenes

    private static func scenes() {
        // Closed
        closed("closed-default") {}
        closed("closed-long-title") { song(title: "Every Window on the Harbour Road Is Lit") }
        closed("closed-short-title") { song(title: "Tide", artist: "Oona") }
        closed("closed-no-indicator") { settings.notchIndicator = .off }
        closed("closed-ring") { settings.notchIndicator = .ring }
        closed("closed-title-only") {
            settings.showArtist = false
            song(title: "Every Window on the Harbour Road Is Lit")
        }
        closed("closed-white-paused") {
            settings.textColour = .white
            song(playing: false)
        }
        closed("closed-widest") { settings.marqueeWidth = 160 }
        closed("closed-peek") {
            settings.hideWhenPaused = true
            song(playing: false)
            model.peekSide = .right
        }

        closed("closed-text-smallest") { settings.notchTextSize = TextSize.notchRange.lowerBound }
        closed("closed-text-largest") { settings.notchTextSize = TextSize.notchRange.upperBound }
        closed("closed-uneven") { song(title: "Tide", artist: "The Paper Lantern Society") }
        closed("closed-no-shrink") { settings.shrinkToFit = false; song(title: "Tide", artist: "Oona") }

        closed("closed-battery") {
            settings.batterySaver = .always
            song(title: "Every Window on the Harbour Road Is Lit")
        }

        // Open
        open("open-default") {}
        open("open-bar") { settings.progressStyle = .bar; settings.timeAbovePlayhead = false }
        open("open-paused-long") {
            song(title: "Every Window on the Harbour Road Is Lit", artist: "The Paper Lantern Society",
                 playing: false, liked: false)
        }
        open("open-battery") {
            settings.batterySaver = .always
            song(title: "Every Window on the Harbour Road Is Lit", artist: "The Paper Lantern Society")
        }
        open("open-no-artwork") { song(hasArt: false) }
        open("open-coloured") { settings.titleStyle = .coloured }
        open("open-devices-disconnected") {
            SpotifyWeb.shared.setSample(connected: false)
            model.panel = .devices
        }
        for (name, title, lyric) in [("smallest", TextSize.titleRange.lowerBound, TextSize.lyricsRange.lowerBound),
                                     ("largest", TextSize.titleRange.upperBound, TextSize.lyricsRange.upperBound)] {
            open("open-title-\(name)") {
                settings.titleTextSize = title
                song(title: "Every Window on the Harbour Road Is Lit", artist: "The Paper Lantern Society")
            }
            open("open-lyrics-\(name)") {
                settings.titleTextSize = title
                settings.lyricsTextSize = lyric
                model.panel = .lyrics
                LyricsStore.shared.setSample(.loaded(.synced(lyrics)))
            }
        }
        open("open-lyrics") {
            model.panel = .lyrics
            LyricsStore.shared.setSample(.loaded(.synced(lyrics)))
        }
        open("open-lyrics-unavailable") {
            model.panel = .lyrics
            LyricsStore.shared.setSample(.unavailable)
        }
        open("open-devices") {
            model.panel = .devices
            DeviceStore.shared.setSample(devices)
        }

        // Windows
        reset()
        window("settings-general", GeneralPane(), width: SettingsWindowController.paneWidth)
        window("settings-notch", NotchPane(), width: SettingsWindowController.paneWidth)
        window("settings-player", PlayerPane(), width: SettingsWindowController.paneWidth)
        window("settings-lyrics", LyricsPane(), width: SettingsWindowController.paneWidth)
        window("settings-spotify", SpotifyPane(), width: SettingsWindowController.paneWidth)
        SpotifyWeb.shared.setSample(connected: false)
        window("setup-welcome", SetupView(), width: SetupView.size.width)
        SpotifyWeb.shared.setSample(connected: true)
    }

    /// Default settings and the default song.
    private static func reset() {
        SpotifyWeb.shared.setSample(connected: true)
        settings.marqueeWidth = 90
        settings.shrinkToFit = true
        settings.notchTextSize = TextSize.notchDefault
        settings.titleTextSize = TextSize.titleDefault
        settings.lyricsTextSize = TextSize.lyricsDefault
        settings.titleStyle = .white
        settings.showArtist = true
        settings.textColour = .album
        settings.notchIndicator = .discoBall
        settings.hideWhenPaused = false
        settings.batterySaver = .never
        settings.progressStyle = .waveform
        settings.timeAbovePlayhead = true
        model.panel = .none
        model.isOpen = false
        model.peekSide = nil
        song()
    }

    private static func song(title: String = "Slow Tide Rising", artist: String = "Paper Lanterns",
                             hasArt: Bool = true, playing: Bool = true, liked: Bool = true) {
        player.setSample(title: title, artist: artist, artwork: hasArt ? cover : nil, playing: playing, liked: liked)
    }

    private static let lyrics: [LyricLine] = [
        .init(time: 80, text: "Salt on the window, light on the floor"),
        .init(time: 88, text: "Somebody's radio two streets away"),
        .init(time: 96, text: "Hold me a minute, the harbour can wait"),
        .init(time: 104, text: "All of the lanterns are leaning our way"),
        .init(time: 112, text: "Slow tide rising, slow tide rising"),
    ]

    private static let devices: [SpotifyWeb.Device] = [
        .init(id: "1", name: "MacBook Pro", type: "Computer", is_active: true, is_restricted: false),
        .init(id: "2", name: "iPhone", type: "Smartphone", is_active: false, is_restricted: false),
        .init(id: "3", name: "Living Room", type: "Speaker", is_active: false, is_restricted: false),
        .init(id: "4", name: "Bedroom TV", type: "TV", is_active: false, is_restricted: true),
    ]

    /// An invented album cover.
    private static let cover = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
        NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.16, blue: 0.36, alpha: 1),
                            NSColor(srgbRed: 0.84, green: 0.38, blue: 0.36, alpha: 1),
                            NSColor(srgbRed: 0.98, green: 0.74, blue: 0.45, alpha: 1)])?.draw(in: rect, angle: 90)
        NSColor(srgbRed: 1, green: 0.93, blue: 0.78, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 100, y: 120, width: 100, height: 100)).fill()
        NSColor(srgbRed: 0.07, green: 0.10, blue: 0.24, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 300, height: 118)).fill()
        return true
    }

    // MARK: - Drawing

    private static func closed(_ name: String, _ setUp: () -> Void) {
        guard wanted(name) else { return }
        reset(); setUp()
        save(name, Stage(), size: CGSize(width: 640, height: 64), scale: 3)
    }

    private static func open(_ name: String, _ setUp: () -> Void) {
        guard wanted(name) else { return }
        reset(); setUp()
        model.isOpen = true
        save(name, Stage(), size: CGSize(width: 640, height: model.openSize.height + 28), scale: 2)
    }

    private static func window<V: View>(_ name: String, _ view: V, width: CGFloat) {
        guard wanted(name) else { return }
        let sized = view.scrollDisabled(true).fixedSize(horizontal: false, vertical: true).frame(width: width)
            .background(Color(nsColor: .windowBackgroundColor))
        let height = NSHostingView(rootView: sized).fittingSize.height
        save(name, sized, size: CGSize(width: width, height: height), scale: 2)
    }

    private static func wanted(_ name: String) -> Bool { filter.isEmpty || name.hasPrefix(filter) }

    /// The notch on a desktop. The dashed outline is the camera housing, which
    /// hides whatever is drawn there.
    private struct Stage: View {
        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.36, green: 0.44, blue: 0.56), Color(red: 0.62, green: 0.58, blue: 0.60)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(0.18).frame(height: NotchModel.shared.notchHeight)
                NotchRootView()
                UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10)
                    .stroke(.white.opacity(0.28), style: StrokeStyle(lineWidth: 0.5, dash: [3, 2]))
                    .frame(width: NotchModel.shared.notchWidth, height: NotchModel.shared.notchHeight)
            }
        }
    }

    private static func save<V: View>(_ name: String, _ view: V, size: CGSize, scale: CGFloat) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        host.layoutSubtreeIfNeeded()

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.contentView = nil
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: outDir.appendingPathComponent(name + ".png"))
            print("\(name).png")
        } catch { print("Couldn't save \(name): \(error.localizedDescription)") }
    }
}
#endif
