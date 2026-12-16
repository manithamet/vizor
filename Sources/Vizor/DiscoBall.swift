//
//  DiscoBall.swift
//  Vizor
//
//  The closed notch's song indicator: a small mirrored disco ball that turns
//  while music plays, with a ring around it that fills as the song goes on.
//  It replaces the old visualizer, which only pretended to follow the music.
//
//  How it's drawn (a 2D stand-in for a physical render):
//  - A matte charcoal core (#0D0D0F) under flat, square mirror tiles with
//    thin gaps. Each tile is one flat colour: no shading across facets.
//  - Every tile is tilted by a small random amount, so neighbours catch the
//    light independently instead of forming a perfect mathematical sphere.
//  - Each tile shows what a silvered mirror (#E8ECEF) would reflect from a
//    fixed room. The room's lights stay put while the ball turns, so bright
//    patches hold their place and tiles flicker through them, like a real
//    ball. The room is the style: Album (a bright studio washed mostly in
//    the album colour, with a few other colours here and there), Club
//    (coloured stage lights) or Studio (one champagne key light and a slate
//    rim light).
//  - Only tiles that catch the key light almost exactly get a small glint.
//  - The ball has weight: it eases up to 3.5 turns a minute when music starts
//    and coasts to a stop when it pauses. Paused, the room dims and the glints
//    go. With Reduce Motion on it never turns.
//  Mocked up in Penpot ("vizor logo" file, "Disco ball" page).
//

import SwiftUI

/// The ball in the closed notch. It draws itself with Core Graphics into its
/// own layer, ticked by a light timer, so animating it never makes SwiftUI lay
/// out the notch again (a SwiftUI canvas here cost several percent of a CPU core).
struct DiscoBallIndicator: NSViewRepresentable {
    var showRing: Bool
    var colour: Color
    var style: DiscoBall.Style = .album
    /// Off: the ball holds still and only redraws once a second for the ring.
    var spins = true
    var playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> DiscoBallView { DiscoBallView() }

    func updateNSView(_ view: DiscoBallView, context: Context) {
        view.configure(showRing: showRing, colour: NSColor(colour).usingColorSpace(.sRGB)?.cgColor ?? .white,
                       accent: colour, style: style, spins: spins && !reduceMotion, playing: playing)
    }
}

@MainActor
final class DiscoBallView: NSView {
    private let ballLayer = BallLayer()
    private var timer: Timer?
    private let spin = DiscoBall.Spin()
    private var spins = true
    private var playing = false
    private var coastUntil = Date.distantPast

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        ballLayer.needsDisplayOnBoundsChange = true
        ballLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer?.addSublayer(ballLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the notch

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ballLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        ballLayer.contentsScale = window?.backingScaleFactor ?? 2
        ballLayer.setNeedsDisplay()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { timer?.invalidate(); timer = nil } else { schedule() }
    }

    func configure(showRing: Bool, colour: CGColor, accent: Color, style: DiscoBall.Style,
                   spins: Bool, playing: Bool) {
        if self.playing && !playing { coastUntil = Date().addingTimeInterval(DiscoBall.Spin.settleSeconds) }
        self.spins = spins
        self.playing = playing
        ballLayer.showRing = showRing
        ballLayer.ringColour = colour
        ballLayer.accent = accent
        ballLayer.ballStyle = style
        ballLayer.lit = playing
        tick()
        schedule()
    }

    /// 15 frames a second while turning or coasting; otherwise once a second
    /// while playing (the ring), and not at all when paused and still.
    private func schedule() {
        let turning = spins && (playing || Date() < coastUntil)
        let interval: TimeInterval? = turning ? 1.0 / 15 : (playing ? 1 : nil)
        if let current = timer, current.isValid, current.timeInterval == interval { return }
        timer?.invalidate()
        timer = nil
        guard let interval, window != nil else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let player = SpotifyPlayer.shared
        let now = CACurrentMediaTime()
        ballLayer.angle = spins ? spin.advance(to: now, playing: playing) : 0.35
        ballLayer.progress = player.position() / max(player.duration, 1)
        ballLayer.setNeedsDisplay()
        if spins && !playing && Date() >= coastUntil { schedule() }
    }
}

