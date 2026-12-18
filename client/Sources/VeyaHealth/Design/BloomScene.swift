import SwiftUI
import UIKit

/// Mind's ground: the scene of Construct Design's Bloom hero, rebuilt natively, without its words
/// (DESIGN.md › Mind › The Bloom scene). A glass flower floats over still water in morning mist and opens and
/// closes on a slow breath, 4s in (cosine ease), 2s hold, 6s out; everything reads that breath `b` (0…1). Every
/// breath out sends three rings across the water, every breath in one faint one, and a tap on the water drops a
/// small one. Laid out as the hero's phone layout (`@container (max-width:560px)`), 1cqi = 1% of the screen's width.
/// `still` (Reduce Motion, a screen Mind opens, a sheet): the flower rests open (b = 0.8) over one held moment of
/// the water.
struct BloomScene: View {
    let still: Bool
    @Environment(\.sceneInput) private var input
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false
    @State private var water = BloomWater()

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: nil, paused: still || !onScreen || scenePhase != .active)) { timeline in
                let moment = still
                    ? BloomMoment.held
                    : water.advance(
                        to: timeline.date.timeIntervalSinceReferenceDate,
                        size: geo.size,
                        touches: input?.takeTouches() ?? [],
                        origin: geo.frame(in: .global).origin
                    )
                BloomFrame(size: geo.size, moment: moment)
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
    }
}

extension SceneInput {
    /// The touches since the last frame, taken.
    func takeTouches() -> [CGPoint] {
        defer { touches.removeAll() }
        return touches
    }
}

/// A ring on the water: from under the flower (`breath`) or where it was touched. Times in seconds.
struct BloomRing: Sendable {
    var x: Double
    var y: Double
    var born: Double
    var life: Double
    var reach: Double
    var gain: Double
    var breath: Bool
}

/// Everything one frame needs, as values.
struct BloomMoment: Sendable {
    /// The water's clock, seconds.
    var now: Double
    /// The breath, 0…1.
    var b: Double
    /// Seconds the drifts and floats have run; nil when held.
    var t: Double?
    /// Seconds since the scene opened, for the entrance; nil when held (no entrance).
    var entrance: Double?
    var rings: [BloomRing]

    /// Reduce Motion and the screens Mind opens: open, over two rings on their way out, the glints lit.
    static let held = BloomMoment(now: 0, b: 0.8, t: nil, entrance: nil, rings: [
        BloomRing(x: 0, y: 0, born: -2.6, life: 8.2, reach: 0.62, gain: 1, breath: true),
        BloomRing(x: 0, y: 0, born: -0.9, life: 8.2, reach: 0.62, gain: 0.8, breath: true),
    ])
}

/// The breath's one clock and the rings it sends. In, hold and out are 4, 2 and 6 seconds.
@MainActor final class BloomWater {
    private static let pace: (inhale: Double, hold: Double, exhale: Double) = (4, 2, 6)
    private var rings: [BloomRing] = []
    private var start: Double?
    private var opened: Double?
    private var lastFrame: Double = 0
    private var lastPhase = -1
    private var lastTouch = CGPoint(x: -99, y: -99)

