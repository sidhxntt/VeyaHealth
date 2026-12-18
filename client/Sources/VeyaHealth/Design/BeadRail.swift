import SwiftUI

// Construct Design · bead-rail, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=bead-rail
//
// A quantity counted the old way: beads on a rail, the ones on the left are the number. Slide one across and it
// takes every bead in its path with it; let go and it leaves with the speed of your hand, knocks into the others
// and passes the blow along; beads let go short of the middle slide back home. The design's physics are kept
// exactly (a pull of 1500 px/s² toward the nearer end, friction 3/s, four sub-steps a frame, the held bead winning
// every collision, a real knock bouncing at 0.34, the ends returning 0.26 of a hard hit, a release capped at
// 2800 px/s, the hand's speed smoothed 0.55 / 0.45) and its clack (`BoardSound.beadClack`, not under 110 px/s,
// at most every 34 ms). First used for Profile › Daily goals › Glass sizes on Water (7 Dec). Its idle play and
// keys are left out: VoiceOver adjusts it a bead at a time. Reduce Motion: beads set from outside move at once;
// dragging still works by hand.

/// The rail's physics, stepped by the view's timeline while anything moves or is held.
@MainActor @Observable
final class BeadRailMotion {
    static let bead: Double = 22 // one bead and the hair of air beside it
    static let pull: Double = 1500 // the rail leans a bead toward the nearer end, px/s²
    static let rub: Double = 3 // friction, 1/s

    @ObservationIgnored private(set) var x: [Double] = []
    @ObservationIgnored private var v: [Double] = []
    @ObservationIgnored private var last: Double = 0
    @ObservationIgnored private(set) var count = 0
    /// The bead being held, or -1.
    @ObservationIgnored private(set) var drag = -1
    @ObservationIgnored private var grab: Double = 0
    @ObservationIgnored private var px: Double = 0
    @ObservationIgnored private var pt: Double = 0
    @ObservationIgnored private var pv: Double = 0
    @ObservationIgnored private var said: Double = 0
    /// Something is moving or held: the timeline runs.
    private(set) var running = false
    /// Bumped each frame so the beads redraw.
    private(set) var frame = 0
    /// Called when the count changes (by hand, or as the beads settle).
    @ObservationIgnored var onCount: (Int) -> Void = { _ in }
    /// Beads set from outside don't make a sound or report back.
    @ObservationIgnored private var quiet = false

    let n: Int
    /// The fewest beads that may count: let go below it and that many are flicked back across.
    let minimum: Int
    private(set) var width: Double = 296

    init(n: Int, minimum: Int = 0) {
        self.n = n
        self.minimum = minimum
    }

    private func lo(_ i: Int) -> Double { Double(i) * Self.bead }
    private func hi(_ i: Int) -> Double { width - Double(n - i) * Self.bead }
    private var gap: Double { width - Double(n) * Self.bead }

    /// Lays the beads out at rest, `count` of them on the left.
    func rest(width: Double, count: Int) {
        self.width = max(width, Double(n) * Self.bead + 40)
        self.count = max(0, min(n, count))
        x = (0..<n).map { $0 < self.count ? lo($0) : hi($0) }
        v = Array(repeating: 0, count: n)
        frame += 1
    }

    /// Moves the beads without a hand: flicks the ones that should cross (the design's `send`).
    func send(to target: Int, speed: Double, reduce: Bool) {
        let c = count
        let t = max(0, min(n, target))
        guard t != c, x.count == n, drag < 0 else { return }
        quiet = true
        if reduce {
            rest(width: width, count: t)
            return
        }
        if t > c { for i in c..<t { v[i] = -speed } } else { for i in t..<c { v[i] = speed } }
        start()
    }

    private func start() {
        if !running { last = 0 }
        running = true
    }

    // MARK: The hand

    /// A finger down at `at` (rail coordinates): picks up the bead under it, if any.
    func press(at: Double, time: Double) {
        guard x.count == n else { return }
        // A little more to hold on to than the bead itself.
        guard let i = (0..<n).first(where: { at >= x[$0] - 2 && at <= x[$0] + Self.bead + 1 }) else { return }
        quiet = false
        drag = i
        grab = at - x[i]
        px = x[i]
        pt = time
        pv = 0
        v[i] = 0
        start()
    }

