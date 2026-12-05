import QuartzCore
import SwiftUI
import UIKit

// Construct Design · drift (its landscape), ported to SwiftUI as a full-screen background. Its motion is tuned
// by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=drift
//
// Last night as a place, painted in code: a sky that is the minute's sky (petrol dark, stars that twinkle and
// thin out towards morning, a shooting star every 11 s, a moon crossing on an arc; at the end the dawn colour
// coming up from the horizon and the sun rising behind the far range), three far ranges each paler than the
// one in front with mist at their feet, still water reflecting the sky with glints under the moon, and the
// front ridge, which IS the night's sleep (awake a peak, REM a high shoulder, light sleep the hills with small
// pines, deep sleep the valleys where the water shows), with a lit crest. (The design's 16% film grain is left
// out.)
//
// It drifts by itself, as the design does when left alone: towards morning at about 3 minutes of the night
// a second (the design's 2.2, a little faster; the pace eases in), and at the end of the night it glides back to bedtime on a slow spring
// (stiffness 2.2, damping 3), and goes on again. Everything follows the minute: the sky, the moon, the stars
// and the far ranges (with parallax 0.10, 0.22 and 0.42 of the front).
//
// Veya Health's version: a background only (the splash). The design's readout, glass bar, buttons, hours, the
// light riding the ridge and a lit stage aren't drawn, and it isn't scrubbed by hand. The design's 393 × 852
// is scaled to fill the screen, anchored at the bottom. Reduced motion: no drifting or twinkling; the night as
// the design first shows it (05:08, first colour in the sky).

// MARK: - The night

private enum DriftNight {
    enum Stage { case awake, rem, light, deep }

    static let night: [(Stage, Double)] = [
        (.awake, 9), (.light, 16), (.deep, 44), (.light, 12), (.rem, 11), (.light, 22), (.deep, 38), (.light, 14),
        (.rem, 19), (.awake, 4), (.light, 26), (.deep, 31), (.light, 18), (.rem, 27), (.light, 24), (.deep, 23),
        (.light, 15), (.rem, 31), (.awake, 5), (.light, 21), (.rem, 34), (.light, 17), (.awake, 3),
    ]

    static func level(_ s: Stage) -> Double {
        switch s {
        case .awake: 0.95
        case .rem: 0.67
        case .light: 0.43
        case .deep: 0.05
        }
    }

    /// Each stretch's end, in minutes from bedtime.
    static let ends: [(Stage, Double)] = {
        var t: Double = 0
        return night.map { stage, minutes in
            t += minutes
            return (stage, t)
        }
    }()

    static let total: Double = ends[ends.count - 1].1

    static func stage(at t: Double) -> Stage {
        ends.first { t < $0.1 }?.0 ?? ends[ends.count - 1].0
    }

    static let pad: Double = 110
    static let step: Double = 0.5