    func advance(to now: Double, size: CGSize, touches: [CGPoint], origin: CGPoint) -> BloomMoment {
        if opened == nil {
            opened = now
            // The water is never empty: it opens with the wake of a breath already on it.
            rings.append(BloomRing(x: 0, y: 0, born: now - 2.4, life: 8.2, reach: 0.62, gain: 0.9, breath: true))
            rings.append(BloomRing(x: 0, y: 0, born: now - 0.7, life: 8.2, reach: 0.62, gain: 0.7, breath: true))
        }
        // Back on screen after a pause: the breath starts again from the top.
        if start == nil || now - lastFrame > 0.5 { start = now }
        lastFrame = now
        let (a, b, c) = Self.pace
        let cycle = a + b + c
        let s = (now - (start ?? now)).truncatingRemainder(dividingBy: cycle)
        let phase: Int
        let v: Double
        if s < a {
            phase = 0
            v = 0.5 - cos(.pi * s / a) / 2
        } else if s < a + b {
            phase = 1
            v = 1
        } else {
            phase = 2
            v = 1 - (0.5 - cos(.pi * (s - a - b) / c) / 2)
        }
        if phase != lastPhase {
            if phase == 2 {
                for i in 0..<3 {
                    rings.append(BloomRing(x: 0, y: 0, born: now + Double(i) * 0.9, life: 8.2, reach: 0.62, gain: 1 - Double(i) * 0.22, breath: true))
                }
            }
            if phase == 0 && lastPhase != -1 {
                rings.append(BloomRing(x: 0, y: 0, born: now, life: 6, reach: 0.4, gain: 0.5, breath: true))
            }
            lastPhase = phase
        }
        // A touch on the water: a small ring, at most one per 46pt and 26 at once.
        let horizon = size.height * BloomFrame.horizon
        for global in touches {
            let x = global.x - origin.x
            let y = global.y - origin.y
            guard y >= horizon + 14, hypot(x - lastTouch.x, y - lastTouch.y) >= 46, rings.count <= 26 else { continue }
            lastTouch = CGPoint(x: x, y: y)
            rings.append(BloomRing(x: x, y: y, born: now, life: 3.2, reach: 0.075, gain: 1, breath: false))
        }
        rings.removeAll { (now - $0.born) / $0.life >= 1 }
        let since = now - (opened ?? now)
        return BloomMoment(now: now, b: v, t: since, entrance: since, rings: rings)
    }
}

/// One frame of the scene, far to near.
struct BloomFrame: View {
    /// Where the mist meets the water, as a share of the height.
    static let horizon: CGFloat = 0.49

    let size: CGSize
    let moment: BloomMoment

