import QuartzCore
import SwiftUI
import UIKit

// Construct Design · time-ruler, ported to SwiftUI as a ruler for measures. Its motion is tuned by hand:
// leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=time-ruler
//
// (The design's black pill is left out in Veya Health: the ticks and words sit on the card, in its ink.)
// A black pill of ticks with a needle in the middle: a ruler that slides under the needle. Drag it and let
// go: it keeps its speed (smoothed 60/40 over the drag, at most the design's 1800 minutes a second), slows
// (e^−3.4t), and settles softly on the nearest step (closing e^−13t) once it's slower than the design's 12
// minutes a second. The value under the needle is written on it, bright; the marks pass by, dim, and duck
// under the needle as they reach it (hidden within 57pt of it, up over 21pt, gone again by 165pt). A click
// for every step that passes the needle, a lower one on each big step.
//
// Veya Health's version measures instead of telling the time: height (a tick a centimetre, a longer one every
// 5, the longest and a number every 10) and weight (a tick each half kilo, longer every 5, the longest and a
// number every 10, marks every 5). The design's speeds are in pixels, so they carry over exactly: its 4.5pt a
// minute becomes `perUnit` points a centimetre or kilo. A measure has ends (the design's day wraps): past
// them it resists, and it never settles beyond them. The pill fills the width (the design's 372 × 88), the
// needle in the design's red, words in the app's type; no drop shadow (the app has none). It doesn't glide
// by itself (the design's self-play is for demos). Only a sideways drag moves it, so the page still scrolls.
// Reduced motion: it jumps to the nearest step instead of gliding.

struct RulerScale {
    /// Value between two small ticks; middle and long ticks; a written mark every `marks`.
    let minor: Double
    let middle: Double
    let major: Double
    let marks: Double
    /// Where it settles.
    let snap: Double
    /// Points of ruler per unit.
    let perUnit: Double
    /// Digits after the point when written.
    var decimals: Int = 0

    /// Height in centimetres.
    static let centimetres = RulerScale(minor: 1, middle: 5, major: 10, marks: 10, snap: 1, perUnit: 9)
    /// Weight in kilos, to the half kilo.
    static let kilos = RulerScale(minor: 0.5, middle: 5, major: 10, marks: 5, snap: 0.5, perUnit: 18, decimals: 1)
    /// Calories a day, to the 50 (Diet plans): a tick every 50, longer every 250, a number every 500.
    static let kilocalories = RulerScale(minor: 50, middle: 250, major: 500, marks: 500, snap: 50, perUnit: 0.2)
}

@MainActor
@Observable
final class RulerMotion {
    /// Bumped each frame it moves.
    var frame: Int = 0
    /// The value under the needle, to the step.
    var shown: Double = 0
    /// Counts each time it comes to rest.
    var rests: Int = 0

    @ObservationIgnored var scale: RulerScale = .centimetres
    @ObservationIgnored var lo: Double = 0
    @ObservationIgnored var hi: Double = 100
    @ObservationIgnored var reduced = false
    @ObservationIgnored private(set) var pos: Double = 0
    @ObservationIgnored private var vel: Double = 0
    @ObservationIgnored private var settle: Double?
    @ObservationIgnored private var dragging: (x: Double, pos: Double, t: CFTimeInterval, lx: Double)?
    @ObservationIgnored private var loud = false
    @ObservationIgnored private var lastClick: CFTimeInterval = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var running = false
    @ObservationIgnored private let ticker = FrameTicker()

    private var ppu: Double { scale.perUnit }

    func place(_ value: Double) {
        pos = min(hi, max(lo, value))
        vel = 0
        settle = nil
        shown = (pos / scale.snap).rounded() * scale.snap
        frame &+= 1
    }

    func began(x: Double) {
        settle = nil
        vel = 0
        loud = true
        dragging = (x, pos, CACurrentMediaTime(), x)
    }