    /// The ridge: each stage's altitude, softened into slopes (three box blurs of 11), with rougher ground the
    /// lighter the sleep.
    static let alt: [Double] = {
        let n = Int(((total + pad * 2) / step).rounded()) + 1
        var a = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let t = -pad + Double(i) * step
            a[i] = t < 0 || t >= total ? 0.9 : level(stage(at: t))
        }
        for _ in 0..<3 {
            var b = [Double](repeating: 0, count: n)
            let r = 5
            for i in 0..<n {
                var s: Double = 0
                for k in -r...r { s += a[max(0, min(n - 1, i + k))] }
                b[i] = s / Double(r * 2 + 1)
            }
            a = b
        }
        for i in 0..<n {
            let t = -pad + Double(i) * step
            let rough: Double = sin(t * 0.83 + 1.1) * 0.5 + sin(t * 0.31 + 4.2) * 0.35 + sin(t * 1.9 + 0.3) * 0.15
            a[i] += rough * (0.006 + 0.075 * max(0, a[i] - 0.12))
        }
        return a
    }()

    static func altAt(_ t: Double) -> Double {
        let f = max(0, min(Double(alt.count) - 1.001, (t + pad) / step))
        let i = Int(f)
        return alt[i] + (alt[i + 1] - alt[i]) * (f - Double(i))
    }

    /// A seeded generator, the design's (48271 mod 2³¹ − 1), so the pines and stars are always the same.
    struct Seeded {
        var s: Int64
        mutating func next() -> Double {
            s = (s * 48271) % 2_147_483_647
            return Double(s) / 2_147_483_647
        }
    }

    /// Pines on the hills of light sleep and REM (none on the peaks, none by the water).
    static let pines: [(t: Double, h: Double)] = {
        var r = Seeded(s: 7919)
        var out: [(t: Double, h: Double)] = []
        var t = -pad + 4
        while t < total + pad - 4 {
            let a = altAt(t)
            let keep = r.next()
            if a > 0.3, a < 0.8, keep < 0.62 {
                let u = r.next()
                let v = r.next()
                out.append((t, 5 + u * v * 11))
            }
            t += 0.9 + r.next() * 2.6
        }
        return out
    }()

    static let stars: [(x: Double, y: Double, r: Double, ph: Double, sp: Double)] = {
        var r = Seeded(s: 20_261_118)
        return (0..<150).map { _ in
            let x = r.next() * 470
            let y1 = r.next()
            let y2 = r.next()
            let r1 = r.next()
            let r2 = r.next()
            let ph = r.next() * 6.28
            let sp = 0.6 + r.next() * 1.8
            return (x, y1 * y2 * 520, 0.35 + r1 * r2 * 1.25, ph, sp)
        }
    }()
}

// MARK: - Motion

@MainActor @Observable
final class DriftMotion {
    /// One night for the splash and onboarding, so it carries on from one to the other without a cut.
    static let shared = DriftMotion()

    /// Bumped every frame, so the landscape repaints.
    var frame: Int = 0
    /// The minute of the night in view, whole (changes a few times a second while it drifts).
    var minute: Int = 350

    /// The camera: the minute of the night in view, and how fast it's moving (minutes a second).
    @ObservationIgnored var c: Double = 350
    @ObservationIgnored var time: Double = 0
    @ObservationIgnored var still = false
    @ObservationIgnored private var v: Double = 0
    @ObservationIgnored private var fly: Double?
    /// Flying on the design's quick spring (stiffness 30, damping 9.6: a stage jump), not the slow glide home.
    @ObservationIgnored private var quick = false
    /// Held at a moment (onboarding's screens) rather than drifting.
    @ObservationIgnored private var holding = false
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    /// Minutes of the night a second while it drifts.
    static let pace: Double = 3

    /// The whole night, bedtime to sunrise, in minutes (for a sky that mirrors another).
    static var length: Double { DriftNight.total }

    /// How many landscapes are drawing this night (the splash's and onboarding's share one): it only stops
    /// when the last one goes, so one leaving never freezes another.
    @ObservationIgnored private var viewers = 0

    func start() {
        viewers += 1
        guard viewers == 1 else { return }
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() {
        viewers = max(0, viewers - 1)
        if viewers == 0 { ticker.stop() }
    }

    /// Goes to a minute of the night and stays there: a quick flight from wherever it is (it speeds up, it
    /// never jumps), the design's stage jump. Reduced motion: it's simply there.
    func hold(at minute: Double) {
        holding = true
        if still {
            c = minute
            v = 0
            fly = nil
            frame &+= 1
        } else {
            fly = minute
            quick = true
        }
    }

    /// Back to drifting towards morning by itself (the splash), from where it is.
    func release() {
        holding = false
        if quick {
            fly = nil
            quick = false
        }
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Double = min(0.05, now - last)
        last = now
        time += dt
        if let target = fly {
            // A quick flight to a held moment, or the slow glide back to bedtime.
            let k: Double = quick ? 30 : 2.2
            let d: Double = quick ? 9.6 : 3
            v += ((target - c) * k - v * d) * dt
            // A long way (from dawn back to night) speeds up but stays a journey you can watch, not a cut:
            // at most 300 minutes of the night a second.
            if quick { v = min(300, max(-300, v)) }
            c += v * dt
            if abs(target - c) < 0.15, abs(v) < 0.6 {
                c = target
                v = 0
                fly = nil
                quick = false
            }
        } else if holding {
            v = 0
        } else {
            // Drifting towards morning, about 3 minutes a second (the design's 2.2, a little faster).
            v += (Self.pace - v) * min(1, dt * 1.4)
            if c >= DriftNight.total - 1 { fly = 0 }
            c += v * dt
        }
        frame &+= 1
        // The whole minute in view, for things that follow the sky's colour without repainting every frame.
        let whole = Int(c)
        if whole != minute { minute = whole }
    }
}

// MARK: - The painting

private typealias RGB = SIMD3<Double>

private func mix(_ a: RGB, _ b: RGB, _ k: Double) -> RGB { a + (b - a) * k }
private func col(_ c: RGB, _ a: Double = 1) -> Color { Color(red: c.x / 255, green: c.y / 255, blue: c.z / 255).opacity(a) }
private func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
    let k = min(1, max(0, (v - a) / (b - a)))
    return k * k * (3 - 2 * k)
}
private func ridged(_ x: Double, _ f: Double, _ p: Double) -> Double { 1 - abs(sin(x * f + p)) }