    var body: some View {
        let w = size.width
        let h = size.height
        let cq = w / 100
        let b = moment.b
        // The phone layout: the flower 90cqi at 45.5%, the water under it at 71.5%.
        let fs = 90 * cq
        let fy = h * 0.455
        let wy = h * 0.715
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [
                .init(color: Color(hex: 0xDFF1EC), location: 0),
                .init(color: Color(hex: 0xD5EDE8), location: 0.48),
                .init(color: Color(hex: 0x8FD6CA), location: 0.52),
                .init(color: Color(hex: 0x5FC2B6), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            far(w: w, h: h)
            sun(w: w, h: h, cq: cq, b: b)
            mist(w: w, h: h)
            plane(w: w, h: h, fs: fs, wy: wy, b: b)
            falloff(w: w, h: h)
            halo(w: w, fs: fs, fy: fy, b: b)
            flower(w: w, cq: cq, fs: fs, fy: fy, b: b)
            wisp(w: w, h: h, wy: wy, b: b)
            petal(.a, w: w, h: h, cq: cq, b: b)
            petal(.b, w: w, h: h, cq: cq, b: b)
            petal(.c, w: w, h: h, cq: cq, b: b)
            BloomGrain.tile
                .resizable(resizingMode: .tile)
                .frame(width: w, height: h)
                .opacity(0.2)
                .blendMode(.softLight)
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
    }

    // MARK: Far

    /// The far plate: mist over still water, in a box 6% bigger than the screen; fades in over 1.6s.
    private func far(w: CGFloat, h: CGFloat) -> some View {
        Image("BloomWater")
            .resizable()
            .scaledToFill()
            .frame(width: w * 1.12, height: h * 1.12)
            .clipped()
            .offset(x: -0.06 * w, y: -0.06 * h)
            .opacity(moment.entrance.map { SceneCurve.easeOut(min(1, $0 / 1.6)) } ?? 1)
    }

    /// The low sun, 62cqi at 20% / 14%: a little brighter as the breath fills.
    private func sun(w: CGFloat, h: CGFloat, cq: CGFloat, b: Double) -> some View {
        let r = 31 * cq
        return RadialGradient(stops: [
            .init(color: rgba(255, 252, 240, 0.95), location: 0),
            .init(color: rgba(255, 250, 236, 0.45), location: 0.22),
            .init(color: rgba(255, 255, 255, 0), location: 0.68),
        ], center: .center, startRadius: 0, endRadius: r)
        .frame(width: r * 2, height: r * 2)
        .opacity(0.5 + b * 0.4)
        .offset(x: w * 0.2 - r, y: h * 0.14 - r)
    }

    /// The mist on the horizon: three white blobs, blurred, drifting −6% to 7% and back over 52s each way.
    private func mist(w: CGFloat, h: CGFloat) -> some View {
        let bw = w * 1.6
        let bh = h * 0.24
        let drift = moment.t.map { -0.06 + 0.13 * SceneCurve.alternate($0, period: 52) } ?? 0
        return ZStack(alignment: .topLeading) {
            blob(rgba(255, 255, 255, 0.9), at: (0.18, 0.56), radii: (0.22, 0.46), stop: 0.72, box: CGSize(width: bw, height: bh))
            blob(rgba(244, 253, 250, 0.85), at: (0.52, 0.5), radii: (0.3, 0.4), stop: 0.74, box: CGSize(width: bw, height: bh))
            blob(rgba(255, 255, 255, 0.8), at: (0.84, 0.58), radii: (0.2, 0.5), stop: 0.72, box: CGSize(width: bw, height: bh))
        }
        .frame(width: bw, height: bh, alignment: .topLeading)
        .blur(radius: 14)
        .offset(x: -0.3 * w + bw * drift, y: h * (Self.horizon - 0.13))
    }

    /// One `radial-gradient(rx ry at x y, colour, transparent stop)` of a mist band, in shares of its box.
    private func blob(_ color: Color, at: (Double, Double), radii: (Double, Double), stop: Double, box: CGSize) -> some View {
        EllipseGradient(stops: [
            .init(color: color, location: 0),
            .init(color: color.opacity(0), location: stop),
        ], center: CGPoint(x: box.width * at.0, y: box.height * at.1), radii: CGSize(width: box.width * radii.0, height: box.height * radii.1))
        .frame(width: box.width, height: box.height)
    }

    // MARK: The water plane

    private func plane(w: CGFloat, h: CGFloat, fs: CGFloat, wy: CGFloat, b: Double) -> some View {
        ZStack(alignment: .topLeading) {
            BloomWaterCanvas(moment: moment, anchor: CGPoint(x: w / 2, y: wy))
                .frame(width: w, height: h)
            // The flower's shadow on the water: fades and shrinks as it opens.
            EllipseGradient(stops: [
                .init(color: rgba(10, 78, 80, 0.5), location: 0),
                .init(color: rgba(10, 78, 80, 0.22), location: 0.55),
                .init(color: rgba(10, 78, 80, 0), location: 1),
            ], center: CGPoint(x: fs * 0.41, y: fs * 0.06), radii: CGSize(width: fs * 0.41, height: fs * 0.06))
            .frame(width: fs * 0.82, height: fs * 0.12)
            .offset(x: fs * 0.82 * 0.03)
            .scaleEffect(1.06 - b * 0.16)
            .opacity(0.95 - b * 0.5)
            .offset(x: w / 2 - fs * 0.39, y: wy - fs * 0.06)
            // The pool of coral light it throws as it opens.
            EllipseGradient(stops: [
                .init(color: rgba(255, 146, 122, 0.9), location: 0),
                .init(color: rgba(255, 188, 164, 0.5), location: 0.38),
                .init(color: rgba(214, 255, 240, 0.24), location: 0.62),
                .init(color: rgba(255, 255, 255, 0), location: 1),
            ], center: CGPoint(x: fs * 0.75, y: fs * 0.13), radii: CGSize(width: fs * 0.75, height: fs * 0.13))
            .frame(width: fs * 1.5, height: fs * 0.26)
            .scaleEffect(0.62 + b * 0.46)
            .opacity(0.1 + b * 0.9)
            .blendMode(.screen)
            .offset(x: w / 2 - fs * 0.75, y: wy - fs * 0.13)
            // Its reflection: the flower flipped and squashed to 30% from its foot, blurred, fading downward.
            Image("BloomForm")
                .resizable()
                .frame(width: fs, height: fs)
                .mask(LinearGradient(stops: [
                    .init(color: .black.opacity(0), location: 0.3),
                    .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .saturation(1.1)
                .blur(radius: 5)
                .scaleEffect(x: 0.92 + b * 0.1, y: -0.3, anchor: .bottom)
                .opacity(0.34 + b * 0.22)
                .offset(x: w / 2 - fs * 0.5, y: wy - fs * 1.02)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    /// Falloff, multiplied: the light comes from the upper left, so the water deepens toward the near corners.
    private func falloff(w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            EllipseGradient(stops: [
                .init(color: rgba(40, 150, 146, 0), location: 0.52),
                .init(color: rgba(40, 150, 146, 0.5), location: 1),
            ], center: CGPoint(x: w * 0.2, y: h * 0.06), radii: CGSize(width: w * 1.3, height: h * 1.1))
            LinearGradient(stops: [
                .init(color: rgba(34, 140, 138, 0.42), location: 0),
                .init(color: rgba(34, 140, 138, 0), location: 0.26),
            ], startPoint: .bottom, endPoint: .top)
        }
        .frame(width: w, height: h)
        .compositingGroup()
        .blendMode(.multiply)
    }

    // MARK: The subject

    /// The warm halo behind the flower, 170% of it.
    private func halo(w: CGFloat, fs: CGFloat, fy: CGFloat, b: Double) -> some View {
        let r = fs * 0.85
        return RadialGradient(stops: [
            .init(color: rgba(255, 214, 196, 0.85), location: 0),
            .init(color: rgba(255, 244, 236, 0.5), location: 0.38),
            .init(color: rgba(255, 255, 255, 0), location: 0.72),
        ], center: .center, startRadius: 0, endRadius: r)
        .frame(width: r * 2, height: r * 2)
        .scaleEffect(0.8 + b * 0.28)
        .opacity(0.3 + b * 0.7)
        .offset(x: w / 2 - r, y: fy - r)
    }

    /// The flower: `scale(.9 + b·.12) rotate(b·5° − 2°)`, rising 1.2cqi as it fills, a little richer when full, a
    /// coral core showing only through the glass. Resolves from a 20pt blur over 2.2s when the scene opens.
    private func flower(w: CGFloat, cq: CGFloat, fs: CGFloat, fy: CGFloat, b: Double) -> some View {
        let enter = moment.entrance.map { SceneCurve.bezier(0.2, 0.8, 0.2, 1, min(1, $0 / 2.2)) } ?? 1
        return ZStack {
            Image("BloomForm")
                .resizable()
                .saturation(0.9 + b * 0.22)
                .brightness(-0.03 + b * 0.06)
                .shadow(color: .white.opacity(0.55), radius: 0.7 * cq)
                .shadow(color: rgba(12, 84, 84, 0.2), radius: 1.2 * cq, y: 1.6 * cq)
            EllipseGradient(stops: [
                .init(color: rgba(255, 128, 96, 0.95), location: 0),
                .init(color: rgba(255, 180, 150, 0.5), location: 0.34),
                .init(color: rgba(255, 255, 255, 0), location: 0.62),
            ], center: CGPoint(x: fs * 0.51, y: fs * 0.47), radii: CGSize(width: fs * 0.49, height: fs * 0.47))
            .mask { Image("BloomForm").resizable() }
            .scaleEffect(0.8 + b * 0.2)
            .opacity(b * 0.55)
            .blendMode(.screen)
        }
        .frame(width: fs, height: fs)
        .compositingGroup()
        .rotationEffect(.degrees(b * 5 - 2))
        .scaleEffect(0.9 + b * 0.12)
        .offset(y: -b * 1.2 * cq)
        .blur(radius: 20 * (1 - enter))
        .opacity(enter)
        .offset(x: w / 2 - fs / 2, y: fy - fs / 2)
    }

    /// A wisp of mist across the flower's foot, taking a little of its colour; drifts the other way over 38s.
    private func wisp(w: CGFloat, h: CGFloat, wy: CGFloat, b: Double) -> some View {
        let bw = w * 1.6
        let bh = h * 0.18
        let drift = moment.t.map { -0.06 + 0.13 * SceneCurve.alternate($0, period: 38, reverse: true) } ?? 0
        return ZStack(alignment: .topLeading) {
            blob(rgba(255, 255, 255, 0.7), at: (0.3, 0.5), radii: (0.18, 0.48), stop: 0.72, box: CGSize(width: bw, height: bh))
            blob(rgba(255, 236, 226, 0.62), at: (0.55, 0.56), radii: (0.24, 0.44), stop: 0.72, box: CGSize(width: bw, height: bh))
            blob(rgba(255, 255, 255, 0.6), at: (0.78, 0.46), radii: (0.16, 0.5), stop: 0.72, box: CGSize(width: bw, height: bh))
        }
        .frame(width: bw, height: bh, alignment: .topLeading)
        .blur(radius: 16)
        .opacity(0.5 + b * 0.3)
        .offset(x: -0.3 * w + bw * drift, y: wy - h * 0.15)
    }

    // MARK: Near the lens

    /// The three loose petals cut from one picture (phone sizes): each softer the closer it is, floating and turning.
    private enum Petal {
        case a, b, c
    }

    private func petal(_ which: Petal, w: CGFloat, h: CGFloat, cq: CGFloat, b: Double) -> some View {
        // left, top, width, aspect, background-size, background-position, blur, rotation, turn, drift, period, lum.
        let spec: (x: CGFloat, y: CGFloat, width: CGFloat, aspect: CGFloat, size: CGFloat, pos: (CGFloat, CGFloat), blur: CGFloat, r: Double, dr: Double, dx: CGFloat, dy: CGFloat, period: Double, lum: Double)
        switch which {
        case .a:
            spec = (w * 0.74, h * 0.66, 15 * cq, 46 / 35, 2.174, (0.074, 0.046), 0.6, -24, 12, -1 * cq, -1.6 * cq, 14, 1.1)
        case .b:
            spec = (w + 22 * cq - 50 * cq, h * 0.21, 50 * cq, 56 / 40, 1.786, (0.977, 0.5), 4, -14, -6, -1.6 * cq, 2.4 * cq, 21, 1.04)
        case .c:
            spec = (-17 * cq, h * 0.6, 40 * cq, 49 / 30, 2.04, (0.098, 0.971), 3, 38, 7, 1.2 * cq, -2.2 * cq, 17, 1.08)
        }
        let ph = spec.width / spec.aspect
        // The picture is square: background-size sets its width, background-position where it sits.
        let side = spec.width * spec.size
        let k = moment.t.map { SceneCurve.alternate($0, period: spec.period) } ?? 0
        return Image("BloomPetals")
            .resizable()
            .frame(width: side, height: side)
            .offset(x: (spec.width - side) * spec.pos.0, y: (ph - side) * spec.pos.1)
            .frame(width: spec.width, height: ph, alignment: .topLeading)
            .clipped()
            .blur(radius: spec.blur)
            .brightness(spec.lum + b * 0.06 - 1)
            .shadow(color: rgba(12, 84, 84, 0.14), radius: 0.7 * cq, y: 0.8 * cq)
            .rotationEffect(.degrees(spec.r + spec.dr * k))
            .offset(x: spec.dx * k, y: spec.dy * k)
            .offset(x: spec.x, y: spec.y)
    }
}

/// The water's surface, drawn each frame below the horizon: 110 seeded glints, twinkling, strongest in the sun's
/// path and taking the flower's colour under it as it opens; and the rings, flattened by the low camera, the near arc
/// bright, a thin teal trough outside it.
private struct BloomWaterCanvas: View {
    let moment: BloomMoment
    let anchor: CGPoint

    var body: some View {
        Canvas { context, size in
            Self.paint(&context, size: size, moment: moment, anchor: anchor)
        }
    }

    private struct Glint: Sendable {
        let x: Double
        let d: Double
        let s: Double
        let p: Double
        let v: Double
    }

    /// Seeded as on the web (seed 5, ×16807 mod 2³¹−1), so the same water every time.
    private static let glints: [Glint] = {
        var seed: Double = 5
        func rnd() -> Double {
            seed = (seed * 16807).truncatingRemainder(dividingBy: 2147483647)
            return seed / 2147483647
        }
        return (0..<110).map { _ in
            let x = rnd()
            let d = rnd()
            let s = 0.5 + rnd()
            let p = rnd() * 6.283
            let v = 0.5 + rnd() * 1.3
            return Glint(x: x, d: d, s: s, p: p, v: v)
        }
    }()

    static func paint(_ context: inout GraphicsContext, size: CGSize, moment: BloomMoment, anchor: CGPoint) {
        let w = Double(size.width)
        let h = Double(size.height)
        let hz = h * Double(BloomFrame.horizon)
        let ax = Double(anchor.x)
        let ay = Double(anchor.y)
        let still = moment.t == nil
        let t = moment.now
        let v = moment.b
        var c = context
        c.clip(to: Path(CGRect(x: 0, y: hz + 2, width: w, height: h - hz)))
        for g in glints {
            let y = hz + (0.02 + pow(g.d, 1.7) * 0.98) * (h - hz)
            let x = g.x * w
            let tw = still ? 0.45 : pow(max(0, sin(t * g.v + g.p)), 3)
            let sun = exp(-pow((g.x - 0.2) / 0.085, 2))
            let mine = exp(-pow((x - ax) / (w * 0.11 + 60), 2)) * exp(-pow((y - ay) / (h * 0.11), 2))
            let gw = (3 + g.d * 26) * g.s
            let gh = 0.7 + g.d * 1.3
            let a = tw * (0.16 + sun * 0.7)
            if a > 0.02 {
                c.fill(Path(ellipseIn: CGRect(x: x - gw, y: y - gh, width: gw * 2, height: gh * 2)), with: .color(.white.opacity(min(1, a))))
            }
            let coral = mine * v * (0.35 + tw * 0.65)
            if coral > 0.03 {
                c.fill(Path(ellipseIn: CGRect(x: x - gw * 1.3, y: y - gh * 1.2, width: gw * 2.6, height: gh * 2.4)), with: .color(Color(hex: 0xFFC2AD).opacity(min(1, coral))))
            }
        }
        for r in moment.rings {
            let age = (t - r.born) / r.life
            guard age >= 0, age < 1 else { continue }
            let cx = r.breath ? ax : r.x
            let cy = r.breath ? ay : r.y
            let near = max(0.12, (cy - hz) / (h - hz))
            let rx = 16 * near + (1 - pow(1 - age, 2.2)) * r.reach * max(w, 720) * (0.35 + near * 0.65)
            let ry = rx * (0.1 + near * 0.1)
            let a = pow(1 - age, 1.7) * min(1, age * 9) * r.gain
            let ellipse = Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
            let shine = Gradient(colors: [.white.opacity(a * 0.25), .white.opacity(min(1, a * 1.05))])
            c.stroke(ellipse, with: .linearGradient(shine, startPoint: CGPoint(x: cx, y: cy - ry), endPoint: CGPoint(x: cx, y: cy + ry)), lineWidth: 1 + age * 2.6 * near)
            let trough = Path(ellipseIn: CGRect(x: cx - (rx + 3 + age * 7), y: cy + 2 + age * 3 - (ry + 1.5 + age * 2), width: (rx + 3 + age * 7) * 2, height: (ry + 1.5 + age * 2) * 2))
            c.stroke(trough, with: .color(rgba(22, 110, 108, a * 0.26)), lineWidth: 1.5 + age * 4 * near)
        }
    }
}

/// The fine grain over the whole scene: a 160pt tile of noise, made once.
@MainActor enum BloomGrain {
    static let tile: Image = {
        let side = 160
        var bytes = [UInt8](repeating: 0, count: side * side)
        var seed: UInt32 = 0x9E3779B9
        for i in bytes.indices {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            bytes[i] = UInt8(truncatingIfNeeded: seed >> 24)
        }
        let image = bytes.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
            return context.makeImage()
        }
        return image.map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "circle")
    }()
}
