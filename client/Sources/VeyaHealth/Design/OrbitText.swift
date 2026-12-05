import SwiftUI

// Construct Design · orbit-text, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=orbit-text
//
// A rotating text seal. An uppercase phrase set on a circle and repeated until it closes the ring exactly,
// inside a fixed bezel of ticks; in the middle an inked disc with a second phrase turning the other way, and
// a glyph at the centre (a turning wire globe, a four-point sparkle or an arrow). With one ring it is a single
// phrase round a plain disc. Pressed (or focused), it speeds up and draws in: the ring tightens, the disc swells
// to meet it, the arrow nudges outward. A press brakes it through zero and turns it back, with a soft tick.
// Left alone it swells and reverses by itself every few seconds. Drawn in a 300 × 300 box, scaled to fit.
// Reduce Motion: it stands still and the sparkle stops twinkling.

struct OrbitText: View {
    enum Glyph { case sparkle, globe, arrow }

    /// The outer phrase, repeated to fill the circle (keep it short).
    var text = "Open for new work"
    /// The inner phrase, on the inked disc (two rings only).
    var inner = "Booking spring 2027"
    var glyph: Glyph = .globe
    /// The disc, and by default the outer type, ticks and hairline.
    var ink: Color = Color(hex: 0x16150F)
    /// The outer type, ticks and hairline, when they shouldn't be the ink (Veya: on a photograph they take its
    /// light, so they read on the dark, while the disc keeps the ink).
    var ring: Color? = nil
    /// The type on the disc and the glyph.
    var paper: Color = Color(hex: 0xEDE7DA)
    /// 1: one ring around a plain disc. 2: two rings, counter-turning.
    var rings = 2
    /// Seconds for one slow turn of the outer ring.
    var turn: Double = 18
    var autoplay = true
    var sound = true
    /// A button that reverses it (the design). Off: a seal that only plays by itself, for a card that opens
    /// on a tap of its own.
    var interactive = true
    var label = "Open for new work. Booking spring 2027."
    var onTurn: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var motion = OrbitTextMotion()
    @State private var live = false

    private static let c: CGFloat = 150
    private static let rOut: CGFloat = 124
    private static let rIn: CGFloat = 76
    private static let disc: CGFloat = 99
    private static let sep = " ✦ "

