import QuartzCore
import SwiftUI
import UIKit

// Construct Design · agenda (the day drum), ported to SwiftUI as a measure dial. Its motion is tuned by
// hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=agenda
//
// The design's day is a drum: its rim carries the hours as ticks and the events as coloured bands, and it
// turns under a needle that never moves; what's under the needle is read out large above it. Drag the drum
// to wind it; throw it and it keeps your speed, ticks past each step, and springs onto the nearest one with a
// little overshoot (stiffness 120, damping 15). The needle leans with the speed, like a pawl on a ratchet,
// and kicks at every step (420 / 19). Tap the rim and that value comes up under the needle.
//
// Veya Health's version measures instead of telling the time: the rim carries centimetres (a tick a centimetre,
// a tall tick and its number every 5; 20cm across the visible rim, as the design shows 300 minutes) and the
// bands are ranges (Edit profile's waist: healthy under the heart-risk line in green, over it in orange).
// Under the needle: the value huge, the band it's in with its dot, and a line under it. The design's numbers
// are scaled from minutes to centimetres (its throw cap, 2600 minutes a second, is 173cm a second here); the
// springs, the pawl and the rim's geometry are the design's. It doesn't wind by itself (nothing is picked for
// you): until it's touched it reads "Not set" over the drum, faded. A horizontal drag turns it; a vertical one
// scrolls the page. App colours and type. Reduced motion: it jumps to the value, nothing springs.

struct MeasureBand {
    let title: String
    let from: Double
    let to: Double
    let color: Color
}

@MainActor
@Observable
final class DrumMotion {
    enum Mode { case rest, drag, spring }

    /// Bumped while it moves, so the drum and needle repaint.
    var frame: Int = 0
    /// The whole value under the needle.
    var shown: Int = 0

    @ObservationIgnored var lo: Double = 0
    @ObservationIgnored var hi: Double = 100
    @ObservationIgnored var bands: [MeasureBand] = []
    @ObservationIgnored var reduced = false
    /// The rim's width, in points.
    @ObservationIgnored var width: Double = 0
    /// Where the drum is (units), how fast it turns (units a second), where it's going.
    @ObservationIgnored private(set) var m: Double = 0
    @ObservationIgnored private var v: Double = 0
    @ObservationIgnored private var goal: Double = 0
    @ObservationIgnored private(set) var mode: Mode = .rest
    @ObservationIgnored private var k: Double = 120
    @ObservationIgnored private var c: Double = 15
    @ObservationIgnored private var quiet = true
    /// The needle's lean, degrees, and its speed.
    @ObservationIgnored private(set) var pawl: Double = 0
    @ObservationIgnored private var pawlV: Double = 0
    /// How far each band stands up (1 under the needle).
    @ObservationIgnored private(set) var grow: [Double] = []
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var running = false
    @ObservationIgnored private var dragFrom: (x: Double, m0: Double)?
    @ObservationIgnored private var trail: [(t: CFTimeInterval, m: Double)] = []
    @ObservationIgnored private let ticker = FrameTicker()

    // The rim (the design's): 104pt tall, 80° of it showing each side, 20 units across it.
    static let drumHeight: CGFloat = 104
    static let edge: Double = 80 * Double.pi / 180
    static let span: Double = 20
    static let perUnit: Double = edge / (span / 2)
    static let limit: Double = Double.pi / 2 - 0.02
    /// One step (a tick, and where a throw lands).
    static let step: Double = 1
    /// The fastest throw: the design's 2600 minutes a second, scaled from its 300 to our 20 across the rim.
    static let maxSpeed: Double = 2600 * span / 300

    var pxPerUnit: Double { width > 0 ? (width / 2 / sin(Self.edge)) * Self.perUnit : 1 }

    func band(at value: Double) -> Int? {
        bands.firstIndex { value >= $0.from && value < $0.to }
    }

    /// Puts it at a value at once (no sound, no spring).
    func place(_ value: Double) {
        m = min(hi, max(lo, value))
        goal = m
        v = 0
        mode = .rest
        shown = Int(m.rounded())
        grow = bands.indices.map { $0 == band(at: m) ? 1 : 0 }
        frame &+= 1
    }

