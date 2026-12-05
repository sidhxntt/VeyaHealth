import SwiftUI

// Construct Design · venn-benefits, its Venn circles only, ported to SwiftUI. Its motion is tuned by hand:
// leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=venn-benefits
//
// Thin light circles on a ring, each passing through the middle, so they all meet there. They draw themselves
// in on arrival one after another (1.5s each, 0.2s apart), then breathe very slightly (2.8% over 6.4s). A
// highlight walks from circle to circle by itself: that circle fills with a soft light, a small glint travels
// round its edge (7s a turn) and its line brightens while the others settle back. Drawn in the design's
// 400 × 300 box, scaled to fit. Reduce Motion: drawn already, nothing breathes, travels or walks.

struct VennRings: View {
    /// How many circles, 2 to 6.
    var count = 4
    /// The lines, the glint and the light inside the lit circle.
    var tint: Color = Color(hex: 0xFFF6EC)
    /// Seconds the highlight rests on each circle (1.2 to 8).
    var pace: Double = 2.6
    var autoplay = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var motion = VennRingsMotion()
    @State private var lit = 0
    @State private var shown = false

    private static let w: CGFloat = 400
    private static let h: CGFloat = 300

    var body: some View {
        TimelineView(.animation(paused: reduce || !shown)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let n = min(6, max(2, count))
            let state = motion.step(now: now, count: n, lit: lit % n, still: reduce)
            Canvas { context, size in
                draw(context, size: size, n: n, state: state, now: now)
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { shown = true }
        .onDisappear { shown = false }
        .onScrollVisibilityChange(threshold: 0.01) { shown = $0 }
        .task(id: [shown, reduce, autoplay].map { $0 ? 1 : 0 } + [count]) {
            guard shown, autoplay, !reduce, count >= 2 else { return }
            let rest = min(8, max(1.2, pace))
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(rest))
                if Task.isCancelled { return }
                lit = (lit + 1) % min(6, max(2, count))
            }
        }
    }

    /// Circles on a ring, each passing through the middle, the group fitted into the box.
    private static func layout(_ n: Int) -> [(x: CGFloat, y: CGFloat, r: CGFloat)] {
        let a0: Double = n == 2 ? .pi : -.pi / 2
        let unit: [(Double, Double)] = (0..<n).map { i in
            let a = a0 + Double(i) * 2 * .pi / Double(n)
            return (cos(a) * 0.97, sin(a) * 0.97)
        }
        let xs = unit.map(\.0), ys = unit.map(\.1)
        let bw = (xs.max() ?? 0) - (xs.min() ?? 0) + 2
        let bh = (ys.max() ?? 0) - (ys.min() ?? 0) + 2
        let r: Double = min((Double(w) - 96) / bw, (Double(h) - 82) / bh)
        let ox: Double = Double(w) / 2 - (((xs.max() ?? 0) + (xs.min() ?? 0)) / 2) * r
        let oy: Double = Double(h) / 2 - (((ys.max() ?? 0) + (ys.min() ?? 0)) / 2) * r
        return unit.map { (CGFloat(ox + $0.0 * r), CGFloat(oy + $0.1 * r), CGFloat(r)) }
    }

    private func draw(_ base: GraphicsContext, size: CGSize, n: Int, state: VennRingsMotion.State, now: Double) {
        var ctx = base
        let k = min(size.width / Self.w, size.height / Self.h)
        ctx.translateBy(x: (size.width - Self.w * k) / 2, y: (size.height - Self.h * k) / 2)
        ctx.scaleBy(x: k, y: k)
        let geo = Self.layout(n)
        for (i, g) in geo.enumerated() {
            var c = ctx
            // Breathing: 1 → 1.028 → 1 over 6.4s, each circle 1.6s behind the one before.
            let breath: CGFloat = reduce ? 1 : 1 + 0.014 * CGFloat(1 - cos((now + Double(i) * 1.6) / 6.4 * 2 * .pi))
            c.translateBy(x: g.x, y: g.y)
            c.scaleBy(x: breath, y: breath)
            let rect = CGRect(x: -g.r, y: -g.r, width: g.r * 2, height: g.r * 2)
            // The soft light inside the lit circle.
            let fill = state.fill[i]
            if fill > 0.001 {
                var light = c
                light.opacity = fill
                light.fill(Path(ellipseIn: rect), with: .radialGradient(
                    Gradient(stops: [
                        .init(color: tint.opacity(0.34), location: 0),
                        .init(color: tint.opacity(0.12), location: 0.7),
                        .init(color: tint.opacity(0.02), location: 1),
                    ]), center: .zero, startRadius: 0, endRadius: g.r))
            }
            // The ring, drawn in from its own starting angle.
            let start = Angle.degrees(-90 + Double(i) * 47)
            var ring = Path()
            ring.addArc(center: .zero, radius: g.r, startAngle: start, endAngle: start + .degrees(360 * state.drawn[i]), clockwise: false)
            c.stroke(ring, with: .color(tint.opacity(state.ring[i])), lineWidth: 1.05)
            // The glint travelling round the lit circle's edge, 7s a turn.
            if state.orb[i] > 0.001 {
                let turn: Double = reduce ? 0 : (now / 7).truncatingRemainder(dividingBy: 1) * 2 * .pi
                let p = CGPoint(x: g.r * CGFloat(sin(turn)), y: -g.r * CGFloat(cos(turn)))
                c.fill(Path(ellipseIn: CGRect(x: p.x - 2.3, y: p.y - 2.3, width: 4.6, height: 4.6)), with: .color(.white.opacity(0.95 * state.orb[i])))
            }
        }
    }
}

/// The circles' drawing in and their light, eased frame by frame. A plain class: the timeline redraws it.
@MainActor
final class VennRingsMotion {
    struct State {
        var drawn: [Double]
        var ring: [Double]
        var fill: [Double]
        var orb: [Double]
    }

    private var start: Double?
    private var last: Double?
    private var n = 0
    private var ring: [Double] = []
    private var fill: [Double] = []
    private var orb: [Double] = []

    func step(now: Double, count: Int, lit: Int, still: Bool) -> State {
        if count != n {
            n = count
            start = nil
            ring = Array(repeating: 0.62, count: count)
            fill = Array(repeating: 0, count: count)
            orb = Array(repeating: 0, count: count)
        }
        let began = start ?? now
        start = began
        let dt: Double = still ? 10 : min(0.05, max(0, now - (last ?? now)))
        last = now
        var drawn: [Double] = []
        for i in 0..<count {
            // 1.5s on (.22, .8, .24, 1), from 0.15s, each 0.2s after the one before.
            let x = still ? 1 : min(1, max(0, (now - began - 0.15 - Double(i) * 0.2) / 1.5))
            drawn.append(1 - pow(1 - x, 3))
            let on = i == lit
            // The ring brightens over 0.5s, the light fills over 0.7s, the glint over 0.4s, once drawn.
            let ready = drawn[i] >= 0.999
            ring[i] += ((on ? 1 : 0.62) - ring[i]) * (1 - exp(-dt * 6))
            fill[i] += ((on && ready ? 1 : 0) - fill[i]) * (1 - exp(-dt * 4.3))
            orb[i] += ((on && ready ? 1 : 0) - orb[i]) * (1 - exp(-dt * 7.5))
        }
        return State(drawn: drawn, ring: ring, fill: fill, orb: orb)
    }
}