    var body: some View {
        if interactive {
            Button { setDirection(motion.dir == 1 ? -1 : 1) } label: { face }
                .buttonStyle(OrbitPress(reduce: reduce))
                .accessibilityLabel("\(label) Press to reverse the turn.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: setDirection(1)
                    case .decrement: setDirection(-1)
                    @unknown default: break
                    }
                }
        } else {
            face.accessibilityHidden(true)
        }
    }

    private var face: some View {
        TimelineView(.animation(paused: reduce || !live)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let frame = motion.step(now: now, turn: turn, autoplay: autoplay, still: reduce || !live, reduce: reduce)
            Canvas { context, size in
                draw(in: context, size: size, frame: frame, now: now)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 284)
        .contentShape(Circle())
        .onAppear { live = true }
        .onDisappear { live = false }
        .onScrollVisibilityChange(threshold: 0.01) { live = $0 }
    }

    private func setDirection(_ d: Double) {
        motion.lastInput = Date.now.timeIntervalSinceReferenceDate
        guard motion.dir != d else { return }
        motion.dir = d
        if sound { BoardSound.orbitTick(up: d == 1) }
        onTurn?(Int(d))
    }

    // MARK: Drawing

    private func draw(in base: GraphicsContext, size: CGSize, frame f: OrbitTextMotion.Frame, now: Double) {
        var ctx = base
        let k = size.width / 300
        ctx.scaleBy(x: k, y: k)
        let c = Self.c
        let two = rings == 2
        let outerInk = ring ?? ink
        let center = CGPoint(x: c, y: c)

        // The hairline and the fixed bezel of ticks.
        ctx.stroke(Path(ellipseIn: CGRect(x: c - 147, y: c - 147, width: 294, height: 294)), with: .color(outerInk.opacity(0.3)), lineWidth: 0.8)
        var ticks = Path()
        for i in 0..<72 {
            let angle = Double(i) * 5 * .pi / 180
            let inner: CGFloat = i % 6 == 0 ? 105.5 : 108.5
            let dx = CGFloat(sin(angle)), dy = CGFloat(-cos(angle))
            ticks.move(to: CGPoint(x: c + dx * 112, y: c + dy * 112))
            ticks.addLine(to: CGPoint(x: c + dx * inner, y: c + dy * inner))
        }
        ctx.stroke(ticks, with: .color(outerInk.opacity(0.55)), lineWidth: 0.9)

        // The outer phrase: turns, and draws in as it speeds up.
        var outer = ctx
        outer.translateBy(x: c, y: c)
        outer.rotate(by: .degrees(f.a))
        outer.scaleBy(x: 1 - 0.055 * f.h, y: 1 - 0.055 * f.h)
        drawRing(outer, phrase: text, radius: Self.rOut, font: Typography.eyebrow, size: 11, em: 0.92, color: outerInk)

        // The inked disc.
        let d: CGFloat = two ? Self.disc : Self.disc - 6
        ctx.fill(Path(ellipseIn: CGRect(x: c - d, y: c - d, width: d * 2, height: d * 2)), with: .color(ink))

        if two {
            var inner = ctx
            inner.translateBy(x: c, y: c)
            inner.rotate(by: .degrees(f.b))
            inner.scaleBy(x: 1 + 0.03 * f.h, y: 1 + 0.03 * f.h)
            drawRing(inner, phrase: self.inner, radius: Self.rIn, font: Typography.caption, size: 12, em: 0.75, color: paper)
            inner.stroke(Path(ellipseIn: CGRect(x: -62, y: -62, width: 124, height: 124)),
                         with: .color(paper.opacity(0.35)),
                         style: StrokeStyle(lineWidth: 0.8, dash: [1.5, 3]))
        }

        // The glyph.
        var g = ctx
        let nudge: CGFloat = glyph == .arrow ? f.h * 6 : 0
        g.translateBy(x: center.x + nudge, y: center.y - nudge)
        g.rotate(by: .degrees(glyph == .sparkle ? f.a * 0.5 : 0))
        g.scaleBy(x: 1 + 0.1 * f.h, y: 1 + 0.1 * f.h)
        switch glyph {
        case .sparkle:
            g.fill(Self.spark(two ? 38 : 50, two ? 5 : 6), with: .color(paper))
            // The small sparkle twinkles (2.8s, ease in and out): .85 → .25 and 100% → 60%.
            var small = g
            small.translateBy(x: two ? 27 : 36, y: two ? -25 : -34)
            let phase = (now.truncatingRemainder(dividingBy: 2.8)) / 2.8
            let u = reduce ? 0 : (1 - cos(phase * 2 * .pi)) / 2
            let s = 1 - 0.4 * u
            small.scaleBy(x: s, y: s)
            small.opacity = reduce ? 0.8 : 0.85 - 0.6 * u
            small.fill(Self.spark(two ? 14 : 20, 2), with: .color(paper))
        case .arrow:
            var p = Path()
            if two {
                p.move(to: CGPoint(x: -20, y: 20)); p.addLine(to: CGPoint(x: 20, y: -20))
                p.move(to: CGPoint(x: -8, y: -20)); p.addLine(to: CGPoint(x: 20, y: -20)); p.addLine(to: CGPoint(x: 20, y: 8))
            } else {
                p.move(to: CGPoint(x: -30, y: 30)); p.addLine(to: CGPoint(x: 30, y: -30))
                p.move(to: CGPoint(x: -12, y: -30)); p.addLine(to: CGPoint(x: 30, y: -30)); p.addLine(to: CGPoint(x: 30, y: 12))
            }
            g.stroke(p, with: .color(paper), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        case .globe:
            if !two { g.scaleBy(x: 1.4, y: 1.4) }
            let wide = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
            let thin = StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            g.stroke(Path(ellipseIn: CGRect(x: -36, y: -36, width: 72, height: 72)), with: .color(paper), style: wide)
            var lines = Path()
            lines.move(to: CGPoint(x: -36, y: 0)); lines.addLine(to: CGPoint(x: 36, y: 0))
            g.stroke(lines, with: .color(paper), style: wide)
            var lat = Path()
            lat.move(to: CGPoint(x: -31.2, y: -18)); lat.addLine(to: CGPoint(x: 31.2, y: -18))
            lat.move(to: CGPoint(x: -31.2, y: 18)); lat.addLine(to: CGPoint(x: 31.2, y: 18))
            g.stroke(lat, with: .color(paper), style: thin)
            // A wire globe turning: each meridian one ellipse squashed by the cosine of its longitude.
            for i in 0..<3 {
                let sx = CGFloat(cos(f.g + Double(i) * .pi / 3))
                let rx = 36 * abs(sx)
                g.stroke(Path(ellipseIn: CGRect(x: -rx, y: -36, width: rx * 2, height: 72)), with: .color(paper), style: thin)
            }
        }
    }

    /// The phrase repeated as many whole times as fit at about the tracking wanted, then spaced to close the
    /// circle exactly (the design's textLength with lengthAdjust spacing). Reads upright at the top, clockwise
    /// from 12 o'clock, the letters standing outward from the radius.
    private func drawRing(_ ctx: GraphicsContext, phrase: String, radius r: CGFloat, font: Font, size: CGFloat, em: CGFloat, color: Color) {
        let unit = (phrase.trimmingCharacters(in: .whitespaces) + Self.sep).uppercased()
        let length = 2 * .pi * r
        let n = max(1, Int((length / (CGFloat(unit.count) * size * em)).rounded()))
        let letters = Array(String(repeating: unit, count: n))
        let resolved = letters.map { ctx.resolve(Text(String($0)).font(font).foregroundStyle(color)) }
        let widths = resolved.map { $0.measure(in: CGSize(width: 200, height: 200)).width }
        let total = widths.reduce(0, +)
        let gap = (length - 0.5 - total) / CGFloat(max(letters.count, 1))
        var s: CGFloat = gap / 2
        for (i, glyph) in resolved.enumerated() {
            let mid = s + widths[i] / 2
            let theta = Double(mid / r) - .pi / 2
            var letter = ctx
            letter.translateBy(x: r * CGFloat(cos(theta)), y: r * CGFloat(sin(theta)))
            letter.rotate(by: .radians(theta + .pi / 2))
            letter.draw(glyph, at: .zero, anchor: .bottom)
            s += widths[i] + gap
        }
    }

    private static func spark(_ r: CGFloat, _ k: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: k, y: -k))
        p.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: k, y: k))
        p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -k, y: k))
        p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -k, y: -k))
        p.closeSubpath()
        return p
    }
}

