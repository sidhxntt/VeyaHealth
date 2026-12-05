import SwiftUI

// Construct Design · hub-routes, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=hub-routes
//
// A pipeline drawn as a hub: a soft rounded tile in the middle holding a mark, and four hairlines running in
// from the edges and bending at 45° into its corners. Pills sit on the lines, the inputs on the left (one
// above, up to two below) and the outputs on the right. In a cycle each line runs like a conveyor: the inputs
// shift together towards the tile, the one reaching it shrinks into the corner while a new one slides in from
// the edge, an accent comet trailing; the tile presses and its mark turns a quarter; then the outputs shift
// outwards the same way. Spacing never changes, so pills never collide and the diagram is never empty.
// Left alone it runs every few seconds while on screen. Drawn in the design's 420 × 250 box, scaled to fit.
// Veya: no footer of its own (the design's run counter and times aren't real figures here; the card under it
// gives today's own), and no tap of its own (the card opens on a tap). Reduce Motion: it stands still.

struct HubRoutes: View {
    /// Up to three labels that travel in (the first upper left). Keep the two lower ones short together.
    var inputs: [String] = ["Customer", "Bug", "Issues"]
    /// Up to three labels that travel out (the first upper right).
    var outputs: [String] = ["Code", "Commit", "PR"]
    /// The comet.
    var accent: Color = Color(hex: 0xE25A3A)
    /// Lines, nodes, pill edges and words, and the mark.
    var ink: Color = Color(hex: 0x111110)
    /// The tile and the pills' fill.
    var tile: Color = Color(hex: 0xE3E2DE)
    var pillFill: Color = Color(hex: 0xF3F2EE)
    /// A multiplier for the cycle (0.5 to 2).
    var speed: Double = 1
    var autoplay = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var motion = HubRoutesMotion()
    @State private var shown = false

    var body: some View {
        TimelineView(.animation(paused: reduce || !shown)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let frame = motion.step(now: now, speed: min(2, max(0.5, speed)), autoplay: autoplay && !reduce, pills: HubGeometry.pills(inputs: inputs, outputs: outputs))
            Canvas { context, size in
                draw(context, size: size, frame: frame)
            }
        }
        .aspectRatio(HubGeometry.w / HubGeometry.h, contentMode: .fit)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { shown = true }
        .onDisappear { shown = false }
        .onScrollVisibilityChange(threshold: 0.01) { shown = $0 }
    }

    private func draw(_ base: GraphicsContext, size: CGSize, frame f: HubRoutesMotion.Frame) {
        var ctx = base
        let k = min(size.width / HubGeometry.w, size.height / HubGeometry.h)
        ctx.translateBy(x: (size.width - HubGeometry.w * k) / 2, y: (size.height - HubGeometry.h * k) / 2)
        ctx.scaleBy(x: k, y: k)
        let routes = HubGeometry.routes

        // The four hairlines, and the comets running along them.
        for r in routes {
            ctx.stroke(r.path, with: .color(ink.opacity(0.35)), lineWidth: 1)
        }
        for (q, r) in routes.enumerated() {
            guard let lead = f.lead[q] else { continue }
            let from: CGFloat = q % 2 == 1 ? lead - 34 : lead
            let a = max(0, from) / r.length, b = min(r.length, from + 34) / r.length
            guard b > a else { continue }
            ctx.stroke(r.path.trimmedPath(from: a, to: b), with: .color(accent), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
        for q in 0..<4 {
            let p = HubGeometry.flip(q, CGPoint(x: HubGeometry.xb - 8, y: HubGeometry.up))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.6, y: p.y - 2.6, width: 5.2, height: 5.2)), with: .color(ink))
        }

        // The tile, its inner plate (pressed as the mark turns) and the mark.
        let t = HubGeometry.t, half = t / 2, cx = HubGeometry.cx, cy = HubGeometry.cy
        let tileRect = CGRect(x: cx - half, y: cy - half, width: t, height: t)
        ctx.fill(Path(roundedRect: tileRect, cornerRadius: t * 0.16, style: .continuous), with: .color(tile))
        var inner = ctx
        inner.translateBy(x: cx, y: cy)
        inner.scaleBy(x: f.press, y: f.press)
        let plate = CGRect(x: -t * 0.4, y: -t * 0.4, width: t * 0.8, height: t * 0.8)
        inner.fill(Path(roundedRect: plate, cornerRadius: t * 0.11, style: .continuous), with: .color(pillFill.opacity(0.22)))
        inner.stroke(Path(roundedRect: plate, cornerRadius: t * 0.11, style: .continuous), with: .color(.white.opacity(0.4)), lineWidth: 0.8)
        inner.rotate(by: .degrees(f.turn))
        let s = t * 0.4
        inner.translateBy(x: -s / 2, y: -s / 2)
        inner.scaleBy(x: s / 24, y: s / 24)
        for r in [CGRect(x: 5, y: 2.5, width: 9, height: 6), CGRect(x: 15.5, y: 5, width: 6, height: 9),
                  CGRect(x: 10, y: 15.5, width: 9, height: 6), CGRect(x: 2.5, y: 10, width: 6, height: 9)] {
            inner.fill(Path(roundedRect: r, cornerRadius: 2, style: .continuous), with: .color(ink))
        }

