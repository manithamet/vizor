//
//  MarqueeLayer.swift
//  Vizor
//
//  Scrolling text that costs almost nothing while it moves. The text is drawn
//  once into an image (two or three copies, a gap apart) and Core Animation
//  slides it: macOS animates it in its own render process, so Vizor doesn't
//  redraw the notch 60 times a second. The motion matches the old ticker:
//  hold still for `pause`, scroll one text-plus-gap length at `speed`, repeat.
//

import AppKit
import QuartzCore
import SwiftUI

struct LayerMarquee: NSViewRepresentable {
    let text: String
    var size: CGFloat
    var weight: NSFont.Weight
    var colour: NSColor
    var width: CGFloat
    var speed: Double
    var pause: Double
    var gap: CGFloat
    /// When the loop started; views sharing it stay in step (the split title).
    var start: Date
    /// Scrolls at 30 frames a second instead of the display's full rate. That took
    /// WindowServer's share from about 33% of a core to 10% on a 120 Hz display.
    var savesBattery = false
    /// Shows the stretch of the line this far in (the right half of a split title).
    var windowOffset: CGFloat = 0
    /// Scroll once the text is wider than this; nil means the view's own width.
    /// The halves of a split title share one value so they always scroll together.
    var scrollsBeyond: CGFloat?
    var copies = 2
    /// How much of each edge fades out while scrolling, as a fraction of the width (0 = sharp).
    var leadingFade = 0.06
    var trailingFade = 0.1

    static func lineHeight(size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return ceil(font.ascender - font.descender + font.leading)
    }

    func makeNSView(context: Context) -> MarqueeLayerView { MarqueeLayerView() }

    func updateNSView(_ view: MarqueeLayerView, context: Context) {
        view.configure(self)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarqueeLayerView, context: Context) -> CGSize? {
        CGSize(width: width, height: Self.lineHeight(size: size, weight: weight))
    }
}

final class MarqueeLayerView: NSView {
    private let strip = CALayer()
    private let fade = CAGradientLayer()
    private var current: LayerMarquee?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        strip.anchorPoint = .zero
        strip.contentsGravity = .topLeft
        layer?.addSublayer(strip)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the notch

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        // Also called when the view joins a window; only a new density needs a redraw.
        if let current {
            if scale != strip.contentsScale { redraw(current) }
            restartMotion(current)
        }
    }

    override func layout() {
        super.layout()
        fade.frame = bounds
    }

    func configure(_ m: LayerMarquee) {
        let old = current
        current = m
        let looksChanged = old == nil || old!.text != m.text || old!.size != m.size || old!.weight != m.weight
            || old!.colour != m.colour || old!.copies != m.copies || old!.gap != m.gap
            || overflows(old!) != overflows(m)
        if looksChanged { redraw(m) }
        let motionChanged = looksChanged || old!.start != m.start || old!.speed != m.speed
            || old!.pause != m.pause || old!.windowOffset != m.windowOffset || old!.width != m.width
            || old!.savesBattery != m.savesBattery
        if motionChanged { restartMotion(m) }
        updateFade(m)
    }

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func textWidth(_ m: LayerMarquee) -> CGFloat {
        MarqueeText.measure(m.text, size: m.size, nsWeight: m.weight)
    }

    private func overflows(_ m: LayerMarquee) -> Bool { textWidth(m) > (m.scrollsBeyond ?? m.width) }

    /// Draws the copies of the text once, at the screen's pixel density.
    private func redraw(_ m: LayerMarquee) {
        let font = NSFont.systemFont(ofSize: m.size, weight: m.weight)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: m.colour]
        let w = textWidth(m)
        let count = overflows(m) ? m.copies : 1
        let height = LayerMarquee.lineHeight(size: m.size, weight: m.weight)
        let size = CGSize(width: CGFloat(count) * w + CGFloat(count - 1) * m.gap, height: height)
        let image = NSImage(size: size, flipped: true) { _ in
            for i in 0..<count {
                (m.text as NSString).draw(at: CGPoint(x: CGFloat(i) * (w + m.gap), y: 0), withAttributes: attributes)
            }
            return true
        }
        let scale = self.scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.contentsScale = scale
        strip.contents = image.layerContents(forContentsScale: scale)
        strip.frame = CGRect(origin: .zero, size: size)
        CATransaction.commit()
    }

    private func restartMotion(_ m: LayerMarquee) {
        strip.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let w = textWidth(m)
        guard overflows(m), m.speed > 0 else {
            strip.position = .zero
            return
        }
        let from = -m.windowOffset
        let to = from - (w + m.gap)
        strip.position = CGPoint(x: from, y: 0)
        let scroll = Double(w + m.gap) / m.speed
        let cycle = scroll + m.pause
        let move = CAKeyframeAnimation(keyPath: "position.x")
        move.values = [from, from, to]
        move.keyTimes = [0, NSNumber(value: m.pause / cycle), 1]
        move.calculationMode = .linear
        move.duration = cycle
        move.repeatCount = .infinity
        // Pick up the loop where it is now, so views sharing `start` stay in step.
        let elapsed = max(0, Date().timeIntervalSince(m.start))
        move.beginTime = strip.convertTime(CACurrentMediaTime(), from: nil) - elapsed
        move.isRemovedOnCompletion = false
        if m.savesBattery { move.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30) }
        strip.add(move, forKey: "marquee")
    }

    /// Fades the edges the text scrolls through; inner edges (at the camera) stay sharp.
    private func updateFade(_ m: LayerMarquee) {
        guard overflows(m), m.leadingFade > 0 || m.trailingFade > 0 else {
            layer?.mask = nil
            return
        }
        fade.colors = [m.leadingFade > 0 ? NSColor.clear.cgColor : NSColor.black.cgColor,
                       NSColor.black.cgColor, NSColor.black.cgColor,
                       m.trailingFade > 0 ? NSColor.clear.cgColor : NSColor.black.cgColor]
        fade.locations = [0, NSNumber(value: m.leadingFade), NSNumber(value: 1 - m.trailingFade), 1]
        fade.frame = bounds
        layer?.mask = fade
    }
}