// Sendable, with a @Sendable shape, so the global `ranges` below is safe under Swift 6.
private struct FarRange: Sendable {
    let base: Double
    let amp: Double
    let par: Double
    let k: Double
    let h: @Sendable (Double) -> Double
}

private let ranges: [FarRange] = [
    FarRange(base: 546, amp: 118, par: 0.1, k: 0.3) { x in 0.56 * ridged(x, 0.0061, 0.9) + 0.3 * ridged(x, 0.0149, 2.2) + 0.14 * ridged(x, 0.041, 4) },
    FarRange(base: 572, amp: 88, par: 0.22, k: 0.52) { x in 0.5 * ridged(x, 0.0083, 2.6) + 0.34 * ridged(x, 0.021, 0.4) + 0.16 * ridged(x, 0.057, 1.3) },
    FarRange(base: 604, amp: 62, par: 0.42, k: 0.74) { x in 0.5 + 0.3 * sin(x * 0.012 + 1.4) + 0.14 * sin(x * 0.031 + 3) + 0.06 * sin(x * 0.083) },
]

/// The sky by the fraction of the night gone: petrol dark, then the dawn colour comes up from the horizon.
private func skyAt(_ u: Double, glow: RGB) -> (top: RGB, mid: RGB, low: RGB, night: Double, dawn: Double) {
    let keys: [(u: Double, top: RGB, mid: RGB, low: RGB)] = [
        (0, RGB(3, 22, 32), RGB(8, 50, 64), RGB(40, 112, 118)),
        (0.4, RGB(1, 11, 18), RGB(4, 32, 44), RGB(22, 86, 98)),
        (0.62, RGB(4, 26, 38), RGB(16, 62, 78), RGB(78, 128, 126)),
        (0.8, RGB(12, 46, 66), mix(RGB(112, 100, 122), glow, 0.26), mix(glow, RGB(236, 150, 112), 0.4)),
        (1, RGB(30, 76, 104), mix(RGB(176, 126, 132), glow, 0.5), mix(glow, RGB(255, 238, 196), 0.62)),
    ]
    var i = 0
    while i < keys.count - 2, u > keys[i + 1].u { i += 1 }
    let a = keys[i]
    let b = keys[i + 1]
    let k = min(1, max(0, (u - a.u) / (b.u - a.u)))
    return (mix(a.top, b.top, k), mix(a.mid, b.mid, k), mix(a.low, b.low, k), 1 - smooth(0.62, 0.92, u), smooth(0.62, 1, u))
}

private enum Drift {
    static let w: Double = 393
    static let h: Double = 852
    static let cx: Double = 196.5
    static let ppm: Double = 3.1
    static let y0: Double = 706
    static let amp: Double = 196
    static let water: Double = y0 - 0.2 * amp
}

