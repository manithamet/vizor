//  WaveformLayer.swift
//  The waveform progress bar and the time above its playhead, drawn with one small
//  layer per line. Only the few lines around the playhead move, so only those change
//  from frame to frame, and the rest of the player isn't laid out again each time.

import AppKit
import SwiftUI

struct WaveformView: NSViewRepresentable {
    struct Look: Equatable {
        var from: NSColor
        var to: NSColor
        var seed: Double
        var glow: Bool
        var active: Bool
    }

    let look: Look
    /// Where the playhead is, from 0 to 1.
    let fraction: Double
    /// Whether the lines move.
    let animating: Bool
    /// Whether the playhead follows the song by itself, between updates.
    let following: Bool
    /// Room above the waveform for the time; none when it isn't shown there.
    let pillArea: CGFloat

    func makeNSView(context: Context) -> WaveformLayerView { WaveformLayerView() }

    func updateNSView(_ view: WaveformLayerView, context: Context) {
        view.configure(look: look, fraction: fraction, animating: animating, following: following, pillArea: pillArea)
    }
}

final class WaveformLayerView: NSView {
    private static let reach = 4   // lines that move on each side of the playhead
    private static let framesPerSecond = 24.0

    /// Holds the lines. Were they directly in the view's own layer, resizing one
    /// would make the whole window lay out again.
    private let content = CALayer()
    private let glow = CALayer()
    private let lines: [CALayer]
    private var look: WaveformView.Look?
    private var fraction = 0.0
    private var animating = false
    private var following = false
    private var pillArea: CGFloat = 0
    private var pill: NSHostingView<TimePill>?
    private var timer: Timer?
    /// What the lines were last drawn for; while it's the same only the moving ones change.
    private var drawn: (look: WaveformView.Look, size: CGSize, playIndex: Int, played: Int)?