    func moved(x: Double) {
        guard var d = dragging else { return }
        let now = CACurrentMediaTime()
        var p = d.pos - (x - d.x) / ppu
        // Past the ends it resists.
        if p < lo { p = lo - (lo - p) * 0.3 }
        if p > hi { p = hi + (p - hi) * 0.3 }
        pos = p
        let dt = now - d.t
        if dt > 0.008 {
            let v = -((x - d.lx) / ppu) / dt
            vel = vel * 0.6 + v * 0.4
            d.t = now
            d.lx = x
        }
        dragging = d
        paint()
    }

    func ended() {
        guard let d = dragging else { return }
        dragging = nil
        // It was held still before letting go.
        if CACurrentMediaTime() - d.t > 0.09 { vel = 0 }
        // The design's 1800 minutes a second (8100pt), in this ruler's units.
        let cap = 1800 * 4.5 / ppu
        vel = min(cap, max(-cap, vel))
        if abs(vel) < 12 * 4.5 / ppu || reduced {
            vel = 0
            settle = target(pos)
        }
        run()
    }

    /// One step (VoiceOver), settling there.
    func nudge(_ steps: Int) {
        loud = true
        vel = 0
        settle = target((settle ?? (pos / scale.snap).rounded() * scale.snap) + Double(steps) * scale.snap)
        if reduced, let s = settle {
            pos = s
            settle = nil
            paint()
            rests += 1
        } else {
            run()
        }
    }

    private func target(_ p: Double) -> Double {
        min(hi, max(lo, (p / scale.snap).rounded() * scale.snap))
    }

    private func run() {
        guard !running else { return }
        running = true
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.05, max(0.001, now - last))
        last = now
        var more = false
        if let s = settle {
            let d = s - pos
            pos += d * (1 - exp(-13 * dt))
            if abs(d) < 0.02 * 4.5 / ppu {
                pos = s
                settle = nil
                rests += 1
                loud = false
            } else {
                more = true
            }
        } else if vel != 0 {
            pos += vel * dt
            vel *= exp(-3.4 * dt)
            // Off the end: it stops there.
            if pos <= lo || pos >= hi {
                vel = 0
                settle = target(pos)
            } else if abs(vel) < 12 * 4.5 / ppu {
                vel = 0
                settle = target(pos)
            }
            more = true
        }
        paint()
        if !more {
            running = false
            ticker.stop()
        }
    }

    /// Moves the strip; a click for each step that passes the needle, a lower one on each long tick.
    private func paint() {
        frame &+= 1
        let s = (min(hi, max(lo, pos)) / scale.snap).rounded() * scale.snap
        guard s != shown else { return }
        if loud, (s / scale.snap).rounded() != (shown / scale.snap).rounded() {
            let now = CACurrentMediaTime()
            if now - lastClick > 0.026 {
                lastClick = now
                let big = abs(s.truncatingRemainder(dividingBy: scale.major)) < 0.001
                BoardSound.ruler(big: big)
            }
        }
        shown = s
    }

    func stop() {
        running = false
        ticker.stop()
    }
}