private func paint(_ g: inout GraphicsContext, c cam: Double, time: Double, still: Bool, glow: RGB) {
    let W = Drift.w
    let H = Drift.h
    let total = DriftNight.total
    let u = min(1, max(0, cam / total))
    let sky = skyAt(u, glow: glow)
    let dark = mix(RGB(2, 15, 21), RGB(24, 26, 38), sky.dawn * 0.8)
    let ppm = Drift.ppm
    let px = Drift.cx
    let pan = cam * Drift.ppm
    func sx(_ t: Double) -> Double { px + (t - cam) * ppm }

    // The sky.
    g.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .linearGradient(
        Gradient(stops: [.init(color: col(sky.top), location: 0), .init(color: col(sky.mid), location: 0.5), .init(color: col(sky.low), location: 1)]),
        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 650)))

    // Stars, and a shooting star now and then.
    if sky.night > 0.02 {
        for st in DriftNight.stars {
            let x = ((st.x - pan * 0.035).truncatingRemainder(dividingBy: 470) + 470).truncatingRemainder(dividingBy: 470) - 30
            let tw = still ? 0.8 : 0.62 + 0.38 * sin(time * st.sp + st.ph)
            var s = g
            s.opacity = sky.night * tw * (0.35 + 0.65 * (1 - st.y / 560))
            s.fill(Path(ellipseIn: CGRect(x: x - st.r, y: st.y + 8 - st.r, width: st.r * 2, height: st.r * 2)), with: .color(.white))
        }
        let beat = time.truncatingRemainder(dividingBy: 11)
        if !still, beat < 0.8, sky.night > 0.6 {
            let k = beat / 0.8
            let seed = Int(time / 11)
            let x0 = 60 + Double((seed * 97) % 220)
            let y0 = 90 + Double((seed * 53) % 120)
            let a = CGPoint(x: x0 + k * 130, y: y0 + k * 46)
            let b = CGPoint(x: x0 + k * 130 - 70, y: y0 + k * 46 - 25)
            var s = g
            s.opacity = sin(k * .pi) * sky.night
            s.stroke(Path { p in p.move(to: a); p.addLine(to: b) }, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.9), .white.opacity(0)]), startPoint: a, endPoint: b), lineWidth: 1.3)
        }
    }

    // The sun coming up behind the far range.
    let sunX = 292 - (u - 0.9) * 260
    if sky.dawn > 0.01 {
        let far = ranges[0]
        let crest = far.base - far.amp * far.h(sunX + pan * far.par + 900)
        g.fill(Path(CGRect(x: 0, y: 200, width: W, height: 500)), with: .radialGradient(
            Gradient(stops: [
                .init(color: col(mix(glow, RGB(255, 244, 214), 0.6), 0.85 * sky.dawn), location: 0),
                .init(color: col(glow, 0.36 * sky.dawn), location: 0.35),
                .init(color: col(glow, 0), location: 1),
            ]), center: CGPoint(x: sunX, y: crest), startRadius: 0, endRadius: 330))
        let rise = smooth(0.9, 1, u)
        if rise > 0 {
            let cy = crest + 26 - rise * 38
            g.fill(Path(ellipseIn: CGRect(x: sunX - 21, y: cy - 21, width: 42, height: 42)), with: .color(col(RGB(255, 247, 224), 0.95)))
        }
    }

    // The moon, crossing.
    let mx = 70 + u * 330
    let my = 470 - sin(.pi * min(1, max(0, u * 1.04))) * 112
    let ma = 1 - sky.dawn * 0.75
    var halo = g
    halo.blendMode = .plusLighter
    halo.fill(Path(CGRect(x: mx - 150, y: my - 150, width: 300, height: 300)), with: .radialGradient(
        Gradient(stops: [
            .init(color: col(RGB(150, 215, 215), 0.3 * ma), location: 0),
            .init(color: col(RGB(90, 170, 180), 0.1 * ma), location: 0.3),
            .init(color: col(RGB(60, 140, 160), 0), location: 1),
        ]), center: CGPoint(x: mx, y: my), startRadius: 10, endRadius: 150))
    var moon = g
    moon.opacity = ma
    moon.fill(Path(ellipseIn: CGRect(x: mx - 22, y: my - 22, width: 44, height: 44)), with: .radialGradient(
        Gradient(stops: [
            .init(color: Color(hex: 0xFFFDF4), location: 0),
            .init(color: Color(hex: 0xFBEED2), location: 0.7),
            .init(color: Color(hex: 0xECD9B4), location: 1),
        ]), center: CGPoint(x: mx - 3, y: my - 3.5), startRadius: 2, endRadius: 23))
    for (dx, dy, rr) in [(-7.0, -4.0, 5.5), (6, 7, 4), (6, -9, 2.6), (-3, 9, 2.2), (11, -1, 1.8)] {
        moon.fill(Path(ellipseIn: CGRect(x: mx + dx - rr, y: my + dy - rr, width: rr * 2, height: rr * 2)),
                  with: .color(Color(red: 176 / 255, green: 150 / 255, blue: 112 / 255).opacity(0.2)))
    }

    // Three far ranges, each paler than the one in front, with mist lying at their feet.
    for r in ranges {
        let body = mix(sky.low, dark, r.k)
        var path = Path()
        path.move(to: CGPoint(x: -4, y: H))
        var x: Double = -4
        while x <= W + 4 {
            path.addLine(to: CGPoint(x: x, y: r.base - r.amp * r.h(x + pan * r.par + 900)))
            x += 4
        }
        path.addLine(to: CGPoint(x: W + 4, y: H))
        path.closeSubpath()
        g.fill(path, with: .linearGradient(
            Gradient(colors: [col(body), col(mix(body, sky.low, 0.42))]),
            startPoint: CGPoint(x: 0, y: r.base - r.amp), endPoint: CGPoint(x: 0, y: r.base + 70)))
    }
    for i in 0..<3 {
        let di = Double(i)
        let wx = ((di * 190 + time * (5 + di * 3) - pan * 0.3).truncatingRemainder(dividingBy: 620) + 620).truncatingRemainder(dividingBy: 620) - 110
        var m = g
        m.translateBy(x: wx, y: 618 + di * 14)
        m.scaleBy(x: 5.5, y: 1)
        m.fill(Path(CGRect(x: -26, y: -26, width: 52, height: 52)), with: .radialGradient(
            Gradient(colors: [col(mix(sky.low, RGB(255, 255, 255), 0.25), 0.13), col(sky.low, 0)]),
            center: .zero, startRadius: 0, endRadius: 26))
    }

    // Still water at the level deep sleep falls below (the ridge covers it everywhere else).
    let water = Drift.water
    g.fill(Path(CGRect(x: 0, y: water, width: W, height: H - water)), with: .linearGradient(
        Gradient(stops: [
            .init(color: col(mix(sky.low, sky.mid, 0.15)), location: 0),
            .init(color: col(mix(sky.mid, dark, 0.3)), location: 0.5),
            .init(color: col(dark), location: 1),
        ]), startPoint: CGPoint(x: 0, y: water), endPoint: CGPoint(x: 0, y: water + 64)))
    let lightX = sky.dawn > 0.5 ? sunX : mx
    let lightC = sky.dawn > 0.5 ? mix(glow, RGB(255, 244, 214), 0.5) : RGB(255, 240, 208)
    for i in 0..<7 {
        let di = Double(i)
        let y = water + 3 + di * 3.6
        let w = 5 + di * 1.5 + (still ? 0 : sin(time * 1.7 + di * 1.3) * 3)
        let x = lightX + (still ? 0 : sin(time * 1.1 + di * 2.1) * (1.5 + di * 0.5))
        g.fill(Path(ellipseIn: CGRect(x: x - w, y: y - 0.7, width: w * 2, height: 1.4)), with: .color(col(lightC, 0.34 * (1 - di / 8))))
    }
    g.fill(Path(CGRect(x: 0, y: water, width: W, height: 0.8)), with: .color(col(mix(sky.low, RGB(255, 255, 255), 0.35), 0.5)))

    // The ridge: the night itself, with its pines behind the crest and a lit crest line.
    var ridge = Path()
    var line = Path()
    ridge.move(to: CGPoint(x: -6, y: H))
    var x: Double = -6
    while x <= W + 6 {
        let y = Drift.y0 - DriftNight.altAt(cam + (x - px) / ppm) * Drift.amp
        ridge.addLine(to: CGPoint(x: x, y: y))
        if x == -6 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
        x += 2
    }
    ridge.addLine(to: CGPoint(x: W + 6, y: H))
    ridge.closeSubpath()
    var pines = Path()
    for p in DriftNight.pines {
        let x = sx(p.t)
        if x < -8 || x > W + 8 { continue }
        let y = Drift.y0 - DriftNight.altAt(p.t) * Drift.amp + 1.5
        let hh = p.h
        pines.move(to: CGPoint(x: x - hh * 0.3, y: y))
        pines.addLine(to: CGPoint(x: x, y: y - hh))
        pines.addLine(to: CGPoint(x: x + hh * 0.3, y: y))
        pines.closeSubpath()
    }
    g.fill(pines, with: .color(col(mix(dark, sky.low, 0.2))))
    g.fill(ridge, with: .linearGradient(
        Gradient(stops: [
            .init(color: col(mix(dark, sky.low, 0.2)), location: 0),
            .init(color: col(mix(dark, sky.low, 0.05)), location: 0.5),
            .init(color: col(mix(dark, RGB(0, 0, 0), 0.35)), location: 1),
        ]), startPoint: CGPoint(x: 0, y: Drift.y0 - Drift.amp), endPoint: CGPoint(x: 0, y: H)))
    g.stroke(line, with: .color(col(mix(sky.low, RGB(255, 255, 255), 0.3), 0.36)), lineWidth: 1)
}

