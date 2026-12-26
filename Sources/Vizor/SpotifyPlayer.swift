//
//  SpotifyPlayer.swift
//  Vizor
//
//  Single source of truth for what Spotify is doing.
//  - Spotify's own "PlaybackStateChanged" notification gives instant updates.
//  - AppleScript reads details (artwork, position) and sends play/skip/seek.
//  - When signed in, the Web API supplies the real repeat mode (incl. repeat-one),
//    shuffle state and whether the song is in Liked Songs.
//

import AppKit
import CoreImage
import SwiftUI

enum RepeatMode: String {
    case off, context, track

    var next: RepeatMode {
        switch self {
        case .off: return .context
        case .context: return .track
        case .track: return .off
        }
    }
}

@MainActor
final class SpotifyPlayer: ObservableObject {
    static let shared = SpotifyPlayer()
    nonisolated static let bundleID = "com.spotify.client"

    @Published private(set) var isRunning = false
    @Published private(set) var isPlaying = false
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var trackURI = ""
    @Published private(set) var duration: Double = 0       // seconds
    @Published private(set) var shuffle = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var isLiked: Bool?             // nil = unknown / can't like
    @Published private(set) var artwork: NSImage?
    /// Album-art colour, boosted to read clearly on black ("Vivid album colours").
    @Published private(set) var accent: Color = .white
    /// Album-art colour as the cover's average, only lifted if very dark.
    @Published private(set) var accentPlain: Color = .white
    /// Spotify's own volume, 0–100.
    @Published private(set) var volume: Double = 50

    /// Position at `positionDate`; current position is extrapolated while playing.
    private var basePosition: Double = 0
    private var positionDate = Date()

    var hasTrack: Bool { isRunning && !title.isEmpty }
    var canLike: Bool { trackURI.hasPrefix("spotify:track:") }

    func position(at date: Date = Date()) -> Double {
        let p = isPlaying ? basePosition + date.timeIntervalSince(positionDate) : basePosition
        return min(max(p, 0), duration > 0 ? duration : p)
    }

    private var artworkURL = ""
    private var pollTimer: Timer?
    private var lastWebSync = Date.distantPast
    private var likedCheckedURI = ""
    private var likedCheckedAt = Date.distantPast
    /// Ignore web/local readbacks for a moment after the user changes a mode,
    /// so the button doesn't flicker back while Spotify catches up.
    private var modeLockUntil = Date.distantPast
    private var volumeLockUntil = Date.distantPast
    private var pendingVolume: Int?
    private var volumeSending = false
    private var volumeBeforeMute: Double = 50

    var isOpenProvider: () -> Bool = { false }

