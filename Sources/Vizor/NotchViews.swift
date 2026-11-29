//
//  NotchViews.swift
//  Vizor
//

import SwiftUI

/// Geometry and open/closed state shared by the window controller and the views.
@MainActor
final class NotchModel: ObservableObject {
    static let shared = NotchModel()

    @Published var isOpen = false
    @Published var notchWidth: CGFloat = 200
    @Published var notchHeight: CGFloat = 32

    static let openWidth: CGFloat = 440
    static let openContentHeight: CGFloat = 150
    /// Inward curve where the shape meets the top of the screen.
    static let closedTopRadius: CGFloat = 6
    static let openTopRadius: CGFloat = 10

    private var settings: VizorSettings { .shared }
    private var player: SpotifyPlayer { .shared }

    var marqueeWidth: CGFloat { CGFloat(settings.marqueeWidth) }
    var artSize: CGFloat { max(notchHeight - 10, 14) }
    var leftWingWidth: CGFloat { (settings.showAlbumArt ? artSize + 8 : 0) + marqueeWidth + 16 }
    var rightWingWidth: CGFloat { (settings.showVisualizer ? artSize + 4 : 0) + marqueeWidth + 16 }
    /// Both wings get the wider width so the notch stays centred.
    var wingWidth: CGFloat { max(leftWingWidth, rightWingWidth) }
    var closedSize: CGSize {
        CGSize(width: notchWidth + 2 * wingWidth + 2 * Self.closedTopRadius, height: notchHeight)
    }
    var openSize: CGSize {
        CGSize(width: max(Self.openWidth, closedSize.width) + 2 * Self.openTopRadius,
               height: notchHeight + Self.openContentHeight)
    }

    /// Whether the closed notch content should be shown at all.
    var showsClosedNotch: Bool {
        player.hasTrack && (!settings.hideWhenPaused || player.isPlaying)
    }

    /// Accent used for artist text, progress and visualizer.
    var accent: Color { settings.useAlbumColour ? player.accent : .white }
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
        let t = min(topRadius, rect.width / 4, rect.height / 2)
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

struct NotchRootView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        let size = model.isOpen ? model.openSize : model.closedSize
        let topRadius = model.isOpen ? NotchModel.openTopRadius : NotchModel.closedTopRadius
        VStack(spacing: 0) {
            if model.showsClosedNotch || model.isOpen {
                ZStack(alignment: .top) {
                    NotchShape(topRadius: topRadius, bottomRadius: model.isOpen ? 26 : 10)
                        .fill(.black)

                    Group {
                        if model.isOpen {
                            OpenPlayerView()
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                        } else {
                            ClosedView()
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, topRadius)
                }
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(model.isOpen ? 0.45 : 0), radius: 12, y: 4)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.isOpen)
        .animation(.easeInOut(duration: 0.25), value: model.showsClosedNotch)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Closed

struct ClosedView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if settings.showAlbumArt {
                    ArtworkView(size: model.artSize, radius: 4)
                }
                MarqueeText(text: player.title, size: 11, weight: .semibold, color: .white,
                            width: model.marqueeWidth)
            }
            .padding(.leading, 8)
            .frame(width: model.wingWidth, alignment: .leading)

            Color.clear.frame(width: model.notchWidth)

            HStack(spacing: 8) {
                MarqueeText(text: player.artist, size: 11, weight: .medium,
                            color: settings.useAlbumColour ? model.accent.opacity(0.9) : .white.opacity(0.7),
                            width: model.marqueeWidth)
                if settings.showVisualizer {
                    VisualizerView(playing: player.isPlaying, color: model.accent)
                        .frame(width: model.artSize - 4, height: model.artSize - 8)
                }
            }
            .padding(.trailing, 8)
            .frame(width: model.wingWidth, alignment: .trailing)
        }
        .frame(height: model.notchHeight)
    }
}

// MARK: - Open