    func move(to at: Double, time: Double) {
        let i = drag
        guard i >= 0 else { return }
        let nx = max(lo(i), min(hi(i), at - grab))
        let dt = max(0.001, time - pt)
        pv = pv * 0.55 + ((nx - px) / dt) * 0.45
        px = nx
        pt = time
        x[i] = nx
        v[i] = pv
        start()
    }

    /// Let go: the bead leaves with the speed of your hand.
    func release() {
        guard drag >= 0 else { return }
        v[drag] = max(-2800, min(2800, pv))
        drag = -1
        start()
    }

    private func clack(_ speed: Double) {
        let now = Date.timeIntervalSinceReferenceDate
        guard !quiet, speed >= 110, now - said >= 0.034 else { return }
        said = now
        BoardSound.beadClack(speed: speed)
    }

    // MARK: A frame

    /// One frame: four sub-steps of the design's integration, then the count read from where the beads are.
    func step(_ now: Double) {
        guard running, x.count == n else { return }
        let dt = last == 0 ? 1.0 / 60 : min(0.032, now - last)
        last = now
        let h = dt / 4
        var busy = drag >= 0
        for _ in 0..<4 {
            for i in 0..<n where i != drag {
                let home = x[i] < lo(i) + gap / 2 ? lo(i) : hi(i)
                if x[i] == home && v[i] == 0 { continue }
                v[i] += ((home < x[i] ? -Self.pull : Self.pull) - Self.rub * v[i]) * h
                x[i] += v[i] * h
            }
            // Beads can't pass through each other: the one being held wins, two free ones share the blow.
            for _ in 0..<n {
                for i in 0..<(n - 1) {
                    let over = x[i] + Self.bead - x[i + 1]
                    if over <= 0 { continue }
                    let rel = v[i] - v[i + 1]
                    if i == drag {
                        x[i + 1] = x[i] + Self.bead
                        if rel > 0 { v[i + 1] = v[i]; clack(rel) }
                    } else if i + 1 == drag {
                        x[i] = x[i + 1] - Self.bead
                        if rel > 0 { v[i] = v[i + 1]; clack(rel) }
                    } else {
                        x[i] -= over / 2
                        x[i + 1] += over / 2
                        if rel > 0 {
                            let e = rel > 90 ? 0.34 : 0 // a real knock bounces, a nudge just pushes
                            let a = v[i], b = v[i + 1]
                            v[i] = ((1 - e) * a + (1 + e) * b) / 2
                            v[i + 1] = ((1 + e) * a + (1 - e) * b) / 2
                            clack(rel)
                        }
                    }
                }
            }
            // The ends of the rail (for a bead: its own place in the packed row).
            for i in 0..<n where i != drag {
                let a = lo(i), b = hi(i)
                if x[i] <= a || x[i] >= b {
                    let wall = x[i] <= a ? a : b
                    let into = wall == a ? -v[i] : v[i]
                    x[i] = wall
                    if into > 130 { v[i] = (wall == a ? 1 : -1) * into * 0.26; clack(into) } else if into >= 0 { v[i] = 0 }
                }
                if abs(v[i]) > 2 || (x[i] != a && x[i] != b) { busy = true }
            }
        }
        let counted = (0..<n).filter { x[$0] < lo($0) + gap / 2 }.count
        if counted != count {
            count = counted
            if !quiet {
                let report = onCount
                Task { @MainActor in report(counted) }
            }
        }
        frame += 1
        if !busy {
            // Settled: stop the timeline after this frame (not while the view is being drawn).
            Task { @MainActor in
                self.running = false
                self.quiet = false
                if self.count < self.minimum { self.send(to: self.minimum, speed: 1100, reduce: false) }
            }
        }
    }

    func lit(_ i: Int) -> Bool { x.indices.contains(i) && x[i] < lo(i) + gap / 2 }
    func offset(_ i: Int) -> Double { x.indices.contains(i) ? x[i] : 0 }
    func held(_ i: Int) -> Bool { drag == i }
}