    // MARK: - Lifecycle

    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            Task { @MainActor in self?.apply(notification: info) }
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == SpotifyPlayer.bundleID else { return }
            Task { @MainActor in await self?.refresh() }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == SpotifyPlayer.bundleID else { return }
            Task { @MainActor in self?.clear() }
        }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        Task { await refresh() }
    }

    private static var spotifyRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private func tick() async {
        guard Self.spotifyRunning else { if isRunning { clear() }; return }
        // Light local poll keeps position/shuffle honest; web sync more often while open.
        await refreshLocal()
        let webInterval: TimeInterval = isOpenProvider() ? 5 : 15
        if Date().timeIntervalSince(lastWebSync) >= webInterval { await refreshWeb() }
    }

    func refresh() async {
        await refreshLocal()
        await refreshWeb()
    }

    /// Called when the notch opens so the controls are up to date.
    func notchOpened() {
        Task { await refresh() }
    }

    func webConnectionChanged() {
        likedCheckedURI = ""
        if !SpotifyWeb.shared.isConnected { isLiked = nil }
        Task { await refreshWeb() }
    }

    private func clear() {
        isRunning = false
        isPlaying = false
        title = ""; artist = ""; album = ""; trackURI = ""
        duration = 0; basePosition = 0
        artwork = nil; artworkURL = ""
        isLiked = nil
    }

    // MARK: - Updates from Spotify

    private func apply(notification info: [AnyHashable: Any]) {
        let state = (info["Player State"] as? String) ?? ""
        if state == "Stopped" {
            Task { await refresh() }
            return
        }
        isRunning = true
        isPlaying = state == "Playing"
        if let name = info["Name"] as? String { title = name }
        if let a = info["Artist"] as? String { artist = a }
        if let al = info["Album"] as? String { album = al }
        if let ms = info["Duration"] as? Double { duration = ms / 1000 }
        if let pos = info["Playback Position"] as? Double { basePosition = pos; positionDate = Date() }
        if let id = info["Track ID"] as? String, id != trackURI {
            trackURI = id
            isLiked = nil
        }
        Task { await refresh() }
    }

    private func refreshLocal() async {
        guard Self.spotifyRunning else { clear(); return }
        let script = """
        if application "Spotify" is running then
            tell application "Spotify"
                try
                    set t to current track
                    return {player state as string, name of t, artist of t, album of t, duration of t, player position, id of t, artwork url of t, shuffling, repeating, sound volume}
                on error
                    return {player state as string}
                end try
            end tell
        end if
        return {}
        """
        guard let d = await AppleScript.run(script), d.numberOfItems >= 1 else { return }
        isRunning = true
        let state = d.atIndex(1)?.stringValue ?? ""
        guard d.numberOfItems >= 11 else {
            if state == "stopped" { isPlaying = false; title = "" }
            return
        }
        isPlaying = state == "playing"
        title = d.atIndex(2)?.stringValue ?? ""
        artist = d.atIndex(3)?.stringValue ?? ""
        album = d.atIndex(4)?.stringValue ?? ""
        duration = (d.atIndex(5)?.doubleValue ?? 0) / 1000
        basePosition = d.atIndex(6)?.doubleValue ?? 0
        positionDate = Date()
        let uri = d.atIndex(7)?.stringValue ?? ""
        if uri != trackURI { trackURI = uri; isLiked = nil }
        let art = d.atIndex(8)?.stringValue ?? ""
        if art != artworkURL { artworkURL = art; loadArtwork(art) }

        if Date() >= volumeLockUntil, let v = d.atIndex(11)?.int32Value {
            volume = Double(min(max(v, 0), 100))
        }

        if Date() >= modeLockUntil {
            shuffle = d.atIndex(9)?.booleanValue ?? false
            // Without the Web API we only know on/off; keep "track" if the web said so.
            let repeating = d.atIndex(10)?.booleanValue ?? false
            if !SpotifyWeb.shared.isConnected {
                repeatMode = repeating ? .context : .off
            } else if !repeating {
                repeatMode = .off
            } else if repeatMode == .off {
                repeatMode = .context
            }
        }
    }

    private func refreshWeb() async {
        let web = SpotifyWeb.shared
        guard web.isConnected, isRunning else { return }
        lastWebSync = Date()

        if let state = await web.playbackState(), Date() >= modeLockUntil {
            if let s = state.shuffle_state { shuffle = s }
            if let r = state.repeat_state, let mode = RepeatMode(rawValue: r) { repeatMode = mode }
        }
        // Check the heart once per song, and while open at most every 30 s in
        // case it changed in Spotify itself. Checking more often gets Vizor
        // rate-limited by Spotify, sometimes for hours.
        let recheck = isOpenProvider() && Date().timeIntervalSince(likedCheckedAt) >= 30
        if canLike, likedCheckedURI != trackURI || recheck {
            let uri = trackURI
            likedCheckedAt = Date()
            if let liked = await web.isSaved(uri: uri), uri == trackURI {
                isLiked = liked
                likedCheckedURI = uri
            }
        }
    }

    /// Only Spotify's image CDN, over HTTPS, images only, at most 5 MB.
    private static func isAllowedArtworkURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return ["scdn.co", "spotifycdn.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static let artworkSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private func loadArtwork(_ urlString: String) {
        guard let url = URL(string: urlString), Self.isAllowedArtworkURL(url) else { artwork = nil; return }
        Task {
            guard let (data, response) = try? await Self.artworkSession.data(from: url),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  (http.mimeType ?? "").hasPrefix("image/"),
                  data.count <= 5 * 1024 * 1024,
                  let finalURL = http.url, Self.isAllowedArtworkURL(finalURL),
                  let image = NSImage(data: data), urlString == artworkURL
            else { return }
            artwork = image
            if let average = Self.averageColour(of: image) {
                accent = Color(nsColor: Self.boosted(average))
                accentPlain = Color(nsColor: Self.lifted(average))
            } else {
                accent = .white
                accentPlain = .white
            }
        }
    }

    // MARK: - Controls

    func playPause() {
        isPlaying.toggle()
        basePosition = position(at: Date()); positionDate = Date()
        run("playpause")
    }

    /// Plays (never pauses), for the ▶ peek.
    func resume() {
        guard !isPlaying else { return }
        isPlaying = true
        positionDate = Date()
        run("play")
    }

    /// For the ▶? peek: opens Spotify without bringing it forward, then plays
    /// whatever it last had loaded. Spotify takes a few seconds to accept
    /// commands after launching, so this retries until it's playing.
    func launchAndPlay() {
        if hasTrack { resume(); return }
        Task {
            if !Self.spotifyRunning {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
            for _ in 0..<15 {
                if Self.spotifyRunning {
                    _ = await AppleScript.run("tell application \"Spotify\" to play")
                    await refreshLocal()
                    if isPlaying { return }
                }
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
    }

    func next() { run("next track") }

    func previous() { run("previous track") }

    func seek(to seconds: Double) {
        basePosition = seconds; positionDate = Date()
        run("set player position to \(seconds)")
    }

    func toggleShuffle() {
        let target = !shuffle
        shuffle = target
        modeLockUntil = Date().addingTimeInterval(3)
        Task {
            if SpotifyWeb.shared.isConnected, await SpotifyWeb.shared.setShuffle(target) { return }
            _ = await AppleScript.run("tell application \"Spotify\" to set shuffling to \(target)")
        }
    }

    /// off → repeat all → repeat one → off (like Spotify). Repeat-one needs sign-in.
    func cycleRepeat() {
        let web = SpotifyWeb.shared
        let target: RepeatMode = web.isConnected ? repeatMode.next : (repeatMode == .off ? .context : .off)
        let previous = repeatMode
        repeatMode = target
        modeLockUntil = Date().addingTimeInterval(3)
        Task {
            if web.isConnected {
                if await web.setRepeat(target) { return }
                repeatMode = previous
                modeLockUntil = .distantPast
            } else {
                _ = await AppleScript.run("tell application \"Spotify\" to set repeating to \(target != .off)")
            }
        }
    }

    /// Sets Spotify's volume. Rapid changes while dragging are coalesced so only
    /// the latest value is sent once the previous command has finished.
    func setVolume(_ value: Double) {
        let level = Int(min(max(value, 0), 100).rounded())
        volume = Double(level)
        volumeLockUntil = Date().addingTimeInterval(1.5)
        pendingVolume = level
        guard !volumeSending else { return }
        volumeSending = true
        Task {
            while let next = pendingVolume {
                pendingVolume = nil
                _ = await AppleScript.run("tell application \"Spotify\" to set sound volume to \(next)")
            }
            volumeSending = false
        }
    }

    func toggleMute() {
        if volume > 0 {
            volumeBeforeMute = volume
            setVolume(0)
        } else {
            setVolume(volumeBeforeMute > 0 ? volumeBeforeMute : 50)
        }
    }

    /// Returns false when liking isn't possible without signing in first.
    @discardableResult
    func toggleLike() -> Bool {
        let web = SpotifyWeb.shared
        guard web.isConnected else { return false }
        guard canLike, web.likesPausedUntil == nil else { return true }
        let uri = trackURI
        let target = !(isLiked ?? false)
        isLiked = target
        Task {
            if await web.setSaved(uri: uri, target) {
                likedCheckedURI = uri
            } else if uri == trackURI {
                isLiked = !target
            }
        }
        return true
    }

    private func run(_ command: String) {
        Task {
            _ = await AppleScript.run("tell application \"Spotify\" to \(command)")
            try? await Task.sleep(for: .milliseconds(250))
            await refreshLocal()
        }
    }

    // MARK: - Helpers

    private static func averageColour(of image: NSImage) -> NSColor? {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                  kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent),
              ]),
              let output = filter.outputImage
        else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &px, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        return NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255,
                       blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    /// The cover's average colour, lifted only when it's too dark to see on black.
    static func lifted(_ colour: NSColor) -> NSColor {
        let c = colour.usingColorSpace(.sRGB) ?? .white
        var (r, g, b) = (c.redComponent, c.greenComponent, c.blueComponent)
        let brightness = max(r, g, b)
        if brightness < 0.6 {
            let scale = brightness > 0.05 ? 0.6 / brightness : 1
            let add: CGFloat = brightness <= 0.05 ? 0.6 : 0
            r = min(1, r * scale + add); g = min(1, g * scale + add); b = min(1, b * scale + add)
        }
        return readable(NSColor(srgbRed: r, green: g, blue: b, alpha: 1))
    }

    /// The same colour, mixed with only as much white as it needs to reach a
    /// contrast of 4.5:1 on black.
    static func readable(_ colour: NSColor) -> NSColor {
        let base = colour.usingColorSpace(.sRGB) ?? .white
        for step in 0...20 {
            guard let mixed = base.blended(withFraction: CGFloat(step) / 20, of: .white)?.usingColorSpace(.sRGB)
            else { break }
            if (luminance(mixed) + 0.05) / 0.05 >= 4.5 { return mixed }
        }
        return .white
    }

    /// Makes a cover's average colour read clearly on black: bright, and properly
    /// coloured rather than muddy. Near-grey covers stay neutral instead of
    /// being pushed into a tint.
    static func boosted(_ colour: NSColor) -> NSColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (colour.usingColorSpace(.sRGB) ?? .white).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let isGrey = s < 0.08
        let saturation = isGrey ? s : min(1, max(s * 1.4, 0.4))
        let brightness = max(b, isGrey ? 0.85 : 0.9)
        var result = NSColor(hue: h, saturation: saturation, brightness: brightness, alpha: 1)
            .usingColorSpace(.sRGB) ?? .white
        // Deep blues and purples stay dark even at full brightness; lighten towards
        // white until the colour is easy to read on black.
        var mix: CGFloat = 0
        while luminance(result) < 0.42 && mix < 0.6 {
            mix += 0.05
            result = result.blended(withFraction: 0.05 / (1 - mix + 0.05), of: .white)?.usingColorSpace(.sRGB) ?? result
        }
        return result
    }

    /// Relative luminance (WCAG) of an sRGB colour.
    static func luminance(_ c: NSColor) -> CGFloat {
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }
}

