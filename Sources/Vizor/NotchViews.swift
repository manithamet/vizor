//
//  NotchViews.swift
//  Vizor
//
//  Everything drawn inside the notch: the shape, the closed strip and the open player.
//
//  Design notes (Apple HIG):
//  - The notch body is solid black so it reads as part of the hardware, like the
//    Dynamic Island.
//  - Motion is physical (springs) and grows out of the camera housing; it is
//    toned down when Reduce Motion is on.
//  - Every control has an accessibility label; the two bars act as sliders for
//    VoiceOver.
//

import SwiftUI

/// Geometry and open/closed state shared by the window controller and the views.
@MainActor
final class NotchModel: ObservableObject {
    static let shared = NotchModel()

    @Published var isOpen = false
    /// What the open player shows in place of the artwork row.
    enum Panel { case none, lyrics, devices }
    @Published var panel: Panel = .none
    var showingLyrics: Bool { panel == .lyrics }
    /// Pointer is over the closed notch (before it opens).
    @Published var isHovering = false
    @Published var notchWidth: CGFloat = 200
    @Published var notchHeight: CGFloat = 32
    /// False on displays without a camera housing to hide behind.
    @Published var hasHardwareNotch = true

    static let openWidth: CGFloat = 460
    /// Everything in the open player except the progress section:
    /// 14 top + 64 art row + 10 + 48 controls + 20 bottom.
    static let openFixedHeight: CGFloat = 156
    var openContentHeight: CGFloat {
        Self.openFixedHeight
            + WaveformScrubber.sectionHeight(style: settings.progressStyle, timeAbove: settings.timeAbovePlayhead)
            + (panel != .none ? OpenPlayerView.lyricsExtraHeight : 0)
    }
    /// Inward curve where the shape meets the top of the screen.
    static let closedTopRadius: CGFloat = 6
    static let openTopRadius: CGFloat = 12
    static let closedBottomRadius: CGFloat = 10
    static let openBottomRadius: CGFloat = 30

    private var settings: VizorSettings { .shared }
    private var player: SpotifyPlayer { .shared }

    var marqueeWidth: CGFloat { CGFloat(settings.marqueeWidth) }
    var artSize: CGFloat { max(notchHeight - 10, 14) }
    /// Width of the song indicator at the far end of the right wing; 0 when off.
    var indicatorSize: CGFloat {
        switch settings.notchIndicator {
        case .discoBall, .discoBallOnly: return artSize - 3
        case .ring: return artSize - 6
        case .off: return 0
        }
    }
    /// What the album art and the indicator take from their wing, with the 8 pt gap to the text.
    private var leftExtra: CGFloat { settings.showAlbumArt ? artSize + 8 : 0 }
    private var rightExtra: CGFloat { indicatorSize > 0 ? indicatorSize + 8 : 0 }
    var leftWingWidth: CGFloat { leftExtra + marqueeWidth + 16 }
    var rightWingWidth: CGFloat { rightExtra + marqueeWidth + 16 }
    /// Both wings get the wider width so the notch stays centred.
    var wingWidth: CGFloat { max(leftWingWidth, rightWingWidth) }
    /// Text fills whatever its wing has left, so a wing without art or an
    /// indicator shows more text instead of an empty gap.
    var leftTextWidth: CGFloat { wingWidth - 16 - leftExtra }
    var rightTextWidth: CGFloat { wingWidth - 16 - rightExtra }
    var closedSize: CGSize {
        CGSize(width: notchWidth + 2 * wingWidth + 2 * Self.closedTopRadius, height: notchHeight)
    }
    var openSize: CGSize {
        CGSize(width: max(Self.openWidth, closedSize.width) + 2 * Self.openTopRadius,
               height: notchHeight + openContentHeight)
    }
    /// Tucked exactly behind the camera housing, so it's invisible.
    var restingSize: CGSize { CGSize(width: notchWidth, height: notchHeight) }

    // MARK: Peek (the hidden notch reaching out to offer play)

    enum PeekSide { case left, right }
    enum PeekKind { case resume, launch }

    /// Which side the play bump is peeking out on; nil when it isn't.
    @Published var peekSide: PeekSide?
    static let peekBump: CGFloat = 36

    /// ▶ to resume a paused song, ▶? when there's nothing to resume.
    var peekKind: PeekKind { player.hasTrack && !player.isPlaying ? .resume : .launch }
    /// The camera housing plus one bump. The camera-side edge (and its curve)
    /// stays hidden behind the housing.
    var peekSize: CGSize {
        CGSize(width: notchWidth + Self.peekBump + Self.closedTopRadius, height: notchHeight)
    }
    /// Horizontal shift of the peek shape from the screen's centre.
    var peekOffset: CGFloat {
        let shift = (Self.peekBump + Self.closedTopRadius) / 2
        return peekSide == .left ? -shift : shift
    }

    /// Whether the closed notch content should be shown at all.
    var showsClosedNotch: Bool {
        player.hasTrack && (!settings.hideWhenPaused || player.isPlaying)
    }

    /// The chosen text colour: song title, artist, song indicator and bars.
    var colour: Color {
        switch settings.textColour {
        case .album: return settings.vividAlbumColour ? player.accent : player.accentPlain
        case .white: return .white
        case .custom: return settings.customColour
        }
    }
}

/// The notch outline: square top edge that curves inward into the screen edge,
/// and rounded bottom corners, like the MacBook's own notch.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let b = max(0, min(bottomRadius, rect.height - t, (rect.width - 2 * t) / 2))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

let spotifyGreen = Color(red: 0.11, green: 0.73, blue: 0.33)

// MARK: - Root

