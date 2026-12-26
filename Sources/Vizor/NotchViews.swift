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

    static let minOpenWidth: CGFloat = 420
    /// The open player is never narrower than the closed notch can get, and keeps
    /// one width from song to song.
    var openWidth: CGFloat {
        max(Self.minOpenWidth, closedWidth(wing: maxWingWidth) - 2 * Self.openTopRadius)
    }
    private var openFixedHeight: CGFloat {
        OpenPlayerView.fixedHeight
            + WaveformScrubber.sectionHeight(style: settings.progressStyle, timeAbove: settings.timeAbovePlayhead)
    }
    var openContentHeight: CGFloat { openFixedHeight + OpenPlayerView.panelExtraHeight(panelHeight) }
    /// Lyrics and devices take only the height they need, so "No lyrics" doesn't
    /// hold open an empty panel.
    private var panelHeight: CGFloat? {
        switch panel {
        case .none: return nil
        case .lyrics: return LyricsPanel.height(for: LyricsStore.shared.state)
        case .devices:
            return DevicesPanel.height(for: DeviceStore.shared.state, connected: SpotifyWeb.shared.isConnected)
        }
    }
    /// Room for the player at its tallest, so the window never resizes mid-animation.
    var maxOpenSize: CGSize {
        CGSize(width: openSize.width,
               height: notchHeight + openFixedHeight
                   + OpenPlayerView.panelExtraHeight(max(LyricsPanel.fullHeight, DevicesPanel.fullHeight)))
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
    /// Margin at each outer edge: the same as above and below the album art, so
    /// its corners follow the notch's.
    var edgeMargin: CGFloat { (notchHeight - artSize) / 2 }
    static let gap: CGFloat = 8
    /// What the album art and the indicator take from their wing, with the gap to the text.
    private var leftExtra: CGFloat { settings.showAlbumArt ? artSize + Self.gap : 0 }
    private var rightExtra: CGFloat { indicatorSize > 0 ? indicatorSize + Self.gap : 0 }
    private var wingMargins: CGFloat { edgeMargin + Self.gap }
    /// How wide each wing is when the text needs all the space allowed in Settings.
    private var maxWingWidth: CGFloat { marqueeWidth + max(leftExtra, rightExtra) + wingMargins }

    /// The width each side gives its text. Text can fill whatever its wing has
    /// left; with "Shrink to fit short titles" it takes only what it needs.
    var textWidths: (left: CGFloat, right: CGFloat) {
        let leftRoom = maxWingWidth - wingMargins - leftExtra
        let rightRoom = maxWingWidth - wingMargins - rightExtra
        // Lyric lines change every few seconds; the notch shouldn't resize with them.
        guard settings.shrinkToFit, !settings.lyricLineInNotch else { return (leftRoom, rightRoom) }
        let title = MarqueeText.measure(player.title, size: settings.notchText, weight: .semibold)
        guard settings.showArtist else {
            return title > leftRoom ? (leftRoom, rightRoom) : (title, 0)
        }
        let artist = MarqueeText.measure(player.artist, size: settings.notchText, weight: .medium)
        return settings.artistSide == .left ? (min(artist, leftRoom), min(title, rightRoom))
                                            : (min(title, leftRoom), min(artist, rightRoom))
    }
    /// Both wings get the wider width so the notch stays centred.
    var wingWidth: CGFloat {
        let text = textWidths
        return max(text.left + leftExtra, text.right + rightExtra) + wingMargins
    }
    private func closedWidth(wing: CGFloat) -> CGFloat { notchWidth + 2 * wing + 2 * Self.closedTopRadius }
    var closedSize: CGSize { CGSize(width: closedWidth(wing: wingWidth), height: notchHeight) }
    var openSize: CGSize {
        CGSize(width: openWidth + 2 * Self.openTopRadius, height: notchHeight + openContentHeight)
    }
    /// Tucked exactly behind the camera housing, so it's invisible.
    var restingSize: CGSize { CGSize(width: notchWidth, height: notchHeight) }

    // MARK: Peek (the hidden notch reaching out to offer play)

    enum PeekSide { case left, right }
    enum PeekKind {
        case resume, launch

        /// What VoiceOver says for it.
        func label(title: String) -> String {
            self == .resume ? "Resume \(title)" : "Open Spotify and play"
        }
    }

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

    /// The chosen colour: closed notch text, song indicator, progress and
    /// anything that's switched on.
    var colour: Color {
        switch settings.textColour {
        case .album: return settings.vividAlbumColour ? player.accent : player.accentPlain
        case .white: return .white
        case .custom:
            // Dark picks are lightened just enough to read on black.
            return Color(nsColor: SpotifyPlayer.readable(NSColor(settings.customColour)))
        }
    }
    /// Title and artist in the open player.
    var titleColour: Color { settings.titleStyle == .white ? .white : colour }
    var artistColour: Color { settings.titleStyle == .white ? .secondaryOnBlack : colour }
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

/// For large decorative icons; text uses `Color.goodNews`.
let spotifyGreen = Color(red: 0.11, green: 0.73, blue: 0.33)

// MARK: - Root

struct NotchRootView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared
    // The open player's height depends on what these have to show.
    @ObservedObject var lyrics = LyricsStore.shared
    @ObservedObject var devices = DeviceStore.shared
    @ObservedObject var web = SpotifyWeb.shared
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
                            // Nothing to see, but VoiceOver can still start the music.
                            Color.clear
                                .accessibilityElement()
                                .accessibilityLabel(model.peekKind.label(title: player.title))
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { NotchWindowController.shared.peekActivated(model.peekKind) }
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
        // A new song or panel resizes the notch in place, without a bounce.
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 1), value: size)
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
        // Text hugs the camera on both sides; art and indicator hold the ends.
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                if settings.showAlbumArt {
                    ArtworkView(size: model.artSize, radius: 5)
                        .matchedGeometryEffect(id: "artwork", in: hero)
                }
                Spacer(minLength: 0)
                wingText(.left)
            }
            .padding(.leading, model.edgeMargin)
            .padding(.trailing, NotchModel.gap)
            .frame(width: model.wingWidth)

            Color.clear.frame(width: model.notchWidth)

            HStack(spacing: 0) {
                wingText(.right)
                Spacer(minLength: 0)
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
            .padding(.leading, NotchModel.gap)
            .padding(.trailing, model.edgeMargin)
            .frame(width: model.wingWidth)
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
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the player")
        .accessibilityAction { NotchWindowController.shared.openForAccessibility() }
    }

    /// Artist on the chosen side and the title on the other; with the artist
    /// hidden, the title runs across both wings.
    @ViewBuilder private func wingText(_ wing: Wing) -> some View {
        let widths = model.textWidths
        let width = wing == .left ? widths.left : widths.right
        if !settings.showArtist {
            SplitTickerSegment(side: wing == .left ? .left : .right, text: titleText,
                               size: settings.notchText, weight: .semibold, color: model.colour,
                               segmentWidth: width, leftWidth: widths.left, start: tickerStart)
        } else if (wing == .left) == (settings.artistSide == .left) {
            MarqueeText(text: player.artist, size: settings.notchText, weight: .medium, color: model.colour,
                        width: width)
        } else {
            MarqueeText(text: titleText, size: settings.notchText, weight: .semibold, color: model.colour,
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
            .accessibilityLabel(kind.label(title: player.title))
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
        .foregroundStyle(kind == .resume ? .white : .secondaryOnBlack)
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
    static let inset: CGFloat = 20
    private static let topGap: CGFloat = 8
    private static let bottomInset: CGFloat = 16
    private static let artSize: CGFloat = 56
    private static let rowSpacing: CGFloat = 12
    private static let likeWidth: CGFloat = 24
    /// Everything except the progress section and a panel.
    static let fixedHeight = topGap + artSize + TransportControls.topPadding + TransportControls.height + bottomInset
    /// Exactly what's left of the row, so nothing overflows into the margins.
    private var textWidth: CGFloat {
        model.openWidth - 2 * Self.inset - Self.artSize - 2 * Self.rowSpacing - Self.likeWidth
    }

    /// With a panel open, a 36 pt header, a gap and the panel replace the art row.
    private static let compactArt: CGFloat = 36
    private static let panelGap: CGFloat = 12
    static func panelExtraHeight(_ panel: CGFloat?) -> CGFloat {
        panel.map { compactArt + panelGap + $0 - artSize } ?? 0
    }
    private var compactTextWidth: CGFloat {
        model.openWidth - 2 * Self.inset - Self.compactArt - 2 * Self.rowSpacing - Self.likeWidth
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.panel != .none {
                lyricsHeader
                Group {
                    if model.panel == .lyrics { LyricsPanel() } else { DevicesPanel() }
                }
                .padding(.top, Self.panelGap)
                .transition(.opacity)
            } else {
                artRow
            }

            WaveformScrubber()
                .padding(.top, WaveformScrubber.topPadding(timeAbove: settings.timeAbovePlayhead))

            TransportControls()
                .padding(.top, TransportControls.topPadding)
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, model.notchHeight + Self.topGap)
        .padding(.bottom, Self.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) { topStrip }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vizor player")
        .accessibilityAction(.escape) { NotchWindowController.shared.dismiss() }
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
                MarqueeText(text: player.title, size: settings.headerTitleText, weight: .semibold,
                            color: model.titleColour, width: compactTextWidth)
                MarqueeText(text: player.artist, size: settings.headerArtistText, weight: .medium,
                            color: model.artistColour, width: compactTextWidth)
            }
            .frame(width: compactTextWidth, alignment: .leading)
            .modifier(SongLabel(title: player.title, artist: player.artist))
            .padding(.leading, Self.rowSpacing)
            Spacer(minLength: Self.rowSpacing)
            LikeButton(edgeWidth: Self.likeWidth)
        }
        .frame(height: Self.compactArt)
    }

    // Art on the left inset, heart on the right; the flexible gap absorbs
    // any extra width so neither drifts off the inset.
    private var artRow: some View {
            HStack(alignment: .center, spacing: 0) {
                ArtworkView(size: Self.artSize, radius: 10)
                    .matchedGeometryEffect(id: "artwork", in: hero)
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: player.title, size: settings.titleText, weight: .semibold,
                                color: model.titleColour, width: textWidth)
                    MarqueeText(text: player.artist, size: settings.artistText, weight: .regular,
                                color: model.artistColour, width: textWidth)
                }
                .frame(width: textWidth, alignment: .leading)
                .modifier(SongLabel(title: player.title, artist: player.artist))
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
                      tint: model.showingLyrics ? model.colour : .secondaryOnBlack,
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
        return ControlButton(symbol: "hifispeaker" + (on ? ".fill" : ""), size: 12,
                             tint: on ? model.colour : .secondaryOnBlack,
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
        ControlButton(symbol: "gearshape.fill", size: 12, tint: .secondaryOnBlack,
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
        (model.openWidth - model.notchWidth) / 2 - Self.inset + ControlButton.glyphPad - 10
    }
}