private final class BallLayer: CALayer {
    var showRing = true
    var ringColour: CGColor = .white
    var accent: Color = .white
    var ballStyle: DiscoBall.Style = .album
    var lit = false
    var angle = 0.35
    var progress = 0.0

    override func draw(in ctx: CGContext) {
        // Draw with the origin at the top left, like the rest of the notch.
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        let size = bounds.size
        let ringWidth: CGFloat = showRing ? max(1.25, size.width * 0.06) : 0
        let ringGap: CGFloat = showRing ? ringWidth * 0.7 : 0
        let radius = size.width / 2 - ringWidth - ringGap
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        // The whole ball dims a little when paused.
        ctx.setAlpha(lit ? 1 : 0.8)
        DiscoBall.draw(ctx, centre: centre, radius: radius, phase: angle, accent: accent, style: ballStyle, lit: lit)
        if showRing {
            DiscoBall.drawRing(ctx, centre: centre, radius: radius + ringGap + ringWidth / 2,
                               width: ringWidth, progress: progress, colour: ringColour, dim: !lit)
        }
    }
}

/// Just the ring: for people who want progress without the ball.
struct ProgressRingIndicator: View {
    var colour: Color
    @ObservedObject var player = SpotifyPlayer.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !player.isPlaying)) { context in
            let progress = player.position(at: context.date) / max(player.duration, 1)
            Canvas { ctx, size in
                let width = max(2, size.width * 0.12)
                ctx.withCGContext { cg in
                    DiscoBall.drawRing(cg, centre: CGPoint(x: size.width / 2, y: size.height / 2),
                                       radius: size.width / 2 - width / 2 - 1, width: width,
                                       progress: progress, colour: NSColor(colour).cgColor, dim: !player.isPlaying)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

enum DiscoBall {
    /// The room the ball reflects (Settings → Appearance → Ball style).
    enum Style: String, CaseIterable, Identifiable {
        /// A bright studio washed mostly in the album colour, with white
        /// sparkles and a few other colours here and there.
        case album
        /// Coloured stage lights and white spots, like a ball in a club.
        case club
        /// A quiet studio: one champagne key light, a slate rim light, no colour.
        case studio
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// Heavy, damped rotation: speeds up and slows down over about a second
    /// and a half instead of starting and stopping dead.
    final class Spin {
        /// 3.5 turns a minute, in radians per second.
        static let speed = 3.5 * 2 * Double.pi / 60
        /// Time constant of the ease, in seconds.
        static let ease = 0.7
        static let settleSeconds = 4.0

        private var angle = 0.35
        private var velocity = 0.0
        private var last: Double?

        func advance(to now: Double, playing: Bool) -> Double {
            defer { last = now }
            guard let last else { return angle }
            let dt = min(max(now - last, 0), 0.25)
            let target = playing ? Self.speed : 0
            velocity += (target - velocity) * (1 - exp(-dt / Self.ease))
            if !playing && velocity < 0.0005 { velocity = 0 }
            angle = (angle + velocity * dt).truncatingRemainder(dividingBy: 2 * .pi)
            return angle
        }
    }

    // MARK: - Colour helpers

    struct RGB {
        var r, g, b: Double
        static let black = RGB(r: 0, g: 0, b: 0)
        static func + (a: RGB, b: RGB) -> RGB { RGB(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b) }
        static func * (a: RGB, k: Double) -> RGB { RGB(r: a.r * k, g: a.g * k, b: a.b * k) }
        static func * (a: RGB, b: RGB) -> RGB { RGB(r: a.r * b.r, g: a.g * b.g, b: a.b * b.b) }
        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
        init(hex: UInt32) {
            self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255,
                      b: Double(hex & 0xFF) / 255)
        }
        init(hue: Double, saturation: Double, brightness: Double) {
            let h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
            let ns = NSColor(hue: h, saturation: saturation, brightness: brightness, alpha: 1)
            self.init(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent)
        }
        /// Soft tone mapping, so bright lights roll off instead of clipping flat.
        var mapped: CGColor {
            func m(_ v: Double) -> CGFloat { CGFloat(1 - exp(-max(v, 0) * 1.9)) }
            return CGColor(srgbRed: m(r), green: m(g), blue: m(b), alpha: 1)
        }
    }

    typealias Vec = (x: Double, y: Double, z: Double)

    private static func norm(_ v: Vec) -> Vec {
        let m = (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
        return (v.x / m, v.y / m, v.z / m)
    }
    private static func dot(_ a: Vec, _ b: Vec) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    /// A direction from angles in degrees: azimuth around (0 = towards the
    /// viewer, negative = left) and elevation (positive = up).
    private static func dir(az: Double, el: Double) -> Vec {
        let a = az * .pi / 180, e = el * .pi / 180
        return (cos(e) * sin(a), sin(e), cos(e) * cos(a))
    }
    private static func hash(_ a: Double, _ b: Double) -> Double {
        let s = sin(a * 127.1 + b * 311.7) * 43758.5453
        return s - floor(s)
    }

    // MARK: - The room

    /// A light in the room as a mirror sees it: a patch of the sky with a
    /// colour, a brightness, an angular size and how hard its edge is.
    private struct Light {
        var direction: Vec
        var colour: RGB
        var intensity: Double
        var size: Double         // radius, degrees
        var softness: Double     // 0 = crisp softbox edge, 1 = soft wash
        /// Beyond this (as a cosine) the light can't reach a tile: skip it cheaply.
        let reach: Double

        init(direction: Vec, colour: RGB, intensity: Double, size: Double, softness: Double) {
            self.direction = direction; self.colour = colour; self.intensity = intensity
            self.size = size; self.softness = softness
            reach = cos(min(size * 1.6, 180) * .pi / 180)
        }
    }

    private struct Room {
        var lights: [Light]
        /// The dark walls: a faint gradient, lighter overhead.
        var ambient: (below: RGB, above: RGB)
        /// The key light, for glints.
        var key: Vec
        var rim: (direction: Vec, colour: RGB, intensity: Double)?
        var jitterDegrees: Double
        var glintOpacity: Double
        /// How uneven the walls are: 0 = flat, 1 = strong light and dark areas.
        var wallContrast: Double

        func reflect(_ r: Vec) -> RGB {
            let up = (r.y + 1) / 2
            // Uneven walls, beams and windows: slow bumps of light and dark.
            let wall = 0.5 + 0.5 * sin(r.x * 3.1 + 1.7) * sin(r.y * 2.6 + 0.4) * sin(r.z * 3.4 + 2.2)
                + 0.25 * sin(r.x * 7.3 - r.z * 5.1 + 0.9)
            var c = (ambient.below * (1 - up) + ambient.above * up) * (1 - wallContrast + wallContrast * 1.6 * wall)
            for l in lights where l.intensity > 0 {
                let cosAngle = DiscoBall.dot(r, l.direction)
                guard cosAngle > l.reach else { continue }
                let angle = acos(min(max(cosAngle, -1), 1)) * 180 / .pi
                guard angle < l.size * 1.6 else { continue }
                // Crisp edge for softboxes, a gentle falloff for washes.
                let edge = max(0.04, l.softness) * l.size
                let t = min(max((l.size - angle) / edge + 0.5, 0), 1)
                let falloff = t * t * (3 - 2 * t)
                c = c + l.colour * (l.intensity * falloff)
            }
            return c
        }
    }

    private static let keyColour = RGB(hex: 0xFFE8C8)   // warm tungsten / champagne
    private static let rimColour = RGB(hex: 0xA9C4E0)   // cool slate
    private static let mirror = RGB(hex: 0xE8ECEF)      // silvered glass
    private static let core = CGColor(srgbRed: 0x0D / 255.0, green: 0x0D / 255.0, blue: 0x0F / 255.0, alpha: 1)

    /// Lights all around the room, so the whole ball sparkles, not just its
    /// middle: small crisp white spots and broader coloured washes.
    private static func scattered(_ colours: [RGB], dim: Double) -> [Light] {
        (0..<40).map { k in
            let k = Double(k)
            let direction = dir(az: hash(k, 1.3) * 360 - 180, el: asin(hash(k, 7.7) * 1.8 - 0.9) * 180 / .pi)
            if hash(k, 3.1) < 0.6 {
                return Light(direction: direction, colour: RGB(hex: 0xF2F4F7),
                             intensity: (1.6 + 2.0 * hash(k, 5.5)) * dim, size: 3 + 3 * hash(k, 9.2), softness: 0.05)
            }
            // The stage lights go off when the music stops; only house lights stay.
            let colour = colours[Int(hash(k, 4.4) * Double(colours.count)) % colours.count]
            return Light(direction: direction, colour: colour,
                         intensity: dim < 1 ? 0 : 0.7 + 0.6 * hash(k, 6.6), size: 8 + 8 * hash(k, 2.2), softness: 0.6)
        }
    }

    /// The room only changes with the style, album colour and play state, so
    /// it's built once and reused for every frame.
    @MainActor private static var roomCache: (key: String, room: Room)?

    private static func cachedRoom(_ style: Style, accent: Color, lit: Bool) -> Room {
        let key = "\(style.rawValue)|\(accent.description)|\(lit)"
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                if let cached = roomCache, cached.key == key { return cached.room }
                let built = room(style, accent: accent, lit: lit)
                roomCache = (key, built)
                return built
            }
        }
        return room(style, accent: accent, lit: lit)
    }

    private static func room(_ style: Style, accent: Color, lit: Bool) -> Room {
        let dim = lit ? 1.0 : 0.3
        let key = dir(az: -45, el: 40)
        switch style {
        case .studio:
            return Room(
                lights: [
                    // A big champagne softbox, 45° off to the upper left.
                    Light(direction: key, colour: keyColour, intensity: 2.4 * dim, size: 30, softness: 0.08),
                    // A tall strip for fill, dimmer and neutral, plus a ceiling bounce.
                    Light(direction: dir(az: 55, el: 5), colour: RGB(hex: 0xE4E6EA), intensity: 0.8 * dim,
                          size: 20, softness: 0.1),
                    Light(direction: dir(az: 10, el: 75), colour: RGB(hex: 0xD8DCE2), intensity: 0.45 * dim,
                          size: 26, softness: 0.4),
                    // The studio behind the camera: a soft white wall.
                    Light(direction: dir(az: 160, el: 10), colour: RGB(hex: 0xD8DCE2), intensity: 0.5 * dim,
                          size: 30, softness: 0.3),
                ],
                ambient: (RGB(hex: 0x16171A), RGB(hex: 0x33353B)),
                key: key, rim: (dir(az: 120, el: 15), rimColour, 0.45 * dim),
                jitterDegrees: 1.2, glintOpacity: lit ? 0.25 : 0, wallContrast: 0.35)
        case .album:
            return albumRoom(accent: accent, key: key, lit: lit, dim: dim)
        case .club:
            let colours = [RGB(hex: 0x5A7BFF), RGB(hex: 0x8C6BFF), RGB(hex: 0xC85BD6), RGB(hex: 0x4FC3E8)]
            return Room(
                lights: [Light(direction: key, colour: keyColour, intensity: 3.2 * dim, size: 7, softness: 0.05)]
                    + scattered(colours, dim: dim),
                ambient: (RGB(hex: 0x15161B), RGB(hex: 0x3A3D46)),
                key: key, rim: (dir(az: 120, el: 15), rimColour, 0.35 * dim),
                // Real club balls are hand-tiled: more scatter.
                jitterDegrees: 6, glintOpacity: lit ? 0.35 : 0, wallContrast: 0.6)
        }
    }

    /// A bright studio bathed in the album colour: one big wash of it from the
    /// lower left and more from behind and the upper right (a slightly shifted
    /// shade) cover most of the ball. White spots give it sparkle, and a few
    /// small lights in other colours show up here and there.
    private static func albumRoom(accent: Color, key: Vec, lit: Bool, dim: Double) -> Room {
        let ns = NSColor(accent).usingColorSpace(.sRGB) ?? .white
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let hue = Double(h)
        // A grey or white album colour gives a plain silver studio.
        let coloured = s > 0.15
        let sat = min(max(Double(s), 0.8), 0.95)
        let main = coloured ? RGB(hue: hue, saturation: sat, brightness: 1) : RGB(hex: 0xD8DCE2)
        let second = coloured ? RGB(hue: hue + 0.05, saturation: sat * 0.85, brightness: 1) : RGB(hex: 0xC8CCD4)
        // Washes only while music plays: paused, the room is plain silver.
        let wash = lit ? 1.0 : 0
        var lights: [Light] = [
            Light(direction: key, colour: keyColour, intensity: 3.0 * dim, size: 8, softness: 0.05),
            Light(direction: dir(az: -35, el: -30), colour: main, intensity: 1.4 * wash, size: 50, softness: 0.75),
            Light(direction: dir(az: 160, el: -20), colour: main, intensity: 1.1 * wash, size: 42, softness: 0.75),
            Light(direction: dir(az: 40, el: 30), colour: second, intensity: 0.9 * wash, size: 34, softness: 0.75),
        ]
        // Sparkle: small crisp white spots all around.
        for k in 0..<28 {
            let k = Double(k)
            lights.append(Light(direction: dir(az: hash(k, 1.9) * 360 - 180,
                                               el: asin(hash(k, 8.3) * 1.8 - 0.9) * 180 / .pi),
                                colour: RGB(hex: 0xF2F4F7), intensity: (1.6 + 1.8 * hash(k, 5.1)) * dim,
                                size: 3 + 2.5 * hash(k, 9.7), softness: 0.05))
        }
        // A few lights in other colours, here and there, kept apart from the album hue.
        for k in 0..<10 {
            let k = Double(k)
            let other = hue + 0.25 + 0.5 * hash(k, 2.9)
            lights.append(Light(direction: dir(az: hash(k, 6.1) * 360 - 180,
                                               el: asin(hash(k, 3.7) * 1.8 - 0.9) * 180 / .pi),
                                colour: RGB(hue: other, saturation: 0.7, brightness: 1),
                                intensity: 2.0 * wash, size: 5 + 3 * hash(k, 4.2), softness: 0.1))
        }
        return Room(lights: lights,
                    // Silver studio walls: brighter than the club.
                    ambient: (RGB(hex: 0x24252B), RGB(hex: 0x62656F)),
                    key: key, rim: (dir(az: 120, el: 15), rimColour, 0.35 * dim),
                    jitterDegrees: 6, glintOpacity: lit ? 0.3 : 0, wallContrast: 0.6)
    }

    // MARK: - Drawing

    /// Draws into a top-left-origin Core Graphics context.
    static func draw(_ ctx: CGContext, centre c: CGPoint, radius r: CGFloat, phase: Double,
                     accent: Color, style: Style = .album, lit: Bool) {
        guard r > 2 else { return }
        let room = cachedRoom(style, accent: accent, lit: lit)
        // More, smaller tiles as the ball gets bigger; at notch size about ten bands.
        let bands = min(max(Int((Double(r) / 1.1).rounded()), 10), 30)
        let gap = r > 40 ? 0.09 : 0.14
        let jitter = tan(room.jitterDegrees * .pi / 180)
        let detailed = r > 30

        ctx.setFillColor(core)
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))

        ctx.setLineWidth(0.5)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.07))
        func project(_ lat: Double, _ lon: Double) -> CGPoint {
            CGPoint(x: c.x + r * cos(lat) * sin(lon), y: c.y - r * sin(lat))
        }

        var glints: [(CGPoint, Double)] = []
        for b in 0..<bands {
            let lat0 = -Double.pi / 2 + .pi * Double(b) / Double(bands)
            let lat1 = lat0 + .pi / Double(bands)
            let latc = (lat0 + lat1) / 2
            let n = max(4, Int((2 * Double(bands) * cos(latc)).rounded()))
            let width = 2 * Double.pi / Double(n)
            for i in 0..<n {
                let lon0 = Double(i) * width + phase + Double(b % 2) * width / 2
                let lonc = lon0 + width / 2
                let depth = cos(latc) * cos(lonc)
                if depth <= 0.03 { continue }

                let g = gap / 2
                let la0 = lat0 + (lat1 - lat0) * g, la1 = lat1 - (lat1 - lat0) * g
                let lo0 = lon0 + width * g, lo1 = lon0 + width * (1 - g)
                let tile = CGMutablePath()
                tile.move(to: project(la0, lo0))
                tile.addLine(to: project(la0, lo1))
                tile.addLine(to: project(la1, lo1))
                tile.addLine(to: project(la1, lo0))
                tile.closeSubpath()

                // The tile's face, tilted a little at random. The tilt belongs to
                // the tile, so it stays with it as the ball turns.
                let n0: Vec = (cos(latc) * sin(lonc), sin(latc), depth)
                let east: Vec = (cos(lonc), 0, -sin(lonc))
                let north: Vec = (-sin(latc) * sin(lonc), cos(latc), -sin(latc) * cos(lonc))
                let jx = (hash(Double(b), Double(i)) * 2 - 1) * jitter
                let jy = (hash(Double(i) + 17, Double(b) * 3) * 2 - 1) * jitter
                let normal = norm((n0.x + east.x * jx + north.x * jy,
                                   n0.y + east.y * jx + north.y * jy,
                                   n0.z + east.z * jx + north.z * jy))
                // Mirror reflection of the view direction (the viewer looks down -z).
                let k = 2 * normal.z
                let reflected: Vec = (k * normal.x, k * normal.y, k * normal.z - 1)

                // Each mirror is a slightly different quality of silvering.
                var colour = room.reflect(reflected) * mirror * (0.85 + 0.3 * hash(Double(b) + 0.5, Double(i) + 9))
                if let rim = room.rim, depth < 0.45 {
                    // Slate light grazing the far edge to lift the silhouette.
                    let facing = max(0, dot(normal, rim.direction))
                    colour = colour + rim.colour * (rim.intensity * facing * (1 - depth / 0.45))
                }
                ctx.addPath(tile)
                ctx.setFillColor(colour.mapped)
                ctx.fillPath()
                if detailed {
                    // A hairline bevel along each tile's edge.
                    ctx.addPath(tile)
                    ctx.strokePath()
                }

                // Gated glint: only a tile aimed almost exactly at the key light.
                if room.glintOpacity > 0 {
                    let aim = dot(reflected, room.key)
                    if aim > cos(4 * .pi / 180) {
                        glints.append((project(latc, lonc), (aim - cos(4 * .pi / 180)) / (1 - cos(4 * .pi / 180))))
                    }
                }
            }
        }

        for (point, strength) in glints {
            star(ctx, at: point, size: max(1.5, r * 0.18) * (0.6 + 0.4 * strength),
                 opacity: room.glintOpacity * (0.5 + 0.5 * strength))
        }
    }

    /// A four-pointed sparkle with curved, pinched sides.
    private static func star(_ ctx: CGContext, at p: CGPoint, size s: CGFloat, opacity: Double) {
        guard opacity > 0.02, s > 0.5 else { return }
        let path = CGMutablePath()
        let k = s * 0.18
        path.move(to: CGPoint(x: p.x, y: p.y - s))
        path.addQuadCurve(to: CGPoint(x: p.x + k, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y + s), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x - k, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y - s), control: p)
        path.move(to: CGPoint(x: p.x - s, y: p.y))
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y + k), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x + s, y: p.y), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x, y: p.y - k), control: p)
        path.addQuadCurve(to: CGPoint(x: p.x - s, y: p.y), control: p)
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 1, alpha: opacity))
        ctx.fillPath()
    }

    /// A faint full track with the played part on top, starting at 12 o'clock.
    /// Top-left-origin context: angles run clockwise from 12 o'clock.
    static func drawRing(_ ctx: CGContext, centre c: CGPoint, radius: CGFloat, width: CGFloat,
                         progress: Double, colour: CGColor, dim: Bool) {
        ctx.setLineWidth(width)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
        ctx.strokeEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
        let p = min(max(progress, 0), 1)
        guard p > 0.002 else { return }
        ctx.setLineCap(.round)
        ctx.setStrokeColor(colour.copy(alpha: dim ? 0.6 : 1) ?? colour)
        ctx.addArc(center: c, radius: radius, startAngle: -.pi / 2,
                   endAngle: -.pi / 2 + 2 * .pi * p, clockwise: false)
        ctx.strokePath()
        ctx.setLineCap(.butt)
    }
}