    /// Winds to a value: the design's spring (120 / 15), or a softer one (34 / 8.6) for a quiet move.
    func go(_ value: Double, soft: Bool = false) {
        goal = min(hi, max(lo, value))
        quiet = soft
        k = soft ? 34 : 120
        c = soft ? 8.6 : 15
        mode = .spring
        kick()
    }

    // MARK: Dragging

    func dragBegan(x: Double) {
        dragFrom = (x, m)
        trail = [(CACurrentMediaTime(), m)]
        mode = .drag
        quiet = false
        v = 0
        kick()
    }

    func dragMoved(x: Double) {
        guard let from = dragFrom else { return }
        var t = from.m0 - (x - from.x) / pxPerUnit
        // Past the ends it resists.
        if t < lo { t = lo - (lo - t) * 0.3 }
        if t > hi { t = hi + (t - hi) * 0.3 }
        let now = CACurrentMediaTime()
        let prev = trail.last ?? (now, m)
        v = (t - m) / (max(0.001, now - prev.t))
        m = t
        trail.append((now, t))
        if trail.count > 8 { trail.removeFirst() }
    }

    /// The throw: the speed over the last ~90ms; it lands on the step that speed carries it to.
    func dragEnded() {
        guard dragFrom != nil else { return }
        dragFrom = nil
        let now = CACurrentMediaTime()
        guard let end = trail.last else { return }
        let start = trail.first { now - $0.t < 0.09 } ?? end
        let stale = now - end.t > 0.08
        let speed: Double = stale ? 0 : (end.m - start.m) / max(0.016, end.t - start.t)
        v = min(Self.maxSpeed, max(-Self.maxSpeed, speed))
        go(((m + v * 0.24) / Self.step).rounded() * Self.step)
    }

    /// A tap on the rim, `dx` from its middle: that value comes up under the needle.
    func tap(dx: Double) {
        let r = width / 2 / sin(Self.edge)
        let th = asin(min(1, max(-1, dx / max(r, 1))))
        quiet = false
        v = 0
        go(((m + th / Self.perUnit) / Self.step).rounded() * Self.step)
    }

    // MARK: The frame

    private func kick() {
        guard !running else { return }
        running = true
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.tick(link) }
    }

    private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Double = min(0.032, max(0.001, now - last))
        last = now
        let before = m
        var alive = false
        switch mode {
        case .spring:
            if reduced {
                m = goal
                v = 0
                mode = .rest
            } else {
                for _ in 0..<2 {
                    v += (-k * (m - goal) - c * v) * (dt / 2)
                    m += v * (dt / 2)
                }
                // The design's rest (0.04 minutes, 0.5 a second), scaled to the rim's 20 units for 300 minutes.
                if abs(m - goal) < 0.04 / 15, abs(v) < 0.5 / 15 {
                    m = goal
                    v = 0
                    mode = .rest
                } else {
                    alive = true
                }
            }
        case .drag:
            v *= 0.84
            alive = true
        case .rest:
            break
        }
        // A step went under the needle: it kicks, and ticks.
        let dir: Double = m > before ? 1 : (m < before ? -1 : 0)
        if dir != 0, floor(m / Self.step) != floor(before / Self.step) {
            pawlV -= dir * 70
            if !quiet, now - lastTick > 0.03 {
                lastTick = now
                BoardSound.drum(.tick)
            }
        }
        let cur = band(at: m)
        if let cur, cur != band(at: before), !quiet { BoardSound.drum(.band) }
        // The needle leans with the speed and springs back.
        let lean = min(13, max(-13, -v * pxPerUnit * 0.009))
        pawlV += (-420 * (pawl - lean) - 19 * pawlV) * dt
        pawl += pawlV * dt
        if abs(pawl) < 0.04, abs(pawlV) < 0.4, lean == 0 {
            pawl = 0
            pawlV = 0
        } else {
            alive = true
        }
        if grow.count != bands.count { grow = bands.indices.map { $0 == cur ? 1 : 0 } }
        for i in grow.indices {
            let on: Double = i == cur ? 1 : 0
            let g = grow[i] + (on - grow[i]) * min(1, dt * 13)
            grow[i] = abs(on - g) < 0.01 ? on : g
            if grow[i] != on { alive = true }
        }
        let whole = Int(min(hi, max(lo, m)).rounded())
        if whole != shown { shown = whole }
        frame &+= 1
        if !alive {
            running = false
            ticker.stop()
        }
    }

    func stop() {
        running = false
        ticker.stop()
    }
}