        // The pills.
        for (index, pill) in HubGeometry.pills(inputs: inputs, outputs: outputs).enumerated() {
            let pose = f.pills.indices.contains(index) ? f.pills[index] : HubRoutesMotion.PillPose(u: pill.u, scale: 1, opacity: 1)
            let p = HubGeometry.at(routes[pill.q], pose.u)
            let w = HubGeometry.pillWidth(pill.label)
            var c = ctx
            c.translateBy(x: p.x, y: p.y)
            c.scaleBy(x: pose.scale, y: pose.scale)
            c.opacity = pose.opacity
            let rect = CGRect(x: -w / 2, y: -HubGeometry.ph / 2, width: w, height: HubGeometry.ph)
            let shape = Path(roundedRect: rect, cornerRadius: HubGeometry.ph / 2, style: .continuous)
            c.fill(shape, with: .color(pillFill))
            c.stroke(shape, with: .color(ink.opacity(0.3)), lineWidth: 0.8)
            c.draw(Text(pill.label).font(Typography.caption).foregroundStyle(ink), at: .zero, anchor: .center)
        }
    }
}

/// The design's geometry, in its 420 × 250 box.
enum HubGeometry {
    static let w: CGFloat = 420
    static let h: CGFloat = 250
    static let cx: CGFloat = 210
    static let cy: CGFloat = 125
    static let t: CGFloat = 92
    static let up: CGFloat = 40
    static let x0: CGFloat = 6
    static let fs: CGFloat = 11
    static let ph: CGFloat = 22
    static let corner = CGPoint(x: cx - t / 2 + t * 0.05, y: cy - t / 2 + t * 0.05)
    static let dd: CGFloat = corner.y - up
    static let xb: CGFloat = corner.x - dd * 1.05

    struct Route {
        let path: Path
        let pts: [CGPoint]
        let len: [CGFloat]
        var length: CGFloat { len.last ?? 0 }
        let curve: CGFloat
    }

    static func flip(_ q: Int, _ p: CGPoint) -> CGPoint {
        CGPoint(x: q % 2 == 1 ? 2 * cx - p.x : p.x, y: q > 1 ? 2 * cy - p.y : p.y)
    }

    static let routes: [Route] = (0..<4).map(route)

    private static func route(_ q: Int) -> Route {
        let c1 = CGPoint(x: corner.x - dd * 0.45, y: corner.y - dd * 0.45)
        let c2 = CGPoint(x: xb + dd * 0.45, y: up)
        let end = CGPoint(x: xb, y: up)
        var pts: [CGPoint] = []
        for i in 0...28 {
            let t = CGFloat(i) / 28, u = 1 - t
            let x = u * u * u * corner.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * end.x
            let y = u * u * u * corner.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * end.y
            pts.append(CGPoint(x: x, y: y))
        }
        pts.append(CGPoint(x: x0, y: up))
        var len: [CGFloat] = [0]
        for i in 1..<pts.count { len.append(len[i - 1] + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)) }
        var path = Path()
        path.move(to: flip(q, corner))
        path.addCurve(to: flip(q, end), control1: flip(q, c1), control2: flip(q, c2))
        path.addLine(to: flip(q, CGPoint(x: x0, y: up)))
        return Route(path: path, pts: pts.map { flip(q, $0) }, len: len, curve: len[28])
    }

    /// A point `u` along a route, from the tile's corner out; past the end it keeps going in the same direction.
    static func at(_ r: Route, _ u: CGFloat) -> CGPoint {
        if u > r.length {
            let a = r.pts[r.pts.count - 2], b = r.pts[r.pts.count - 1]
            let k = (u - r.length) / max(0.001, hypot(b.x - a.x, b.y - a.y))
            return CGPoint(x: b.x + (b.x - a.x) * k, y: b.y + (b.y - a.y) * k)
        }
        let s = max(0, u)
        var i = 1
        while i < r.len.count - 1 && r.len[i] < s { i += 1 }
        let a = r.pts[i - 1], b = r.pts[i]
        let f = (s - r.len[i - 1]) / max(0.001, r.len[i] - r.len[i - 1])
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    static func pillWidth(_ s: String) -> CGFloat { CGFloat(s.count) * fs * 0.6 + 20 }

    struct Pill {
        let label: String
        let q: Int
        let u: CGFloat
    }

    /// One pill on the upper line, the rest on the lower one, packed towards the bend; outputs mirrored.
    static func pills(inputs: [String], outputs: [String]) -> [Pill] {
        place(Array(inputs.prefix(3)), mirrored: false) + place(Array(outputs.prefix(3)), mirrored: true).map { Pill(label: $0.label, q: $0.q + 1, u: $0.u) }
    }

    private static func place(_ labels: [String], mirrored: Bool) -> [Pill] {
        var out: [Pill] = []
        if let first = labels.first { out.append(Pill(label: first, q: 0, u: routes[0].curve + (xb - x0) * 0.48)) }
        var edge: CGFloat = 8
        let lower = Array(labels.dropFirst().prefix(2))
        for label in (mirrored ? lower : lower.reversed()) {
            let w = pillWidth(label)
            out.append(Pill(label: label, q: 2, u: routes[2].curve + edge + w / 2))
            edge += w + 5
        }
        return out
    }
}