/// The scrolling title and artist are pictures of text, so VoiceOver gets the
/// words from here. The player closes from here too, for anyone not using a pointer.
private struct SongLabel: ViewModifier {
    let title: String
    let artist: String

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(artist.isEmpty ? title : "\(title) by \(artist)")
            .accessibilityAddTraits(.isStaticText)
            .accessibilityAction(named: "Close player") { NotchWindowController.shared.dismiss() }
            .accessibilitySortPriority(1)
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
            tint: liked ? model.colour.opacity(usable ? 1 : 0.5) : (usable ? .secondaryOnBlack : .disabledOnBlack),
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

    static let topPadding: CGFloat = 8
    static let height: CGFloat = 40

    var body: some View {
        buttons.frame(height: Self.height)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "shuffle", size: 14,
                          tint: player.shuffle ? model.colour : .secondaryOnBlack, dot: player.shuffle,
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
                          tint: player.repeatMode == .off ? .secondaryOnBlack : model.colour,
                          dot: player.repeatMode != .off,
                          label: repeatLabel, state: repeatState, alignment: .trailing) {
                player.cycleRepeat()
            }
            .contentTransition(.symbolEffect(.replace))
        }
        // Outer icons sit exactly on the inset, in line with the progress bar.
        .padding(.horizontal, -ControlButton.glyphPad)
    }

    private var repeatState: String {
        switch player.repeatMode {
        case .off: return "Repeat is off"
        case .context: return "Repeating all"
        case .track: return "Repeating this song"
        }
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
                      tint: open ? .white : .secondaryOnBlack,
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
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: TransportControls.height, height: TransportControls.height)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .background(Circle().fill(hovering ? Color.white.opacity(0.2) : .trackOnBlack))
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
    /// A dot underneath: on, without relying on colour alone.
    var dot = false
    var label: String
    /// The current state, for VoiceOver, when the label only says what a click does.
    var state = ""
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
                .overlay(alignment: .bottom) {
                    Circle().fill(tint).frame(width: 3, height: 3)
                        .offset(y: 6).opacity(dot ? 1 : 0)
                }
                .padding(Self.glyphPad)
                .flattenedForRender()
                .background(Circle().fill(Color.hoverOnBlack.opacity(hovering ? 1 : 0)))
                .frame(width: box.width, height: box.height, alignment: alignment)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(state)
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
                Capsule().fill(Color.trackOnBlack)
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