struct NotchRootView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var hero

    private enum Phase { case resting, peek, closed, open }

    private var phase: Phase {
        if model.isOpen { return .open }
        if model.showsClosedNotch { return .closed }
        return model.peekSide != nil ? .peek : .resting
    }

    var body: some View {
        let phase = self.phase
        let (size, topRadius) = geometry(phase)
        let bottomRadius = phase == .open ? NotchModel.openBottomRadius : NotchModel.closedBottomRadius
        let shape = NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)

        VStack(spacing: 0) {
            // With a camera housing the shape rests hidden behind it and grows out;
            // without one it simply fades in and out.
            if phase != .resting || model.hasHardwareNotch {
                ZStack(alignment: .top) {
                    shape.fill(.black)

                    Group {
                        switch phase {
                        case .open:
                            OpenPlayerView(hero: hero)
                                .transition(openTransition)
                        case .closed:
                            ClosedView(hero: hero)
                                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                        case .peek:
                            PeekView(side: model.peekSide ?? .right)
                                .transition(.opacity)
                        case .resting:
                            Color.clear
                        }
                    }
                    .padding(.horizontal, topRadius)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .offset(x: phase == .peek ? model.peekOffset : 0)
                .scaleEffect(model.isHovering && phase == .closed && !reduceMotion ? 1.04 : 1, anchor: .top)
                .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(shapeAnimation(to: phase), value: phase)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.65), value: model.isHovering)
        .preferredColorScheme(.dark)
    }

    private func geometry(_ phase: Phase) -> (CGSize, CGFloat) {
        switch phase {
        case .open: return (model.openSize, NotchModel.openTopRadius)
        case .closed: return (model.closedSize, NotchModel.closedTopRadius)
        case .peek: return (model.peekSize, NotchModel.closedTopRadius)
        case .resting: return (model.restingSize, 0)
        }
    }

    /// Opening keeps a hint of bounce. Shrinking settles without overshoot:
    /// a bouncy spring would dip a few points below the camera housing for a
    /// moment before coming back, which looks like the notch shrinking.
    private func shapeAnimation(to phase: Phase) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        return phase == .open ? .spring(response: 0.42, dampingFraction: 0.8)
                              : .spring(response: 0.38, dampingFraction: 1)
    }

    private var openTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.92, anchor: .top))
                .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.06)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

// MARK: - Closed

struct ClosedView: View {
    var hero: Namespace.ID
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared
    /// Shared clock so both halves of the split title ticker stay in step.
    @State private var tickerStart = Date()
    /// The line being sung, when "Lyric line instead of the song title" is on.
    @State private var lyricLine: String?

    /// The song title, or the line being sung in its place.
    private var titleText: String { lyricLine ?? player.title }

    private enum Wing { case left, right }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if settings.showAlbumArt {
                    ArtworkView(size: model.artSize, radius: 5)
                        .matchedGeometryEffect(id: "artwork", in: hero)
                }
                wingText(.left)
            }
            .padding(.leading, 8)
            .frame(width: model.wingWidth, alignment: .leading)

            Color.clear.frame(width: model.notchWidth)

            HStack(spacing: 8) {
                wingText(.right)
                switch settings.notchIndicator {
                case .discoBall, .discoBallOnly:
                    DiscoBallIndicator(showRing: settings.notchIndicator == .discoBall, colour: model.colour,
                                       style: settings.discoStyle, spins: settings.discoSpins,
                                       playing: player.isPlaying)
                        .frame(width: model.indicatorSize, height: model.indicatorSize)
                case .ring:
                    ProgressRingIndicator(colour: model.colour)
                        .frame(width: model.indicatorSize, height: model.indicatorSize)
                case .off:
                    EmptyView()
                }
            }
            .padding(.trailing, 8)
            .frame(width: model.wingWidth, alignment: .trailing)
        }
        .frame(height: model.notchHeight)
        .onChange(of: titleText) { tickerStart = Date() }
        .onChange(of: settings.showArtist) { tickerStart = Date() }
        // Follow the lyrics: look the song up once, then check the line four
        // times a second, only updating the text when the line changes.
        .task(id: settings.lyricLineInNotch ? "\(player.trackURI)|\(player.title)" : "") {
            lyricLine = nil
            guard settings.lyricLineInNotch else { return }
            let store = LyricsStore.shared
            store.load(uri: player.trackURI, title: player.title, artist: player.artist,
                       album: player.album, duration: player.duration)
            while !Task.isCancelled {
                var line: String?
                if case .loaded(.synced(let lines)) = store.state,
                   let i = LRC.currentIndex(in: lines, at: player.position()) {
                    let text = lines[i].text.trimmingCharacters(in: .whitespaces)
                    line = text.isEmpty ? nil : text
                }
                if line != lyricLine { lyricLine = line }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now playing: \(player.title) by \(player.artist)")
        .accessibilityValue(lyricLine ?? "")
        .accessibilityHint("Point at the notch to open the player")
    }

    /// Artist on the chosen side and the title on the other; with the artist
    /// hidden, the title runs across both wings.
    @ViewBuilder private func wingText(_ wing: Wing) -> some View {
        let width = wing == .left ? model.leftTextWidth : model.rightTextWidth
        if !settings.showArtist {
            SplitTickerSegment(side: wing == .left ? .left : .right, text: titleText,
                               size: 11, weight: .semibold, color: model.colour,
                               segmentWidth: width, leftWidth: model.leftTextWidth, start: tickerStart)
        } else if (wing == .left) == (settings.artistSide == .left) {
            MarqueeText(text: player.artist, size: 11, weight: .medium, color: model.colour,
                        width: width)
        } else {
            MarqueeText(text: titleText, size: 11, weight: .semibold, color: model.colour,
                        width: width)
                .id(lyricLine == nil ? "title" : "lyric")
                .transition(.opacity)
        }
    }
}

// MARK: - Peek

/// The small bump that reaches out of the hidden notch: ▶ resumes the paused
/// song, ▶? opens Spotify and plays. The camera part stays empty.
struct PeekView: View {
    let side: NotchModel.PeekSide
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        let kind = model.peekKind
        HStack(spacing: 0) {
            if side == .right { camera }
            Button {
                taps += 1
                NotchWindowController.shared.peekActivated(kind)
            } label: {
                icon(kind)
                    .frame(width: NotchModel.peekBump, height: model.notchHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityLabel(kind == .resume ? "Resume \(player.title)" : "Open Spotify and play")
            if side == .left { camera }
        }
        .frame(height: model.notchHeight)
    }

    private var camera: some View {
        Color.clear.frame(width: model.notchWidth - NotchModel.closedTopRadius)
    }

    private func icon(_ kind: NotchModel.PeekKind) -> some View {
        HStack(alignment: .top, spacing: 0.5) {
            Image(systemName: "play.fill")
                .font(.system(size: 12, weight: .semibold))
            if kind == .launch {
                Image(systemName: "questionmark")
                    .font(.system(size: 8, weight: .bold))
                    .offset(y: -2)
            }
        }
        .foregroundStyle(.white.opacity(kind == .resume ? 0.85 : 0.6))
        .symbolEffect(.bounce, value: taps)
        .scaleEffect(hovering && !reduceMotion ? 1.15 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: hovering)
    }
}

// MARK: - Open player

struct OpenPlayerView: View {
    var hero: Namespace.ID
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared

    /// One inset for everything: art, progress bar and the outermost icons all
    /// line up with it on both sides.
    static let inset: CGFloat = 22
    static let bottomInset: CGFloat = 20
    private static let artSize: CGFloat = 64
    private static let rowSpacing: CGFloat = 14
    private static let likeWidth: CGFloat = 24
    /// Exactly what's left of the row, so nothing overflows into the margins.
    private static var textWidth: CGFloat {
        NotchModel.openWidth - 2 * inset - artSize - 2 * rowSpacing - likeWidth
    }

    /// Lyrics view: a 36 pt header, 12 pt gap and the lyrics, in place of the 64 pt art row.
    private static let compactArt: CGFloat = 36
    static let lyricsExtraHeight: CGFloat = compactArt + 12 + LyricsPanel.height - artSize
    private static var compactTextWidth: CGFloat {
        NotchModel.openWidth - 2 * inset - compactArt - 10 - rowSpacing - likeWidth
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.panel != .none {
                lyricsHeader
                Group {
                    if model.panel == .lyrics { LyricsPanel() } else { DevicesPanel() }
                }
                .padding(.top, 12)
                .transition(.opacity)
            } else {
                artRow
            }

            WaveformScrubber()
                .padding(.top, WaveformScrubber.topPadding(timeAbove: settings.timeAbovePlayhead))

            TransportControls()
                .padding(.top, 10)
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, model.notchHeight + 14)
        .padding(.bottom, Self.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) { topStrip }
        // Fetch lyrics only while the lyrics view is open, once per song.
        .task(id: model.showingLyrics ? "\(player.trackURI)|\(player.title)" : "") {
            guard model.showingLyrics else { return }
            LyricsStore.shared.load(uri: player.trackURI, title: player.title, artist: player.artist,
                                    album: player.album, duration: player.duration)
        }
        .onChange(of: settings.showLyricsButton) { _, on in
            if !on && model.panel == .lyrics { model.panel = .none }
        }
        .onChange(of: settings.showDevicesButton) { _, on in
            if !on && model.panel == .devices { model.panel = .none }
        }
    }

    /// Small art, title and artist, with the heart: the header while lyrics show.
    private var lyricsHeader: some View {
        HStack(alignment: .center, spacing: 0) {
            ArtworkView(size: Self.compactArt, radius: 8)
                .matchedGeometryEffect(id: "artwork", in: hero)
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: player.title, size: 13, weight: .semibold,
                            color: model.colour, width: Self.compactTextWidth)
                MarqueeText(text: player.artist, size: 12, weight: .regular,
                            color: model.colour, width: Self.compactTextWidth)
            }
            .frame(width: Self.compactTextWidth, alignment: .leading)
            .padding(.leading, 10)
            Spacer(minLength: Self.rowSpacing)
            LikeButton(edgeWidth: Self.likeWidth)
        }
        .frame(height: Self.compactArt)
    }

    // Art on the left inset, heart on the right; the flexible gap absorbs
    // any extra width so neither drifts off the inset.
    private var artRow: some View {
            HStack(alignment: .center, spacing: 0) {
                ArtworkView(size: Self.artSize, radius: 12)
                    .matchedGeometryEffect(id: "artwork", in: hero)
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    MarqueeText(text: player.title, size: 15, weight: .semibold,
                                color: model.colour, width: Self.textWidth)
                    MarqueeText(text: player.artist, size: 13, weight: .regular,
                                color: model.colour, width: Self.textWidth)
                }
                .frame(width: Self.textWidth, alignment: .leading)
                .padding(.leading, Self.rowSpacing)
                Spacer(minLength: Self.rowSpacing)
                LikeButton(edgeWidth: Self.likeWidth)
            }
    }

    /// The menu-bar strips either side of the camera housing: volume in one
    /// corner (chosen in Settings), the gear (and lyrics button) in the other.
    /// The icons line up with the inset like everything below them.
    private var topStrip: some View {
        HStack(spacing: 0) {
            if settings.volumeSide == .left {
                VolumeControl(room: cornerRoom, height: model.notchHeight, edge: .leading)
                Spacer(minLength: 0)
                if settings.showDevicesButton { devicesButton }
                if settings.showLyricsButton { lyricsButton(edge: .trailing) }
                settingsButton(edge: .trailing)
            } else {
                settingsButton(edge: .leading)
                if settings.showLyricsButton { lyricsButton(edge: .leading) }
                if settings.showDevicesButton { devicesButton }
                Spacer(minLength: 0)
                VolumeControl(room: cornerRoom, height: model.notchHeight, edge: .trailing)
            }
        }
        .padding(.horizontal, Self.inset - ControlButton.glyphPad)
    }

    private func lyricsButton(edge: HorizontalAlignment) -> some View {
        ControlButton(symbol: model.showingLyrics ? "quote.bubble.fill" : "quote.bubble", size: 12,
                      tint: model.showingLyrics ? model.colour : .white.opacity(0.5),
                      label: model.showingLyrics ? "Hide lyrics" : "Show lyrics",
                      box: CGSize(width: 28, height: min(model.notchHeight, 28))) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                model.panel = model.panel == .lyrics ? .none : .lyrics
            }
        }
        .contentTransition(.symbolEffect(.replace))
        .frame(height: model.notchHeight)
    }

    /// Spotify Connect: play on a phone, speaker or TV.
    private var devicesButton: some View {
        let on = model.panel == .devices
        return ControlButton(symbol: "hifispeaker.2" + (on ? ".fill" : ""), size: 12,
                             tint: on ? model.colour : .white.opacity(0.5),
                             label: on ? "Hide devices" : "Play on another device",
                             box: CGSize(width: 28, height: min(model.notchHeight, 28))) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                model.panel = on ? .none : .devices
            }
        }
        .contentTransition(.symbolEffect(.replace))
        .frame(height: model.notchHeight)
    }

    private func settingsButton(edge: HorizontalAlignment) -> some View {
        ControlButton(symbol: "gearshape.fill", size: 12, tint: .white.opacity(0.5),
                      label: "Vizor Settings",
                      box: CGSize(width: 28, height: min(model.notchHeight, 28)),
                      alignment: edge == .leading ? .leading : .trailing) {
            // Get out of the way at once so the player doesn't cover Settings.
            NotchWindowController.shared.dismiss()
            SettingsWindowController.shared.show()
        }
        .frame(height: model.notchHeight)
    }

    /// Width of one top corner, from the icon's box to just short of the camera housing.
    private var cornerRoom: CGFloat {
        let contentWidth = max(NotchModel.openWidth, model.closedSize.width)
        return (contentWidth - model.notchWidth) / 2 - Self.inset + ControlButton.glyphPad - 10
    }
}