    override init(frame: NSRect) {
        lines = (0..<WaveformScrubber.lineCount).map { _ in CALayer() }
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(content)
        content.addSublayer(glow)
        for line in lines {
            line.cornerRadius = WaveformScrubber.lineWidth / 2
            content.addSublayer(line)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    // The whole bar is already described to VoiceOver as one control.
    override func accessibilityChildren() -> [Any]? { [] }

    override func layout() {
        super.layout()
        draw()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        schedule()
    }

    func configure(look: WaveformView.Look, fraction: Double, animating: Bool, following: Bool, pillArea: CGFloat) {
        self.look = look
        self.fraction = fraction
        self.following = following
        self.pillArea = pillArea
        if animating != self.animating {
            self.animating = animating
            schedule()
        }
        draw()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard animating, window != nil else { return }
        let timer = Timer(timeInterval: 1 / Self.framesPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw() }
        }
        timer.tolerance = 0.008
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The time, kept over the playhead but inside the bar's ends.
    private func placePill(_ text: String) {
        guard pillArea > 0 else {
            pill?.removeFromSuperview()
            pill = nil
            return
        }
        if let pill {
            if pill.rootView.text != text { pill.rootView = TimePill(text: text) }
        } else {
            let pill = NSHostingView(rootView: TimePill(text: text))
            pill.sizingOptions = []
            addSubview(pill)
            self.pill = pill
        }
        let x = min(max(bounds.width * fraction - TimePill.width / 2, 0), bounds.width - TimePill.width)
        let frame = CGRect(x: x, y: 0, width: TimePill.width, height: TimePill.totalHeight)
        // It creeps a couple of points a second; smaller steps than this don't show.
        if let pill, abs(pill.frame.minX - x) >= 0.25 || pill.frame.size != frame.size { pill.frame = frame }
    }

    private func draw() {
        guard let look, bounds.width > 1 else { return }
        let player = SpotifyPlayer.shared
        if following { fraction = min(player.position() / max(player.duration, 1), 1) }
        placePill(TimeText.format(fraction * player.duration))
        let n = lines.count, width = bounds.width, height = bounds.height - pillArea
        let lineWidth = WaveformScrubber.lineWidth
        let step = (width - lineWidth) / CGFloat(n - 1)
        let playX = width * fraction
        let playIndex = Int(fraction * Double(n - 1))
        let played = max(0, min(n, Int(((playX - lineWidth / 2) / step).rounded(.down)) + 1))
        let time = Date.timeIntervalSinceReferenceDate

        let changed = drawn.map {
            $0.look != look || $0.size != bounds.size || $0.playIndex != playIndex || $0.played != played
        } ?? true
        drawn = (look, bounds.size, playIndex, played)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let near = max(0, playIndex - Self.reach)...min(n - 1, playIndex + Self.reach)
        var glowing: [(rect: CGRect, strength: Double)] = []
        for i in changed ? 0...(n - 1) : near {
            let d = Double(i)
            // A waveform-like envelope: a slow swell, mid-frequency detail and fine
            // texture. Each song gets its own stable shape from its seed.
            var level = 0.45 * abs(sin(d * 0.19 + look.seed))
                + 0.35 * abs(sin(d * 1.31 + look.seed * 1.7))
                + 0.25 * abs(sin(d * 2.73 + look.seed * 0.3))
            let closeness = 1 - Double(abs(i - playIndex)) / Double(Self.reach + 1)
            if near.contains(i) {
                level += 0.3 * closeness
                if animating { level += 0.18 * closeness * sin(time * 6 + d * 0.9) }
            }
            let h = max(2.5, min(height, 2.5 + (height - 2.5) * CGFloat(min(level, 1))))
            let rect = CGRect(x: CGFloat(i) * step, y: pillArea + (height - h) / 2, width: lineWidth, height: h)
            lines[i].frame = rect

            if look.glow, near.contains(i) {
                glowing.append((rect.insetBy(dx: -1.5, dy: -1.5), closeness * (i < played ? 0.85 : 0.35)))
            }
            if changed {
                let t = playIndex > 0 ? min(CGFloat(i) / CGFloat(playIndex), 1) : 1
                lines[i].backgroundColor = i < played
                    ? (look.from.blended(withFraction: t, of: look.to) ?? look.to).cgColor
                    : CGColor(gray: 1, alpha: look.active ? 0.25 : 0.15)
            }
        }
        drawGlow(glowing, colour: look.to)
    }

    /// Each line near the playhead gets its own soft glow, the same height as the
    /// line, so the glow rises and falls exactly as the line moves.
    private func drawGlow(_ shapes: [(rect: CGRect, strength: Double)], colour: NSColor) {
        let blur: CGFloat = 3.5, room: CGFloat = 11
        guard let first = shapes.first, let last = shapes.last else {
            glow.contents = nil
            return
        }
        let scale: CGFloat = 1   // a blur looks the same without the extra pixels, for a quarter of the work
        let area = CGRect(x: first.rect.minX - room, y: pillArea - room,
                          width: last.rect.maxX - first.rect.minX + 2 * room,
                          height: bounds.height - pillArea + 2 * room)
        guard let ctx = CGContext(data: nil, width: Int((area.width * scale).rounded(.up)),
                                  height: Int((area.height * scale).rounded(.up)),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        // Only the shadow of the lines lands in the picture; they're drawn beside it.
        // Shadows ignore the context's scale, so they're given in pixels.
        let aside = area.width + 2 * room
        ctx.setShadow(offset: CGSize(width: aside * scale, height: 0), blur: 2 * blur * scale, color: colour.cgColor)
        ctx.scaleBy(x: scale, y: scale)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        for shape in shapes {
            ctx.setFillColor(CGColor(gray: 1, alpha: shape.strength))
            ctx.addPath(CGPath(roundedRect: shape.rect.offsetBy(dx: -area.minX - aside, dy: -area.minY),
                               cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
            ctx.fillPath()
        }
        ctx.endTransparencyLayer()
        glow.contentsScale = scale
        glow.frame = CGRect(origin: area.origin, size: CGSize(width: CGFloat(ctx.width) / scale,
                                                              height: CGFloat(ctx.height) / scale))
        glow.contents = ctx.makeImage()
    }
}