enum TimeText {
    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Lyrics

/// Four large lines that follow the song: the line being sung in white, the one
/// before faded, the next ones a little brighter and smaller. Click a line to jump
/// to it. Lyrics without timing are shown as a plain list you can scroll.
struct LyricsPanel: View {
    @ObservedObject var store = LyricsStore.shared
    @ObservedObject var settings = VizorSettings.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 26 pt at the default 18 pt text.
    static var lineHeight: CGFloat { VizorSettings.shared.lyricsText + 8 }
    static let visibleLines = 4
    /// Every line but the one being sung.
    static let otherLineScale: CGFloat = 0.86
    static var fullHeight: CGFloat { lineHeight * CGFloat(visibleLines) }
    static let messageHeight: CGFloat = 28

    /// Messages take one row. Loading keeps the full height, since most songs
    /// have lyrics and the panel would otherwise open in two steps.
    static func height(for state: LyricsStore.State) -> CGFloat {
        switch state {
        case .unavailable, .failed: return messageHeight
        case .idle, .loading, .loaded: return fullHeight
        }
    }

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
                    .font(.system(size: TextSize.body, weight: .semibold))
                    .foregroundStyle(.white)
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
        .frame(height: Self.height(for: store.state), alignment: .topLeading)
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
                    .font(.system(size: settings.lyricsText, weight: .bold))
                    .foregroundStyle(isCurrent ? .white : (current.map { i < $0 } ?? false)
                                     ? .sungLyric(size: settings.lyricsText * Self.otherLineScale) : .nextLyric)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                    .scaleEffect(isCurrent ? 1 : Self.otherLineScale, anchor: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.lineHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { player.seek(to: lines[i].time) }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel(lines[i].text.isEmpty ? "Instrumental" : lines[i].text)
                    .accessibilityHint("Jumps to this line")
                    .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { player.seek(to: lines[i].time) }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: current)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lyrics")
    }