struct LikeButton: View {
    /// Layout width; the heart's right edge sits exactly on its trailing edge.
    var edgeWidth: CGFloat
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var web = SpotifyWeb.shared
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var settings = VizorSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bursts = 0

    var body: some View {
        let liked = player.isLiked == true
        let pausedUntil = web.likesPausedUntil
        let usable = web.isConnected && pausedUntil == nil
        ControlButton(
            symbol: liked ? "heart.fill" : "heart", size: 16,
            tint: liked ? model.colour.opacity(usable ? 1 : 0.5) : .white.opacity(usable ? 0.85 : 0.35),
            label: pausedUntil.map { "Spotify has paused likes for Vizor until \($0.formatted(date: .omitted, time: .shortened))" }
                ?? (liked ? "Remove from Liked Songs"
                    : (web.isConnected ? "Add to Liked Songs" : "Connect Spotify to like songs")),
            box: CGSize(width: edgeWidth + ControlButton.glyphPad, height: 32),
            alignment: .trailing
        ) {
            if !player.toggleLike() {
                NotchWindowController.shared.dismiss()
                SetupWindowController.shared.show()
            }
        }
        // Glow sits behind the heart; Fireworks and Sparks fly out over it.
        .background {
            if settings.likeAnimation == .glow { HeartGlow(trigger: bursts, colour: model.colour) }
        }
        .overlay {
            switch settings.likeAnimation {
            case .fireworks: HeartFireworks(trigger: bursts, colour: model.colour)
            case .sparks: HeartBurst(trigger: bursts, colour: model.colour)
            case .glow, .off: EmptyView()
            }
        }
        .padding(.trailing, -ControlButton.glyphPad)
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.bounce, value: liked)
        .onChange(of: liked) { _, nowLiked in
            if nowLiked && !reduceMotion && settings.likeAnimation != .off { bursts += 1 }
        }
    }
}

/// A soft halo of the text colour blooms behind the heart, then fades away.
/// Sized to stay inside the player's edge.
struct HeartGlow: View {
    let trigger: Int
    let colour: Color

    private struct Values {
        var opacity: Double = 0
        var scale: CGFloat = 0.5
    }

    var body: some View {
        let lighter = Color(nsColor: WaveformScrubber.gradient(for: colour).1)
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [colour.opacity(0.7), colour.opacity(0.25), colour.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 28))
                .frame(width: 56, height: 56)
            Circle()
                .fill(RadialGradient(colors: [lighter.opacity(0.8), lighter.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 12))
                .frame(width: 24, height: 24)
        }
        .keyframeAnimator(initialValue: Values(), trigger: trigger) { content, v in
            content.opacity(v.opacity).scaleEffect(v.scale)
        } keyframes: { _ in
            KeyframeTrack(\.opacity) {
                CubicKeyframe(1, duration: 0.18)     // bloom
                LinearKeyframe(1, duration: 0.2)
                CubicKeyframe(0.35, duration: 0.45)  // settle to an aura
                CubicKeyframe(0, duration: 0.5)
            }
            KeyframeTrack(\.scale) {
                SpringKeyframe(1.05, duration: 0.35, spring: .bouncy)
                CubicKeyframe(0.85, duration: 0.98)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Twelve light streaks burst out from the heart in four shades of the text
/// colour, leave sparks at their tips that drift down and fade.
struct HeartFireworks: View {
    let trigger: Int
    let colour: Color

    var body: some View {
        let (deeper, lighter) = WaveformScrubber.gradient(for: colour)
        let palette = [colour, Color(nsColor: lighter), .white, Color(nsColor: deeper)]
        Color.clear
            .frame(width: 64, height: 64)
            .keyframeAnimator(initialValue: 1.0, trigger: trigger) { content, progress in
                content.overlay {
                    Canvas { ctx, size in Self.draw(ctx, size: size, progress: progress, palette: palette) }
                }
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: 0.9)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    nonisolated private static func draw(_ ctx: GraphicsContext, size: CGSize, progress p: Double, palette: [Color]) {
        guard p < 1 else { return }
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let out = 1 - pow(1 - p, 3)                       // fast start, gentle finish
        if p < 0.25 {                                      // quick flash at the start
            let r = 6 + 10 * p / 0.25
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                     with: .color(palette[1].opacity((0.25 - p) * 1.6)))
        }
        for i in 0..<12 {
            let angle = (Double(i) * 30 + (i % 2 == 1 ? 8 : 0)) * .pi / 180
            let dir = CGVector(dx: cos(angle), dy: sin(angle))
            let start = 7 + 14 * out
            let length = 7 * (1 - p) + 1.5
            let drop = 5 * p * p                           // a little gravity
            let a = CGPoint(x: c.x + dir.dx * start, y: c.y + dir.dy * start + drop)
            let b = CGPoint(x: c.x + dir.dx * (start + length), y: c.y + dir.dy * (start + length) + drop)
            var streak = Path()
            streak.move(to: a)
            streak.addLine(to: b)
            let colour = palette[i % palette.count]
            ctx.stroke(streak, with: .color(colour.opacity(pow(1 - p, 1.5))),
                       style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            let d = (i % 2 == 0 ? 2.8 : 2.2) * (1 - p * 0.5)
            let tip = CGPoint(x: c.x + dir.dx * (start + length + 1.5), y: c.y + dir.dy * (start + length + 1.5) + drop)
            ctx.fill(Path(ellipseIn: CGRect(x: tip.x - d / 2, y: tip.y - d / 2, width: d, height: d)),
                     with: .color(colour.opacity(1 - p)))
        }
    }
}

/// Sparks and a ring that fly out from the heart when a song is liked.
struct HeartBurst: View {
    let trigger: Int
    let colour: Color
    @State private var progress: CGFloat = 1   // 0 = just liked, 1 = finished (invisible)

    var body: some View {
        ZStack {
            Circle()
                .stroke(colour.opacity(0.55), lineWidth: 1.5)
                .frame(width: 14 + 24 * progress, height: 14 + 24 * progress)
            ForEach(0..<7, id: \.self) { i in
                let angle = Double(i) / 7 * 2 * .pi - .pi / 2
                Circle()
                    .fill(colour)
                    .frame(width: i % 2 == 0 ? 5 : 4, height: i % 2 == 0 ? 5 : 4)
                    .offset(x: cos(angle) * (8 + 14 * progress), y: sin(angle) * (8 + 14 * progress))
            }
        }
        .opacity(Double(1 - progress))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) {
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { progress = 0 }
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.6)) { progress = 1 }
            }
        }
    }
}