/// Pressed: 97%, on the design's springy curve.
private struct OrbitPress: ButtonStyle {
    let reduce: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(reduce ? nil : .timingCurve(0.3, 1.3, 0.4, 1, duration: 0.5), value: configuration.isPressed)
    }
}

/// The seal's turning, frame by frame: speed eases to its target (a reversal brakes through zero), the swell
/// eases in and out, and left alone it swells and turns back now and then. A plain class: the timeline
/// redraws it, nothing observes it.
@MainActor
final class OrbitTextMotion {
    struct Frame {
        var a: Double
        var b: Double
        var g: Double
        var h: Double
    }

    var dir: Double = 1
    var hover: Double = 0
    var lastInput: Double = -1e9
    private var last: Double?
    private var a: Double = 0
    private var b: Double = 0
    private var g: Double = 0
    private var v: Double = 0
    private var h: Double = 0
    private var nextDemo: Double?
    private var demoUntil: Double = 0

    func step(now: Double, turn: Double, autoplay: Bool, still: Bool, reduce: Bool) -> Frame {
        if nextDemo == nil { nextDemo = now + 3.2 }
        if still {
            last = nil
            return Frame(a: a, b: b, g: reduce ? 0.5 : g, h: h)
        }
        let dt: Double = min(0.05, last.map { now - $0 } ?? 0.016)
        last = now
        // Autoplay: every ~7s when idle, swell for a moment, then turn back.
        if autoplay, now - lastInput > 6 {
            if let next = nextDemo, now > next {
                demoUntil = now + 1.5
                nextDemo = now + 7.2
            }
            if demoUntil > 0, now > demoUntil {
                demoUntil = 0
                dir = -dir
            }
        } else {
            demoUntil = 0
        }
        let hoverTarget: Double = max(hover, demoUntil > 0 ? 1 : 0)
        h += (hoverTarget - h) * (1 - exp(-dt * 7))
        let target: Double = dir * (1 + 2.8 * hoverTarget)
        v += (target - v) * (1 - exp(-dt * 2.6))
        let base: Double = 360 / max(2, turn)
        a = (a + v * base * dt).truncatingRemainder(dividingBy: 360)
        b = (b - v * base * 1.4 * dt).truncatingRemainder(dividingBy: 360)
        g += v * dt * 1.6
        return Frame(a: a, b: b, g: g, h: h)
    }
}