struct OpenPlayerView: View {
    @ObservedObject var model = NotchModel.shared
    @ObservedObject var player = SpotifyPlayer.shared
    @ObservedObject var web = SpotifyWeb.shared
    @ObservedObject var settings = VizorSettings.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                ArtworkView(size: 72, radius: 10)
                VStack(alignment: .leading, spacing: 3) {
                    MarqueeText(text: player.title, size: 15, weight: .semibold, color: .white, width: 280)
                    MarqueeText(text: player.artist, size: 13, weight: .regular, color: .gray, width: 280)
                    ProgressBar()
                        .padding(.top, 6)
                }
                Spacer(minLength: 0)
            }
            controls
        }
        .padding(.horizontal, 22)
        .padding(.top, model.notchHeight + 6)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) {
            // Sits in the menu-bar strip to the right of the camera notch.
            ControlButton(symbol: "gearshape.fill", size: 12, tint: .gray, help: "Vizor Settings",
                          box: CGSize(width: 28, height: min(model.notchHeight, 28))) {
                SettingsWindowController.shared.show()
            }
            .frame(height: model.notchHeight)
            .padding(.trailing, 16)
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "shuffle", tint: player.shuffle ? spotifyGreen : .gray, help: "Shuffle") {
                player.toggleShuffle()
            }
            Spacer()
            ControlButton(symbol: "backward.fill", size: 17, help: "Previous") { player.previous() }
            Spacer()
            ControlButton(symbol: player.isPlaying ? "pause.fill" : "play.fill", size: 24,
                          help: player.isPlaying ? "Pause" : "Play") { player.playPause() }
            Spacer()
            ControlButton(symbol: "forward.fill", size: 17, help: "Next") { player.next() }
            Spacer()
            ControlButton(symbol: player.repeatMode == .track ? "repeat.1" : "repeat",
                          tint: player.repeatMode == .off ? .gray : spotifyGreen,
                          help: repeatHelp) { player.cycleRepeat() }
            Spacer()
            ControlButton(symbol: player.isLiked == true ? "heart.fill" : "heart",
                          tint: player.isLiked == true ? spotifyGreen : (web.isConnected ? .white : .gray.opacity(0.6)),
                          help: web.isConnected ? "Add to Liked Songs" : "Connect Spotify to like songs") {
                if !player.toggleLike() { SetupWindowController.shared.show() }
            }
        }
        .padding(.horizontal, 8)
    }

    private var repeatHelp: String {
        switch player.repeatMode {
        case .off: return "Repeat"
        case .context: return web.isConnected ? "Repeat one" : "Repeat (connect Spotify for repeat one)"
        case .track: return "Repeat off"
        }
    }
}

struct ControlButton: View {
    let symbol: String
    var size: CGFloat = 15
    var tint: Color = .white
    var help: String = ""
    var box = CGSize(width: 36, height: 32)
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: box.width, height: box.height)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct ProgressBar: View {
    @ObservedObject var player = SpotifyPlayer.shared
    @State private var dragFraction: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(player.duration, 1)
            let fraction = dragFraction ?? min(player.position(at: context.date) / duration, 1)
            VStack(spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(NotchModel.shared.accent).frame(width: geo.size.width * fraction)
                    }
                    .frame(height: dragFraction == nil ? 4 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / geo.size.width, 0), 1) }
                        .onEnded { _ in
                            if let f = dragFraction { player.seek(to: f * player.duration) }
                            dragFraction = nil
                        })
                }
                .frame(height: 10)
                HStack {
                    Text(Self.format(fraction * player.duration))
                    Spacer()
                    Text(Self.format(player.duration))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.gray)
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Pieces

struct ArtworkView: View {
    @ObservedObject var player = SpotifyPlayer.shared
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let art = player.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").foregroundStyle(.gray)
                        .font(.system(size: size * 0.45))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct VisualizerView: View {
    let playing: Bool
    let color: Color
    private let bars = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                HStack(alignment: .center, spacing: 2) {
                    ForEach(0..<bars, id: \.self) { i in
                        let level = playing ? 0.3 + 0.7 * abs(sin(t * (3.1 + Double(i) * 1.3) + Double(i) * 1.7)) : 0.2
                        Capsule()
                            .fill(color)
                            .frame(height: max(2, geo.size.height * level))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.15), value: level(t))
            }
        }
    }

    private func level(_ t: Double) -> Int { Int(t * 12) }
}

/// Text that scrolls left in a loop when it doesn't fit, like a terminal ticker.
struct MarqueeText: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight
    var color: Color
    var width: CGFloat
    var speed: Double = VizorSettings.shared.scrollSpeed.pointsPerSecond
    var pause: Double = 1.6     // seconds at the start of each loop
    private let gap: CGFloat = 28

    @State private var start = Date()

    private var textWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: Self.nsWeight(weight))
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    var body: some View {
        let overflow = textWidth > width
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !overflow)) { context in
            let cycle = Double(textWidth + gap) / speed + pause
            let t = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: cycle)
            let offset = overflow ? -CGFloat(max(0, t - pause) * speed) : 0
            HStack(spacing: gap) {
                label
                if overflow { label }
            }
            .offset(x: offset)
            .frame(width: width, alignment: .leading)
        }
        .frame(width: width, alignment: .leading)
        .clipped()
        .mask(
            LinearGradient(stops: [
                .init(color: overflow ? .clear : .black, location: 0),
                .init(color: .black, location: overflow ? 0.06 : 0),
                .init(color: .black, location: overflow ? 0.9 : 1),
                .init(color: overflow ? .clear : .black, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        )
        .onChange(of: text) { start = Date() }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private static func nsWeight(_ w: Font.Weight) -> NSFont.Weight {
        switch w {
        case .bold: return .bold
        case .semibold: return .semibold
        case .medium: return .medium
        case .light: return .light
        default: return .regular
        }
    }
}