/// Shuffle and repeat on the insets with the three playback buttons between
/// them, so play/pause sits exactly in the middle of the player.
struct TransportControls: View {
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var web = SpotifyWeb.shared
    @State private var forwardTaps = 0
    @State private var backTaps = 0

    var body: some View {
        buttons.frame(height: 48)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "shuffle", size: 14,
                          tint: player.shuffle ? model.colour : .white.opacity(0.55),
                          label: player.shuffle ? "Turn off shuffle" : "Shuffle",
                          alignment: .leading) {
                player.toggleShuffle()
            }
            Spacer()
            ControlButton(symbol: "backward.fill", size: 18, label: "Previous") {
                backTaps += 1
                player.previous()
            }
            .symbolEffect(.bounce, value: backTaps)
            Spacer()
            PlayPauseButton()
            Spacer()
            ControlButton(symbol: "forward.fill", size: 18, label: "Next") {
                forwardTaps += 1
                player.next()
            }
            .symbolEffect(.bounce, value: forwardTaps)
            Spacer()
            ControlButton(symbol: player.repeatMode == .track ? "repeat.1" : "repeat", size: 14,
                          tint: player.repeatMode == .off ? .white.opacity(0.55) : model.colour,
                          label: repeatLabel, alignment: .trailing) {
                player.cycleRepeat()
            }
            .contentTransition(.symbolEffect(.replace))
        }
        // Outer icons sit exactly on the inset, in line with the progress bar.
        .padding(.horizontal, -ControlButton.glyphPad)
    }

    private var repeatLabel: String {
        switch player.repeatMode {
        case .off: return "Repeat"
        case .context: return web.isConnected ? "Repeat one" : "Turn off repeat (connect Spotify for repeat one)"
        case .track: return "Turn off repeat"
        }
    }
}

/// Volume, in a top corner of the open player opposite the gear. Tap the speaker
/// to mute; point at it and a slim bar slides out towards the camera housing.
/// The bar is neutral white so it never looks like song progress.
struct VolumeControl: View {
    /// Width available from the icon's box to just short of the camera housing.
    var room: CGFloat
    var height: CGFloat
    /// The player edge the icon sits on; the bar grows away from it.
    var edge: HorizontalAlignment = .leading
    @ObservedObject var player = SpotifyPlayer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    @State private var dragLevel: Double?
    @State private var collapseTask: Task<Void, Never>?

    private static let iconBox: CGFloat = 30
    private static let spacing: CGFloat = 4
    private var level: Double { dragLevel ?? player.volume / 100 }
    private var barWidth: CGFloat { min(max(room - Self.iconBox - Self.spacing, 40), 90) }

    static func symbol(for level: Double) -> String {
        switch level {
        case ...0: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            if edge == .leading {
                speaker
                if open { bar }
            } else {
                if open { bar }
                speaker
            }
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                collapseTask?.cancel()
                open = true
            } else {
                scheduleCollapse()
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.8),
                   value: open)
        .onDisappear { collapseTask?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((level * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            player.setVolume(player.volume + (direction == .increment ? 10 : -10))
        }
        .accessibilityAction(named: level > 0 ? "Mute" : "Unmute") { player.toggleMute() }
    }

    private var speaker: some View {
        ControlButton(symbol: Self.symbol(for: level), size: 12,
                      tint: .white.opacity(open ? 0.85 : 0.5),
                      label: level > 0 ? "Mute" : "Unmute",
                      box: CGSize(width: Self.iconBox, height: min(height, 28)),
                      alignment: edge == .leading ? .leading : .trailing) {
            player.toggleMute()
        }
        .contentTransition(.symbolEffect(.replace))
    }

    /// Fills left to right on either side; it only grows from the icon's side.
    private var bar: some View {
        SlimBar(fraction: level, colour: .white, active: true,
                onChange: { f in
                    dragLevel = f
                    player.setVolume(f * 100)
                },
                onEnd: { f in
                    player.setVolume(f * 100)
                    dragLevel = nil
                })
            .frame(width: barWidth)
            .transition(reduceMotion ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.2,
                                                         anchor: edge == .leading ? .leading : .trailing)))
    }

    private func scheduleCollapse() {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            if NSEvent.pressedMouseButtons != 0 {
                scheduleCollapse()      // still dragging the bar; check again shortly
                return
            }
            open = false
        }
    }
}