// MARK: - The view

/// Drift's landscape as a full-screen background, drifting through the night by itself.
struct DriftLandscape: View {
    enum Framing {
        /// The whole screen: filled, anchored at the bottom (the splash and onboarding).
        case screen
        /// A card: the width filled, centred on the ranges and the ridge (design y 560), so the far hills,
        /// the night's ridge and the sky just above them show.
        case card
    }

    /// The colour of dawn (the design's apricot).
    var glow: Color = Color(hex: 0xFFB27A)
    /// Whose night it is: the splash and onboarding share one; a card has its own.
    var motion: DriftMotion = .shared
    var framing: Framing = .screen

    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let _ = motion.frame
        let glowRGB = Self.rgb(glow)
        let cam = motion.c
        let time = motion.time
        let still = reduced
        let fit = framing
        Canvas { g, size in
                switch fit {
                case .screen:
                    // The design's 393 × 852, filling the screen, anchored at the bottom.
                    let k = max(size.width / Drift.w, size.height / Drift.h)
                    g.translateBy(x: (size.width - Drift.w * k) / 2, y: size.height - Drift.h * k)
                    g.scaleBy(x: k, y: k)
                case .card:
                    let k = size.width / Drift.w
                    g.translateBy(x: 0, y: size.height / 2 - 560 * k)
                    g.scaleBy(x: k, y: k)
                }
                paint(&g, c: cam, time: time, still: still, glow: glowRGB)
        }
        .background(Color(hex: 0x04161D))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            motion.still = reduced
            if !reduced { motion.start() }
        }
        .onDisappear { motion.stop() }
    }

    fileprivate static func rgb(_ color: Color) -> RGB {
        let ui = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGB(Double(r) * 255, Double(g) * 255, Double(b) * 255)
    }
}

// MARK: - The sky's colours, for things on it

/// The night's colours at a minute: the horizon (`low`), the middle of the sky and the land, so a control on
/// the landscape can take its colour from it (My Health's Ask Care+ grill).
struct DriftPalette {
    let low: Color
    let mid: Color
    let land: Color

    static func at(_ minute: Double, glow: Color = Color(hex: 0xFFB27A)) -> DriftPalette {
        let u = min(1, max(0, minute / DriftNight.total))
        let sky = skyAt(u, glow: DriftLandscape.rgb(glow))
        let dark = mix(RGB(2, 15, 21), RGB(24, 26, 38), sky.dawn * 0.8)
        return DriftPalette(low: col(sky.low), mid: col(sky.mid), land: col(dark))
    }
}