/// Runs AppleScript off the main thread, one script at a time.
enum AppleScript {
    private static let queue = DispatchQueue(label: "vizor.applescript")

    static func run(_ source: String) async -> NSAppleEventDescriptor? {
        await withCheckedContinuation { continuation in
            queue.async {
                #if VIZOR_RENDER
                continuation.resume(returning: nil)   // render.sh never controls Spotify
                #else
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                continuation.resume(returning: error == nil ? result : nil)
                #endif
            }
        }
    }
}

#if VIZOR_RENDER
extension SpotifyPlayer {
    /// Made-up playback for render.sh.
    func setSample(title: String, artist: String, artwork: NSImage?, playing: Bool = true,
                   position: Double = 97, duration: Double = 228, liked: Bool = true,
                   shuffle: Bool = true, repeatMode: RepeatMode = .off) {
        isRunning = true
        isPlaying = playing
        self.title = title
        self.artist = artist
        album = "Sample"
        trackURI = "spotify:track:sample"
        self.duration = duration
        basePosition = position
        positionDate = Date()
        isLiked = liked
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        volume = 60
        self.artwork = artwork
        let average = artwork.flatMap(Self.averageColour(of:))
        accent = average.map { Color(nsColor: Self.boosted($0)) } ?? .white
        accentPlain = average.map { Color(nsColor: Self.lifted($0)) } ?? .white
    }
}
#endif