/// The primary control, on a soft translucent disc.
struct PlayPauseButton: View {
    @ObservedObject var player = SpotifyPlayer.shared
    @State private var hovering = false

    var body: some View {
        Button { player.playPause() } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .background(Circle().fill(.white.opacity(hovering ? 0.2 : 0.14)))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(player.isPlaying ? "Pause" : "Play")
        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
    }
}

extension View {
    /// render.sh's capture skips the filter SwiftUI tints some symbols with, so
    /// there they are flattened first. Does nothing in the app.
    @ViewBuilder func flattenedForRender() -> some View {
        #if VIZOR_RENDER
        drawingGroup()
        #else
        self
        #endif
    }
}

struct PressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ControlButton: View {
    let symbol: String
    var size: CGFloat = 15
    var tint: Color = .white
    var label: String
    var box = CGSize(width: 36, height: 32)
    /// Where the icon sits in its box; edge buttons align to the inset.
    var alignment: Alignment = .center
    let action: () -> Void
    @State private var hovering = false

    /// Space between an icon and its hover disc.
    static let glyphPad: CGFloat = 7

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .padding(Self.glyphPad)
                .flattenedForRender()
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .frame(width: box.width, height: box.height, alignment: alignment)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .help(label)
        .accessibilityLabel(label)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// MARK: - Bars

/// A thin bar that thickens while you point at or drag it (Apple Music style).
struct SlimBar: View {
    var fraction: Double
    var colour: Color
    var active: Bool
    var onChange: (Double) -> Void
    var onEnd: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(colour).frame(width: width * min(max(fraction, 0), 1))
            }
            .frame(height: active ? 7 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onChange(min(max($0.location.x / width, 0), 1)) }
                    .onEnded { onEnd(min(max($0.location.x / width, 0), 1)) }
            )
        }
        .frame(height: 12)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: active)
    }
}