struct ValueRuler: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// The value, or nil while it isn't set (the ruler rests on `resting`, and the needle's value is dim).
    let value: Double?
    let range: ClosedRange<Double>
    let resting: Double
    let scale: RulerScale
    /// Written small after the value ("cm", "kg").
    let unit: String
    let label: String
    var accent: Color = Color(hex: 0xFF3D24)
    /// The ticks and words: no pill behind them, so they're the page's ink (white on the night).
    var ink: Color = Theme.ink
    /// On a photograph the default ink becomes its light, so the ticks and figures read on the dark (5 Dec).
    private var inkOn: Color { ink == Theme.ink ? (photoTheme?.cream ?? ink) : ink }
    /// Called each time it comes to rest.
    let onChange: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = RulerMotion()
    @State private var touched = false

    private static let height: CGFloat = 88

    private func write(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(scale.decimals == 0 ? 0...0 : 0...scale.decimals)))
    }

    var body: some View {
        let frame = motion.frame
        let set = value != nil || touched
        ZStack {
            Canvas { ctx, size in
                _ = frame
                ticks(&ctx, size)
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0.04),
                .init(color: .black, location: 0.2),
                .init(color: .black, location: 0.8),
                .init(color: .clear, location: 0.96),
            ], startPoint: .leading, endPoint: .trailing))
            Canvas { ctx, size in
                _ = frame
                marks(&ctx, size)
            }
            // The needle: the accent, in from the top and the bottom (26pt each), clear where the value is.
            VStack(spacing: 0) {
                Rectangle().fill(accent).frame(width: 3, height: 26)
                Spacer(minLength: 0)
                Rectangle().fill(accent).frame(width: 3, height: 26)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(write(motion.shown))
                    .font(Typography.button)
                    .monospacedDigit()
                Text(unit.uppercased())
                    .font(Typography.eyebrow)
                    .tracking(0.44)
                    .opacity(0.6)
            }
            .foregroundStyle(inkOn)
            .opacity(set ? 1 : 0.5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .coordinateSpace(.named("ruler"))
        .gesture(DrumPan(space: "ruler") { phase, x in
            switch phase {
            case .began:
                touched = true
                motion.began(x: Double(x))
            case .changed:
                motion.moved(x: Double(x))
            case .ended:
                motion.ended()
            }
        })
        .onAppear {
            motion.scale = scale
            motion.lo = range.lowerBound
            motion.hi = range.upperBound
            motion.reduced = reduced
            motion.place(value ?? resting)
        }
        .onDisappear { motion.stop() }
        .onChange(of: motion.rests) {
            guard touched else { return }
            onChange(motion.shown)
        }
        .onChange(of: value) { _, new in
            if new == nil {
                touched = false
                motion.place(resting)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(set ? "\(write(motion.shown)) \(unit == "cm" ? "centimetres" : unit == "kg" ? "kilos" : unit)" : "Not set")
        .accessibilityAdjustableAction { direction in
            touched = true
            switch direction {
            case .increment: motion.nudge(1)
            case .decrement: motion.nudge(-1)
            @unknown default: break
            }
        }
    }

    /// Three sets of lines (small, middle, long), hanging from the top and standing on the bottom.
    private func ticks(_ g: inout GraphicsContext, _ size: CGSize) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w / 2
        let ppu = scale.perUnit
        let pos = motion.pos
        let first = ((pos - cx / ppu) / scale.minor).rounded(.down) * scale.minor
        var v = first
        while (v - pos) * ppu + cx <= w + 1 {
            let x = (v - pos) * ppu + cx
            let isMajor = abs((v / scale.major).rounded() * scale.major - v) < 0.001
            let isMiddle = abs((v / scale.middle).rounded() * scale.middle - v) < 0.001
            let len: Double = isMajor ? 23 : (isMiddle ? 17 : 9)
            let a: Double = isMajor ? 1 : (isMiddle ? 0.85 : 0.5)
            let px = (x * 2).rounded() / 2
            g.fill(Path(CGRect(x: px, y: 0, width: 1, height: len)), with: .color(inkOn.opacity(a)))
            g.fill(Path(CGRect(x: px, y: h - len, width: 1, height: len)), with: .color(inkOn.opacity(a)))
            v += scale.minor
        }
    }

    /// The marks around the needle, dim, ducking under it as they reach it.
    private func marks(_ g: inout GraphicsContext, _ size: CGSize) {
        let cx = Double(size.width) / 2
        let cy = Double(size.height) / 2
        let ppu = scale.perUnit
        let shown = motion.shown
        let base = (shown / scale.marks).rounded()
        for k in -2...2 {
            let m = (base + Double(k)) * scale.marks
            guard m >= range.lowerBound - 0.001, m <= range.upperBound + 0.001 else { continue }
            let px = abs(m - shown) * ppu
            // Gone before the edge of the ruler, however narrow it is: a mark half off the side read "0" for 70 and
            // "19" for 190 (18 Dec).
            let fade = max(0, min(1, (px - 57) / 21, (min(165, cx - 22) - px) / 35))
            guard fade > 0 else { continue }
            var words = g
            words.opacity = fade
            words.draw(Text(write(m)).font(Typography.button).monospacedDigit().foregroundStyle(inkOn.opacity(0.42)),
                       at: CGPoint(x: cx + (m - motion.pos) * ppu, y: cy), anchor: .center)
        }
    }
}