    private func plain(_ lines: [String]) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 4) {
                Text("These lyrics aren't time-synced")
                    .font(.system(size: TextSize.small, weight: .medium))
                    .foregroundStyle(Color.secondaryOnBlack)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: settings.plainLyricsText, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    private func status(spinner: Bool, _ text: String) -> some View {
        HStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small) }
            Text(text)
                .font(.system(size: TextSize.body))
                .foregroundStyle(Color.secondaryOnBlack)
        }
        .frame(height: Self.messageHeight)
    }
}

// MARK: - Waveform progress

/// Song progress, drawn as a waveform or a classic bar (Settings → Player).
/// Waveform: played lines run in a gradient from a deeper to a lighter shade of
/// the text colour; the lines around the playhead gently move while music plays,
/// each with its own soft glow that rises and falls with it. The elapsed time
/// can ride above the playhead in a small pill, or sit at the left; the time left
/// is at the right, on the same line.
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
    static let pillArea: CGFloat = 22
    /// Extra room around the waveform so its glow is never cut off.
    private static let glowRoom: CGFloat = 10

    static func topPadding(timeAbove: Bool) -> CGFloat { timeAbove ? 8 : 12 }

    static func trackHeight(_ style: VizorSettings.ProgressStyle) -> CGFloat {
        style == .waveform ? waveHeight : barHeight
    }

    /// Height of the whole progress section, so the player can size itself.
    static func sectionHeight(style: VizorSettings.ProgressStyle, timeAbove: Bool) -> CGFloat {
        topPadding(timeAbove: timeAbove) + (timeAbove ? pillArea : 0) + trackHeight(style)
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
            HStack(alignment: .bottom, spacing: 8) {
                if !timeAbove {
                    timeLabel(fraction * player.duration, longest: TimeText.format(player.duration),
                              alignment: .leading, height: trackHeight)
                }
                GeometryReader { geo in
                    let width = max(geo.size.width, 1)
                    let playX = width * fraction
                    ZStack(alignment: .topLeading) {
                        if timeAbove {
                            TimePill(text: TimeText.format(fraction * player.duration))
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
                timeLabel(max(0, player.duration - fraction * player.duration), prefix: "-",
                          longest: "-" + TimeText.format(player.duration),
                          alignment: .trailing, height: trackHeight)
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(TimeText.format(player.position())) of \(TimeText.format(player.duration))")
        .accessibilityAdjustableAction { direction in
            let step: Double = direction == .increment ? 10 : -10
            player.seek(to: min(max(player.position() + step, 0), player.duration))
        }
    }

    /// As wide as the longest time it will show, so the track never shifts.
    private func timeLabel(_ seconds: Double, prefix: String = "", longest: String,
                           alignment: Alignment, height: CGFloat) -> some View {
        Text(longest).hidden()
            .overlay(alignment: alignment) { Text(prefix + TimeText.format(seconds)).fixedSize() }
            .font(.system(size: TextSize.time, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.secondaryOnBlack)
            .frame(height: height)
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
                Capsule().fill(Color.trackOnBlack)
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

    static let width: CGFloat = 38
    static let pillHeight: CGFloat = 16
    static let pointHeight: CGFloat = 4
    static var totalHeight: CGFloat { pillHeight + pointHeight }

    var body: some View {
        Text(text)
            .font(.system(size: TextSize.time, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: Self.width, height: Self.pillHeight)
            .padding(.bottom, Self.pointHeight)
            .background(PillWithPoint(pillHeight: Self.pillHeight).fill(Color.trackOnBlack))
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
                Color.trackOnBlack
                Image(systemName: "music.note")
                    .foregroundStyle(Color.secondaryOnBlack)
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
        let nsWeight = nsWeight(weight)
        let key = "\(size)|\(nsWeight.rawValue)|\(text)" as NSString
        if let known = widths.object(forKey: key) { return CGFloat(known.doubleValue) }
        let font = NSFont.systemFont(ofSize: size, weight: nsWeight)
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        widths.setObject(NSNumber(value: Double(width)), forKey: key)
        return width
    }

    /// The notch's size depends on its text and is checked on every mouse move,
    /// so widths are remembered instead of measured each time.
    private static let widths: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 200
        return cache
    }()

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