struct ProgressScrubber: View {
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var model = NotchModel.shared
    @State private var dragFraction: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(player.duration, 1)
            let fraction = dragFraction ?? min(player.position(at: context.date) / duration, 1)
            VStack(spacing: 4) {
                SlimBar(fraction: fraction, colour: model.colour,
                        active: hovering || dragFraction != nil,
                        onChange: { dragFraction = $0 },
                        onEnd: { f in
                            player.seek(to: f * player.duration)
                            dragFraction = nil
                        })
                HStack {
                    Text(Self.format(fraction * player.duration))
                    Spacer()
                    Text("-" + Self.format(max(0, player.duration - fraction * player.duration)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Self.format(player.position())) of \(Self.format(player.duration))")
        .accessibilityAdjustableAction { direction in
            let step: Double = direction == .increment ? 10 : -10
            player.seek(to: min(max(player.position() + step, 0), player.duration))
        }
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Lyrics

/// Four large lines that follow the song: the line being sung in bold white,
/// the one before faded, the next ones a little brighter. Click a line to jump
/// to it. Lyrics without timing are shown as a plain list you can scroll.
struct LyricsPanel: View {
    @ObservedObject var store = LyricsStore.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let lineHeight: CGFloat = 26
    static let visibleLines = 4
    static var height: CGFloat { lineHeight * CGFloat(visibleLines) }

    var body: some View {
        Group {
            switch store.state {
            case .idle, .loading:
                status(spinner: true, "Finding lyrics…")
            case .unavailable:
                status(spinner: false, "No lyrics for this song")
            case .failed:
                HStack(spacing: 10) {
                    status(spinner: false, "Couldn't load lyrics")
                    Button("Try again") {
                        LyricsStore.shared.load(uri: player.trackURI, title: player.title, artist: player.artist,
                                                album: player.album, duration: player.duration, retry: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                }
            case .loaded(.synced(let lines)):
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    synced(lines, current: LRC.currentIndex(in: lines, at: player.position(at: context.date)))
                }
            case .loaded(.plain(let lines)):
                plain(lines)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: Self.height, alignment: .topLeading)
        .clipped()
    }

    private func synced(_ lines: [LyricLine], current: Int?) -> some View {
        let start = max((current ?? 0) - 1, 0)
        let end = min(start + Self.visibleLines, lines.count)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(start..<end, id: \.self) { i in
                let isCurrent = i == current
                let text = lines[i].text.isEmpty ? "♪" : lines[i].text
                Text(text)
                    .font(.system(size: isCurrent ? 18 : 16, weight: .bold))
                    .foregroundStyle(.white.opacity(isCurrent ? 1 : (current.map { i < $0 } ?? false) ? 0.3 : 0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.lineHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { player.seek(to: lines[i].time) }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(isCurrent ? [.isSelected] : [])
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: current)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lyrics")
    }

    private func plain(_ lines: [String]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                Text("These lyrics aren't time-synced")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func status(spinner: Bool, _ text: String) -> some View {
        HStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small) }
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
        }
        .frame(height: Self.lineHeight)
    }
}

// MARK: - Waveform progress

/// Song progress, drawn as a waveform or a classic bar (Settings → Appearance).
/// Waveform: played lines run in a gradient from a deeper to a lighter shade of
/// the text colour; the lines around the playhead gently move while music plays,
/// each with its own soft glow that rises and falls with it. The elapsed time
/// can ride above the playhead in a small pill, or sit at the left.
struct WaveformScrubber: View {
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var settings = VizorSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragFraction: Double?
    @State private var hovering = false

    static let lineCount = 84
    static let lineWidth: CGFloat = 2
    static let waveHeight: CGFloat = 20
    static let barHeight: CGFloat = 12
    /// Room above the track for the pill and its point.
    static let pillArea: CGFloat = 24
    /// Extra room around the waveform so its glow is never cut off.
    private static let glowRoom: CGFloat = 10
    private static let timesHeight: CGFloat = 16   // 4 spacing + 12 label

    static func topPadding(timeAbove: Bool) -> CGFloat { timeAbove ? 2 : 14 }

    static func trackHeight(_ style: VizorSettings.ProgressStyle) -> CGFloat {
        style == .waveform ? waveHeight : barHeight
    }

    /// Height of the whole progress section, so the player can size itself.
    static func sectionHeight(style: VizorSettings.ProgressStyle, timeAbove: Bool) -> CGFloat {
        topPadding(timeAbove: timeAbove) + (timeAbove ? pillArea : 0) + trackHeight(style) + timesHeight
    }

    var body: some View {
        let style = settings.progressStyle
        let timeAbove = settings.timeAbovePlayhead
        let pillArea = timeAbove ? Self.pillArea : 0
        let trackHeight = Self.trackHeight(style)
        let animating = style == .waveform && player.isPlaying && !reduceMotion
        let (from, to) = Self.gradient(for: model.colour)
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !animating && dragFraction == nil)) { context in
            let duration = max(player.duration, 1)
            let fraction = dragFraction ?? min(player.position(at: context.date) / duration, 1)
            let time = context.date.timeIntervalSinceReferenceDate
            VStack(spacing: 4) {
                GeometryReader { geo in
                    let width = max(geo.size.width, 1)
                    let playX = width * fraction
                    ZStack(alignment: .topLeading) {
                        if timeAbove {
                            TimePill(text: ProgressScrubber.format(fraction * player.duration))
                                .position(x: min(max(playX, TimePill.width / 2), width - TimePill.width / 2),
                                          y: TimePill.totalHeight / 2)
                        }
                        if style == .waveform {
                            let room = Self.glowRoom
                            Canvas { ctx, size in
                                drawWave(ctx, size: size, inset: room, playX: playX, time: time,
                                         animating: animating, from: from, to: to)
                            }
                            .frame(width: width + 2 * room, height: trackHeight + 2 * room)
                            .offset(x: -room, y: pillArea - room)
                            .allowsHitTesting(false)
                        } else {
                            ClassicBar(fraction: fraction, colour: model.colour,
                                       active: hovering || dragFraction != nil)
                                .frame(width: width, height: trackHeight)
                                .offset(y: pillArea)
                        }
                    }
                    .frame(width: width, height: pillArea + trackHeight, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { dragFraction = min(max($0.location.x / width, 0), 1) }
                            .onEnded {
                                player.seek(to: min(max($0.location.x / width, 0), 1) * player.duration)
                                dragFraction = nil
                            }
                    )
                }
                .frame(height: pillArea + trackHeight)
                HStack {
                    if !timeAbove {
                        Text(ProgressScrubber.format(fraction * player.duration))
                    }
                    Spacer()
                    Text("-" + ProgressScrubber.format(max(0, player.duration - fraction * player.duration)))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(ProgressScrubber.format(player.position())) of \(ProgressScrubber.format(player.duration))")
        .accessibilityAdjustableAction { direction in
            let step: Double = direction == .increment ? 10 : -10
            player.seek(to: min(max(player.position() + step, 0), player.duration))
        }
    }

    /// Draws the waveform inside a canvas that has `inset` points of spare room
    /// on every side for the glow.
    private func drawWave(_ ctx: GraphicsContext, size: CGSize, inset: CGFloat, playX: CGFloat, time: Double,
                          animating: Bool, from: NSColor, to: NSColor) {
        let n = Self.lineCount
        let trackWidth = size.width - 2 * inset
        let trackHeight = size.height - 2 * inset
        let step = (trackWidth - Self.lineWidth) / CGFloat(n - 1)
        let seed = Self.seed(for: player.trackURI)
        let playIndex = Int((playX / max(trackWidth, 1)) * CGFloat(n - 1))
        let unplayed = GraphicsContext.Shading.color(.white.opacity(hovering || dragFraction != nil ? 0.25 : 0.15))

        var lines: [(rect: CGRect, played: Bool, t: CGFloat, distance: Int)] = []
        for i in 0..<n {
            let x = inset + CGFloat(i) * step
            let d = Double(i)
            // A waveform-like envelope: a slow swell, mid-frequency detail and fine
            // texture. Each song gets its own stable shape from its seed.
            var level = 0.45 * abs(sin(d * 0.19 + seed))
                + 0.35 * abs(sin(d * 1.31 + seed * 1.7))
                + 0.25 * abs(sin(d * 2.73 + seed * 0.3))
            let distance = abs(i - playIndex)
            if distance <= 4 {
                let near = 1 - Double(distance) / 5
                level += 0.3 * near
                if animating { level += 0.18 * near * sin(time * 6 + d * 0.9) }
            }
            let h = max(2.5, min(trackHeight, 2.5 + (trackHeight - 2.5) * CGFloat(min(level, 1))))
            let rect = CGRect(x: x, y: inset + (trackHeight - h) / 2, width: Self.lineWidth, height: h)
            let played = x - inset + Self.lineWidth / 2 <= playX
            lines.append((rect, played, playIndex > 0 ? CGFloat(i) / CGFloat(playIndex) : 1, distance))
        }

        // Each line near the playhead gets its own soft glow, the same height as the
        // line, so the glow rises and falls exactly as the line moves.
        if settings.playheadGlow {
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 3.5))
                for line in lines where line.distance <= 4 {
                    let strength = (1 - Double(line.distance) / 5) * (line.played ? 0.85 : 0.35)
                    glow.fill(Path(roundedRect: line.rect.insetBy(dx: -1.5, dy: -1.5), cornerRadius: 2.5),
                              with: .color(Color(nsColor: to).opacity(strength)))
                }
            }
        }
        for line in lines {
            let path = Path(roundedRect: line.rect, cornerRadius: Self.lineWidth / 2)
            if line.played {
                let colour = from.blended(withFraction: min(max(line.t, 0), 1), of: to) ?? to
                ctx.fill(path, with: .color(Color(nsColor: colour)))
            } else {
                ctx.fill(path, with: unplayed)
            }
        }
    }

    /// Deeper and lighter shades of the text colour for the played gradient.
    static func gradient(for colour: Color) -> (NSColor, NSColor) {
        let base = NSColor(colour).usingColorSpace(.sRGB) ?? .white
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let deeper = NSColor(hue: h, saturation: s < 0.08 ? s : min(1, s * 1.15 + 0.08),
                             brightness: b * 0.82, alpha: 1)
        let lighter = base.blended(withFraction: 0.3, of: .white) ?? base
        return (deeper, lighter)
    }

    /// A stable number per track, so its waveform keeps the same shape.
    private static func seed(for uri: String) -> Double {
        var hash: UInt64 = 5381
        for byte in uri.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return Double(hash % 10_000) / 1_000
    }
}

/// The classic progress bar: a thin line that thickens while you point at or drag it.
struct ClassicBar: View {
    var fraction: Double
    var colour: Color
    var active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(colour).frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
            .frame(height: active ? 7 : 4)
            .frame(maxHeight: .infinity)
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: active)
    }
}

/// The elapsed time in a pill whose point flows out of it (one shape,
/// one colour) and touches the playhead.
struct TimePill: View {
    let text: String

    static let width: CGFloat = 42
    static let pillHeight: CGFloat = 18
    static let pointHeight: CGFloat = 5
    static var totalHeight: CGFloat { pillHeight + pointHeight }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: Self.width, height: Self.pillHeight)
            .padding(.bottom, Self.pointHeight)
            .background(PillWithPoint(pillHeight: Self.pillHeight).fill(.white.opacity(0.17)))
            .overlay(PillWithPoint(pillHeight: Self.pillHeight).stroke(.white.opacity(0.22), lineWidth: 0.75))
            .allowsHitTesting(false)
    }
}

