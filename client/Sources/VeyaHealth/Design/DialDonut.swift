import SwiftUI

// Construct Design's donut chart, ported from the Finance app's `DialDonut` (ConstructCharts.swift). Its motion
// is tuned by hand: leave the physics. Only the type (Veya Health's Typography), the colours and the click's sound
// are Veya Health's. https://www.tobiadonadon.com/projects/construct/design?block=donut-chart


/// A donut you spin like a dial. No legend to read across to: the slice under the notch at the top is the one
/// you're looking at. It lights up in its colour, thickens and lifts out of the ring, and the middle rolls to its
/// amount and share. Drag the ring and it turns under your finger; let go and it keeps the speed you gave it,
/// then springs onto the nearest slice with a little overshoot. Tap a slice and the ring brings it up.
struct DialDonut: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    struct Slice: Identifiable, Equatable {
        var id: String { label }
        let label: String
        let value: Int
        let color: Color
    }

    let title: String
    let slices: [Slice]
    /// How a slice's value reads in the middle ("42 days").
    let amount: (Int) -> String
    /// Called with the index of the slice under the notch whenever it changes.
    var onSelect: ((Int) -> Void)? = nil

    @State private var rotation: Double?
    @State private var active = 0
    @State private var grab: Grab?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private struct Grab {
        var angle: Double
        var time: Date
        var velocity: Double = 0
        var moved: CGFloat = 0
        var last: CGPoint
        var handle: Bool
    }

    // The ring, in the design's own units (a 260 square), scaled to the dial.
    private static let box = 260.0
    private static let radius = 94.0
    private static let thick = 13.0
    private static let thickOn = 21.0
    private static let lift = 4.0
    private static let gap = 2.4

    private struct Arc {
        let a0: Double, a1: Double, mid: Double, start: Double, end: Double, share: Double
    }

    private var arcs: [Arc] {
        let sum = Double(max(1, slices.reduce(0) { $0 + max(0, $1.value) }))
        let spans = Self.spans(slices.map { Double(max(0, $0.value)) / sum * 360 })
        var at = 0.0
        return slices.enumerated().map { i, slice in
            let span = spans[i]
            let a0 = at
            at += span
            // Room for the lit (thicker) slice's round caps plus the gap, so no slice ever touches its neighbour.
            let pad = min(span / 2, Self.gap / 2 + Self.capOn)
            return Arc(a0: a0, a1: a0 + span, mid: a0 + span / 2, start: a0 + pad, end: a0 + span - pad, share: Double(slice.value) / sum)
        }
    }

    /// A lit slice's round cap, in degrees.
    private static let capOn = thickOn / 2 / radius * 180 / .pi

    /// The degrees each slice is drawn over. A tiny share still gets enough of the ring to show as its own
    /// rounded dash, clear of its neighbours; the big ones give up a little to make room. Shares stay true.
    private static func spans(_ raw: [Double]) -> [Double] {
        guard !raw.isEmpty else { return [] }
        let least = min(360 / Double(raw.count), 2 * capOn + gap + 1.5)
        var fixed = Set<Int>()
        var spans = raw
        while true {
            let small = spans.indices.filter { !fixed.contains($0) && spans[$0] < least }
            if small.isEmpty { break }
            fixed.formUnion(small)
            let left = max(0, 360 - Double(fixed.count) * least)
            let free = raw.indices.filter { !fixed.contains($0) }
            let freeSum = free.reduce(0) { $0 + raw[$1] }
            for i in fixed { spans[i] = least }
            for i in free { spans[i] = freeSum > 0 ? raw[i] / freeSum * left : left / Double(max(1, free.count)) }
        }
        return spans
    }

    var body: some View {
        let arcs = self.arcs
        let total = slices.reduce(0) { $0 + $1.value }
        GeometryReader { geo in
            let d = min(geo.size.width, 300)
            let s = d / Self.box
            let r = Self.radius * s
            let turn = rotation ?? -(arcs.first?.mid ?? 0)
            let cur = slices[dialSafe: active]
            ZStack {
                // The notch: whatever sits under it is the slice you're reading.
                Path { p in
                    p.move(to: CGPoint(x: d / 2 - 6.5 * s, y: 5.5 * s))
                    p.addLine(to: CGPoint(x: d / 2 + 6.5 * s, y: 5.5 * s))
                    p.addLine(to: CGPoint(x: d / 2, y: 16.5 * s))
                    p.closeSubpath()
                }
                .fill((photoTheme?.cream ?? Theme.ink))
                .frame(width: d, height: d)

                ZStack {
                    ForEach(Array(slices.enumerated()), id: \.offset) { i, slice in
                        let arc = arcs[i]
                        let on = i == active
                        let rad = (arc.mid - 90) * .pi / 180
                        Path { p in
                            p.addArc(center: CGPoint(x: d / 2, y: d / 2), radius: r,
                                     startAngle: .degrees(arc.start - 90), endAngle: .degrees(arc.end - 90), clockwise: false)
                        }
                        .stroke(on ? slice.color : (photoTheme?.cream ?? Theme.ink).opacity(0.15),
                                style: StrokeStyle(lineWidth: (on ? Self.thickOn : Self.thick) * s, lineCap: .round))
                        .offset(x: on ? cos(rad) * Self.lift * s : 0, y: on ? sin(rad) * Self.lift * s : 0)
                        .animation(reduced ? .easeOut(duration: 0.15) : .timingCurve(0.3, 1.7, 0.45, 1, duration: on ? 0.42 : 0.5), value: on)
                    }
                }
                .frame(width: d, height: d)
                .rotationEffect(.degrees(turn))

                // The middle: the lit slice's name, amount and share.
                VStack(spacing: 0.035 * d) {
                    HStack(spacing: 0.022 * d) {
                        Circle().fill(cur?.color ?? (photoTheme?.cream ?? Theme.ink)).frame(width: 0.029 * d, height: 0.029 * d)
                        // Never cut short: a long name takes a second line.
                        Text(cur?.label ?? "").lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                    }
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .id("label\(active)")
                    .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 7)))
                    Text(amount(cur?.value ?? 0))
                        .font(Typography.numeral(28))
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(value: Double(cur?.value ?? 0)))
                    Text("\(Int(((arcs[dialSafe: active]?.share ?? 0) * 100).rounded()))% of \(amount(total))")
                        .font(Typography.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .id("share\(active)")
                        .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 7)))
                }
                .frame(width: d * 0.54)
                .animation(reduced ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.4), value: active)
                .allowsHitTesting(false)
            }
            .frame(width: d, height: d)
            // Only the ring is a handle: the middle and the space around it still scroll the page.
            .contentShape(RingBand(inner: r - 36 * s, outer: r + 32 * s), eoFill: true)
            .gesture(drag(d: d, r: r, s: s, arcs: arcs))
            .frame(maxWidth: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: active)
        .onChange(of: active) { _, new in onSelect?(new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(slices[dialSafe: active].map { "\($0.label), \(amount($0.value)), \(Int(((arcs[dialSafe: active]?.share ?? 0) * 100).rounded())) percent of \(amount(total))" } ?? "")
        .accessibilityAdjustableAction { direction in
            let n = max(1, slices.count)
            switch direction {
            case .increment: go(to: (active + 1) % n, arcs: arcs)
            case .decrement: go(to: (active - 1 + n) % n, arcs: arcs)
            @unknown default: break
            }
        }
        .onChange(of: slices) { _, _ in
            active = min(active, max(0, slices.count - 1))
            rotation = nil
        }
    }

    private func angle(of point: CGPoint, d: Double) -> (deg: Double, dist: Double) {
        let dx = point.x - d / 2, dy = point.y - d / 2
        return (atan2(dx, -dy) * 180 / .pi, hypot(dx, dy))
    }

    private func slice(at turn: Double, arcs: [Arc]) -> Int {
        let a = mod(-turn, 360)
        return arcs.firstIndex { a >= $0.a0 && a < $0.a1 } ?? 0
    }

    private func drag(d: Double, r: Double, s: Double, arcs: [Arc]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let (deg, dist) = angle(of: v.location, d: d)
                guard var g = grab else {
                    grab = Grab(angle: deg, time: .now, last: v.location, handle: dist >= r - 36 * s && dist <= r + 32 * s)
                    if rotation == nil { rotation = -(arcs.first?.mid ?? 0) }
                    return
                }
                guard g.handle else { return }
                let delta = mod(deg - g.angle + 180, 360) - 180
                let now = Date.now
                let dt = max(0.001, now.timeIntervalSince(g.time))
                g.velocity = g.velocity * 0.6 + delta / dt * 0.4
                g.moved += hypot(v.location.x - g.last.x, v.location.y - g.last.y)
                g.angle = deg
                g.time = now
                g.last = v.location
                grab = g
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { rotation = (rotation ?? 0) + delta }
                let i = slice(at: rotation ?? 0, arcs: arcs)
                if i != active {
                    active = i
                    BoardSound.dial(speed: g.velocity)
                }
            }
            .onEnded { v in
                defer { grab = nil }
                guard let g = grab, g.handle else { return }
                let turn = rotation ?? 0
                if g.moved < 5 {
                    // A tap: bring the slice that was tapped up to the notch.
                    let (deg, _) = angle(of: v.location, d: d)
                    go(to: slice(at: -(deg - turn), arcs: arcs), arcs: arcs)
                    return
                }
                var speed = Date.now.timeIntervalSince(g.time) > 0.09 ? 0 : g.velocity // held still before letting go
                speed = max(-1400, min(1400, speed))
                // Where the throw would carry it, then the slice that would be on top there.
                let landing = turn + speed * 0.22
                go(to: slice(at: landing, arcs: arcs), from: landing, speed: speed, arcs: arcs)
            }
    }

    /// Brings slice i under the notch, by the shortest way round from `from`.
    private func go(to i: Int, from: Double? = nil, speed: Double = 0, arcs: [Arc]) {
        let turn = rotation ?? -(arcs.first?.mid ?? 0)
        let mid = arcs[dialSafe: i]?.mid ?? 0
        let base = from ?? turn
        let target = -mid + 360 * ((base + mid) / 360).rounded()
        active = i
        if reduced {
            rotation = target
            return
        }
        // A spring a little short of critical: it overshoots the slice once and comes back.
        let distance = target - turn
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 130, damping: 14.5,
                                           initialVelocity: abs(distance) > 0.01 ? speed / distance : 0)) {
            rotation = target
        }
    }

    private func mod(_ n: Double, _ m: Double) -> Double { (n.truncatingRemainder(dividingBy: m) + m).truncatingRemainder(dividingBy: m) }
}

/// The band the ring's handle covers: a circle with the middle cut out (fill it even-odd).
private struct RingBand: Shape {
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - outer, y: c.y - outer, width: outer * 2, height: outer * 2))
        p.addEllipse(in: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2))
        return p
    }
}

private extension Array {
    subscript(dialSafe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