/// The cycle, frame by frame. A plain class: the timeline redraws it.
@MainActor
final class HubRoutesMotion {
    struct PillPose {
        var u: CGFloat
        var scale: CGFloat
        var opacity: Double
    }

    struct Frame {
        var pills: [PillPose]
        var lead: [CGFloat?]
        var turn: Double
        var press: CGFloat
    }

    private var cycleStart: Double?
    private var nextRun: Double?
    private var turns = 0
    private var spunAt: Double?
    private var hitAt: Double?
    private var releasedAt: Double?
    private var spun = false

    private static let end: Double = 3500

    func step(now: Double, speed: Double, autoplay: Bool, pills: [HubGeometry.Pill]) -> Frame {
        if nextRun == nil { nextRun = now + 0.9 / speed }
        if cycleStart == nil, autoplay, let next = nextRun, now >= next {
            cycleStart = now
            spun = false
        }
        var e: Double = -1
        if let start = cycleStart { e = (now - start) * 1000 * speed }
        if e >= Self.end {
            cycleStart = nil
            nextRun = now + 2.6 / speed
            e = -1
        }
        if e > 1150, !spun {
            spun = true
            turns += 1
            spunAt = now
            hitAt = now
            releasedAt = nil
        }
        if e > 1500, releasedAt == nil, hitAt != nil { releasedAt = now }

        // The mark turns a quarter on (.3, 1.35, .45, 1) over 0.8s.
        var turn = Double(turns) * 90
        if let at = spunAt {
            let x = min(1, (now - at) / 0.8)
            turn = Double(turns - 1) * 90 + 90 * cubicBezier(0.3, 1.35, 0.45, 1, x)
        }
        // The plate presses to 95% and back, on (.3, 1.5, .5, 1) over 0.35s each way.
        var press: CGFloat = 1
        if let hit = hitAt {
            let down = cubicBezier(0.3, 1.5, 0.5, 1, min(1, (now - hit) / 0.35))
            if let release = releasedAt {
                let up = cubicBezier(0.3, 1.5, 0.5, 1, min(1, (now - release) / 0.35))
                press = 1 - 0.05 * CGFloat(down * (1 - up))
                if up >= 1 { hitAt = nil; releasedAt = nil }
            } else {
                press = 1 - 0.05 * CGFloat(down)
            }
        }
        // The conveyor: each line's pills shift together by one period, so spacing never changes; a pill that
        // runs into the tile (or off the end) wraps round and comes back in from the other end of its line.
        let routes = HubGeometry.routes
        let l = routes[0].length, period = l + 24
        var lead: [CGFloat?] = [nil, nil, nil, nil]
        let poses: [PillPose] = pills.map { p in
            guard e >= 0 else { return PillPose(u: p.u, scale: 1, opacity: 1) }
            let lag: Double = p.q > 1 ? 180 : 0
            let into = p.q % 2 == 0
            let a = min(1, max(0, (e - (into ? 0 : 1000) - lag) / 2300))
            let shift = period * CGFloat(Self.ease(a))
            var u = into ? p.u - shift : p.u + shift
            if u < -12 { u += period }
            if u > l + 12 { u -= period }
            let moving = a > 0 && a < 1
            guard moving else { return PillPose(u: p.u, scale: 1, opacity: 1) }
            if u > 0, lead[p.q] == nil || u < lead[p.q]! { lead[p.q] = u }
            let o = Double(min(1, max(0, u / 26)) * min(1, max(0, (l + 8 - u) / 26)))
            let sc = 0.55 + 0.45 * min(1, max(0, u / 50))
            return PillPose(u: u, scale: sc, opacity: o)
        }
        return Frame(pills: poses, lead: lead, turn: turn, press: press)
    }

    private static func ease(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// The design's cubic-bezier timing, solved for x.
    private func cubicBezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        var s = x
        for _ in 0..<8 {
            let u = 1 - s
            let bx = 3 * u * u * s * x1 + 3 * u * s * s * x2 + s * s * s - x
            let dx = 3 * u * u * x1 + 6 * u * s * (x2 - x1) + 3 * s * s * (1 - x2)
            if abs(dx) < 1e-6 { break }
            s = min(1, max(0, s - bx / dx))
        }
        let u = 1 - s
        return 3 * u * u * s * y1 + 3 * u * s * s * y2 + s * s * s
    }
}