/// A capsule with a short point centred underneath, joined by curved shoulders
/// and ending in a rounded tip.
struct PillWithPoint: Shape {
    var pillHeight: CGFloat
    var pointWidth: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = pillHeight, r = h / 2, cx = rect.midX, sw = pointWidth / 2
        let tip = rect.minY + rect.height
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + w - r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.minX + w - r, y: rect.minY + r), radius: r,
                 startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: cx + sw + 5, y: rect.minY + h))
        p.addCurve(to: CGPoint(x: cx + 0.9, y: tip - 0.2),
                   control1: CGPoint(x: cx + sw + 1.5, y: rect.minY + h),
                   control2: CGPoint(x: cx + 2.2, y: tip - 0.6))
        p.addQuadCurve(to: CGPoint(x: cx - 0.9, y: tip - 0.2), control: CGPoint(x: cx, y: tip + 0.15))
        p.addCurve(to: CGPoint(x: cx - sw - 5, y: rect.minY + h),
                   control1: CGPoint(x: cx - 2.2, y: tip - 0.6),
                   control2: CGPoint(x: cx - sw - 1.5, y: rect.minY + h))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY + h))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - Pieces

struct ArtworkView: View {
    @ObservedObject var player = SpotifyPlayer.shared
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let art = player.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .id(ObjectIdentifier(art))
                    .transition(.opacity)
            } else {
                Color.white.opacity(0.1)
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.5))
                    .font(.system(size: size * 0.42))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: player.artwork.map(ObjectIdentifier.init))
        .accessibilityHidden(true)
    }
}

/// Text that scrolls left in a loop when it doesn't fit, like a terminal ticker.
/// With Reduce Motion on it stays still and truncates instead.
struct MarqueeText: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight
    var color: Color
    var width: CGFloat
    var speed: Double = VizorSettings.shared.scrollSpeed.pointsPerSecond
    var pause: Double = 1.6     // seconds at the start of each loop
    private let gap: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    private var textWidth: CGFloat { Self.measure(text, size: size, weight: weight) }

    var body: some View {
        if reduceMotion {
            Text(text)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: width, alignment: .leading)
        } else {
            scrolling
        }
    }

    /// Core Animation does the scrolling (see MarqueeLayer.swift), so the
    /// notch isn't redrawn every frame.
    private var scrolling: some View {
        LayerMarquee(text: text, size: size, weight: Self.nsWeight(weight), colour: NSColor(color),
                     width: width, speed: speed, pause: pause, gap: gap, start: start)
            .frame(width: width, alignment: .leading)
            .onChange(of: text) { start = Date() }
    }

    static func measure(_ text: String, size: CGFloat, weight: Font.Weight) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: nsWeight(weight))
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    static func nsWeight(_ w: Font.Weight) -> NSFont.Weight {
        switch w {
        case .bold: return .bold
        case .semibold: return .semibold
        case .medium: return .medium
        case .light: return .light
        default: return .regular
        }
    }
}

/// One half of the song title when it spans both wings (artist hidden).
/// The two halves are adjacent windows onto one continuous line, so letters
/// jump straight across the camera notch instead of hiding behind it.
/// A title that fits in one wing stays still on the left. With Reduce Motion
/// on, the title is truncated in the left wing.
struct SplitTickerSegment: View {
    enum Side { case left, right }

    let side: Side
    let text: String
    var size: CGFloat
    var weight: Font.Weight
    var color: Color
    var segmentWidth: CGFloat
    /// Width of the left half: where the right half picks the line up.
    var leftWidth: CGFloat
    var start: Date
    var speed: Double = VizorSettings.shared.scrollSpeed.pointsPerSecond
    var pause: Double = 1.6
    private let gap: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Text(side == .left ? text : "")
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: segmentWidth, alignment: .leading)
        } else {
            ticker
        }
    }

    /// Core Animation does the scrolling. Both halves share `start`, so they
    /// move in step; the right half shows the stretch of the line just after
    /// the left half (three copies cover both at any point in the loop). Only
    /// the outer edges fade; the inner edges meet the camera housing.
    @ViewBuilder private var ticker: some View {
        let overflow = MarqueeText.measure(text, size: size, weight: weight) > leftWidth
        if !overflow && side == .right {
            Color.clear.frame(width: segmentWidth)
        } else {
            LayerMarquee(text: text, size: size, weight: MarqueeText.nsWeight(weight), colour: NSColor(color),
                         width: segmentWidth, speed: speed, pause: pause, gap: gap, start: start,
                         windowOffset: side == .right ? leftWidth : 0, scrollsBeyond: leftWidth, copies: 3,
                         leadingFade: side == .left ? 0.08 : 0, trailingFade: side == .right ? 0.08 : 0)
                .frame(width: segmentWidth, alignment: .leading)
        }
    }
}