/// The measure dial: the value read out above a drum of centimetres under a fixed needle.
struct MeasureDrum: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// The value, or nil while it isn't set.
    let value: Int?
    let range: ClosedRange<Int>
    /// Where the drum rests while nothing is set.
    let resting: Int
    var unit = "cm"
    /// The small line on top ("Around the belly button").
    let caption: String
    let bands: [MeasureBand]
    /// The line under the band, for a value.
    let detail: (Int) -> String
    var ink: Color = Theme.ink
    /// On a photograph the default ink becomes its light, so the dial, its figures and words read on the dark (5 Dec).
    private var inkOn: Color { ink == Theme.ink ? (photoTheme?.cream ?? ink) : ink }
    let onChange: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = DrumMotion()
    @State private var touched = false

    private var set: Bool { value != nil || touched }

    var body: some View {
        let shown = motion.shown
        let cur = motion.band(at: Double(shown))
        VStack(spacing: 0) {
            Text(caption)
                .font(Typography.caption)
                .opacity(0.5)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(set ? "\(shown)" : "—")
                    .font(Typography.numeral(52))
                    .contentTransition(.numericText(value: Double(shown)))
                Text(unit)
                    .font(Typography.subtext)
                    .opacity(0.5)
            }
            .padding(.top, 2)
            // The band it's in, rolling up as it changes.
            ZStack {
                if set, let cur {
                    HStack(spacing: 9) {
                        Circle().fill(bands[cur].color).frame(width: 10, height: 10)
                        Text(bands[cur].title)
                    }
                    .id(cur)
                    .transition(reduced ? .opacity : .asymmetric(insertion: .offset(y: 26).combined(with: .opacity), removal: .opacity))
                } else {
                    Text("Not set").opacity(0.45).id(-1)
                }
            }
            .font(Typography.button)
            .lineLimit(1)
            .frame(height: 32)
            .clipped()
            .animation(reduced ? nil : .timingCurve(0.3, 1.45, 0.5, 1, duration: 0.42), value: set ? (cur ?? -2) : -1)
            .padding(.top, 6)
            Text(set ? detail(shown) : "Drag the dial to set it")
                .font(Typography.subtext)
                .opacity(0.55)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            drum
                .padding(.top, 30)
                .opacity(set ? 1 : 0.55)
        }
        .foregroundStyle(inkOn)
        .frame(maxWidth: .infinity)
        .onAppear {
            motion.lo = Double(range.lowerBound)
            motion.hi = Double(range.upperBound)
            motion.bands = bands
            motion.reduced = reduced
            motion.place(Double(value ?? resting))
        }
        .onDisappear { motion.stop() }
        .onChange(of: motion.shown) { _, new in
            guard touched else { return }
            onChange(new)
        }
        .onChange(of: value) { _, new in
            // Cleared from outside: back to resting, untouched.
            if new == nil {
                touched = false
                motion.place(Double(resting))
            }
        }
        .sensoryFeedback(.selection, trigger: touched ? motion.shown : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(set ? "\(shown) \(unit == "cm" ? "centimetres" : unit)\(cur.map { ", \(bands[$0].title)" } ?? "")" : "Not set")
        .accessibilityAdjustableAction { direction in
            touched = true
            let from = Double(set ? shown : resting)
            switch direction {
            case .increment: motion.go(from + 1)
            case .decrement: motion.go(from - 1)
            @unknown default: break
            }
            if !set { onChange(Int(from)) }
        }
    }

    // MARK: The drum

    private var drum: some View {
        let frame = motion.frame
        return ZStack(alignment: .top) {
            Canvas { ctx, size in
                _ = frame
                paint(&ctx, size)
            }
            .frame(height: DrumMotion.drumHeight)
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.14),
                .init(color: .black, location: 0.86),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing))
            // The needle: fixed, hung from a pin above the rim (18pt above it, 72pt long, reaching 54pt down
            // into it), leaning about the pin.
            ZStack(alignment: .top) {
                Capsule().fill(inkOn).frame(width: 2, height: 72)
                Circle().fill(inkOn).frame(width: 8, height: 8)
            }
            .frame(width: 8, height: 72)
            .rotationEffect(.degrees(motion.pawl), anchor: UnitPoint(x: 0.5, y: 4 / 72))
            .offset(y: -18)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: DrumMotion.drumHeight)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { motion.width = Double($0) }
        .coordinateSpace(.named("drum"))
        // A horizontal drag winds it (a vertical one scrolls the page); a tap brings that value up.
        .gesture(DrumPan(space: "drum") { phase, x in
            switch phase {
            case .began:
                touched = true
                motion.dragBegan(x: Double(x))
            case .changed:
                motion.dragMoved(x: Double(x))
            case .ended:
                motion.dragEnded()
                if value == nil { onChange(motion.shown) }
            }
        })
        .onTapGesture(coordinateSpace: .local) { location in
            touched = true
            motion.tap(dx: Double(location.x) - motion.width / 2)
            if value == nil { onChange(motion.shown) }
        }
    }

    private func paint(_ g: inout GraphicsContext, _ size: CGSize) {
        let w = Double(size.width)
        guard w > 0 else { return }
        let cx = w / 2
        let r = cx / sin(DrumMotion.edge)
        let m = motion.m
        // The steps: ticks that crowd together as the rim turns away.
        var t = (motion.lo / DrumMotion.step).rounded(.up) * DrumMotion.step
        while t <= motion.hi {
            let th = (t - m) * DrumMotion.perUnit
            if abs(th) <= DrumMotion.limit {
                let x = cx + r * sin(th)
                let c = cos(th)
                let major = Int(t) % 5 == 0
                let lit = pow(c, 1.4)
                let h: Double = major ? 20 : 7
                g.fill(Path(roundedRect: CGRect(x: x - 0.75, y: 26, width: 1.5, height: h), cornerRadius: 0.75),
                       with: .color(inkOn.opacity(lit * (major ? 0.85 : 0.3))))
                if major {
                    var label = g
                    label.translateBy(x: x, y: 10)
                    label.scaleBy(x: max(0.2, c), y: 1)
                    label.opacity = lit * 0.62
                    label.draw(Text("\(Int(t))").font(Typography.caption).foregroundStyle(inkOn), at: .zero, anchor: .center)
                }
            }
            t += DrumMotion.step
        }
        // The bands: ranges on the rim; the one under the needle stands taller.
        for (i, band) in motion.bands.enumerated() {
            let a = min(DrumMotion.limit, max(-DrumMotion.limit, (band.from - m) * DrumMotion.perUnit))
            let b = min(DrumMotion.limit, max(-DrumMotion.limit, (band.to - m) * DrumMotion.perUnit))
            let x0 = cx + r * sin(a) + 1.5
            let x1 = cx + r * sin(b) - 1.5
            guard x1 - x0 >= 1.5 else { continue }
            let on = motion.grow.indices.contains(i) ? motion.grow[i] : 0
            let hgt = 20 + 14 * on
            let lit = pow(cos((a + b) / 2), 1.2)
            let rect = CGRect(x: x0, y: 76 - hgt / 2, width: x1 - x0, height: hgt)
            g.fill(Path(roundedRect: rect, cornerRadius: min(8 + 4 * on, (x1 - x0) / 2)),
                   with: .color(band.color.opacity(lit * (0.8 + 0.2 * on))))
            let label = g.resolve(Text(band.title).font(Typography.caption).foregroundStyle(Self.ink(band.color)))
            if x1 - x0 > label.measure(in: CGSize(width: 1000, height: 40)).width + 12 {
                var words = g
                words.opacity = lit * (0.75 + 0.25 * on)
                words.draw(label, at: CGPoint(x: (x0 + x1) / 2, y: 76.5), anchor: .center)
            }
        }
    }

    /// White or ink, whichever reads on this colour.
    private static func ink(_ color: Color) -> Color {
        let c = UIColor(color)
        var r: CGFloat = 0
        var gr: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        c.getRed(&r, green: &gr, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * gr + 0.114 * b > 0.66 ? Theme.ink : .white
    }
}

/// A pan that only starts when it's more sideways than up and down, so the page still scrolls over the drum.
struct DrumPan: UIGestureRecognizerRepresentable {
    enum Phase { case began, changed, ended }

    var space: String
    var onChange: (Phase, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let x = context.converter.location(in: .named(space)).x
        switch recognizer.state {
        case .began: onChange(.began, x)
        case .changed: onChange(.changed, x)
        case .ended, .cancelled, .failed: onChange(.ended, x)
        default: break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