/// A rail of `count` beads showing `value`, the counted beads in `tone`; drag them to change it (`onChange`).
struct BeadRail: View {
    let value: Int
    var count = 10
    var tone: Color = Color(hex: 0x1F8A5B)
    /// What's counted, for VoiceOver ("Tea glass").
    var label = ""
    /// The fewest beads it can be set to.
    var minimum = 0
    /// How VoiceOver reads a count ("600 ml").
    var spoken: (Int) -> String = { "\($0)" }
    var onChange: (Int) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.photoTheme) private var photo
    @State private var motion: BeadRailMotion

    init(value: Int, count: Int = 10, tone: Color = Color(hex: 0x1F8A5B), label: String = "", minimum: Int = 0,
         spoken: @escaping (Int) -> String = { "\($0)" }, onChange: @escaping (Int) -> Void = { _ in }) {
        self.value = value
        self.count = count
        self.tone = tone
        self.label = label
        self.minimum = minimum
        self.spoken = spoken
        self.onChange = onChange
        _motion = State(initialValue: BeadRailMotion(n: max(2, min(13, count)), minimum: minimum))
    }

    private var ink: Color { photo?.cream ?? Theme.ink }

    var body: some View {
        GeometryReader { geo in
            let railWidth = geo.size.width - 16
            TimelineView(.animation(paused: !motion.running)) { context in
                let _ = motion.step(context.date.timeIntervalSinceReferenceDate)
                let _ = motion.frame
                ZStack(alignment: .topLeading) {
                    // The posts at each end and the rod between them.
                    Capsule().fill(ink).frame(width: 6, height: 64)
                    Capsule().fill(ink).frame(width: 6, height: 64).offset(x: geo.size.width - 6)
                    Rectangle().fill(ink.opacity(0.22)).frame(width: max(0, geo.size.width - 12), height: 3).offset(x: 6, y: 30.5)
                    ForEach(0..<motion.n, id: \.self) { i in
                        bead(lit: motion.lit(i), held: motion.held(i))
                            .offset(x: 8 + 1 + motion.offset(i), y: 7)
                    }
                }
                .frame(width: geo.size.width, height: 64, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { drag in
                        let at = drag.location.x - 8
                        let time = drag.time.timeIntervalSinceReferenceDate
                        if motion.drag < 0 {
                            motion.press(at: drag.startLocation.x - 8, time: time)
                        }
                        motion.move(to: at, time: time)
                    }
                    .onEnded { _ in motion.release() }
            )
            .onAppear {
                motion.onCount = { [minimum] in onChange(max(minimum, $0)) }
                motion.rest(width: railWidth, count: value)
            }
            .onChange(of: value) { _, new in
                if new != motion.count { motion.send(to: new, speed: 1300, reduce: reduce) }
            }
            .onChange(of: geo.size.width) { _, width in motion.rest(width: width - 16, count: motion.count) }
        }
        .frame(height: 64)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spoken(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(motion.n, value + 1))
            case .decrement: onChange(max(minimum, value - 1))
            @unknown default: break
            }
        }
    }

    /// The design's bead: a 20 × 50 pill, shaded at its sides and lit from the top, in the tone when it counts;
    /// held, its shadow grows.
    private func bead(lit: Bool, held: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(lit ? tone : (photo.map { $0.cream.opacity(0.16) } ?? .white))
            .overlay(shape.fill(LinearGradient(stops: [
                .init(color: .black.opacity(0.07), location: 0), .init(color: .clear, location: 0.3),
                .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.08), location: 1),
            ], startPoint: .leading, endPoint: .trailing)))
            .overlay(shape.fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.55), location: 0), .init(color: .clear, location: 0.34),
                .init(color: .clear, location: 0.62), .init(color: .black.opacity(0.1), location: 1),
            ], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(.black.opacity(held ? 0.12 : 0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(held ? 0.3 : 0.2), radius: held ? 8 : 5, y: held ? 6 : 4)
            .frame(width: 20, height: 50)
    }
}
