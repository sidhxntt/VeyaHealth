import QuartzCore
import SwiftUI

// Construct Design · marble-pick, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=marble-pick
//
// A row of choices with a marble in it. Each choice is a dip in the track; the marble rolls, climbs the
// ridge between two dips and drops into the next. Carry it and let go, or flick it: a hard flick clears two
// ridges and rattles in the dip where it runs out of speed. Wherever it settles is the pick. A tap anywhere
// else on the track, or on a word, sends it there.
//
// Veya Health's version: Mind's "How are you feeling today?", the cycle log's bleeding and Edit profile's blood group. The marble takes
// the colour of the dip it's over (each mood's or flow's own colour), changing as it rolls. Nothing is picked for you:
// until you touch it, the marble waits faded in the middle dip and no word is lit. It never rolls by itself
// (the design's idle play is off). Words are Veya Health's type, each with its face. Reduced motion: the
// marble moves straight to the pick.

/// The marble's state, stepped at the screen's rate while it moves.
@MainActor @Observable
final class MarbleMotion {
    /// Along the track, 0 = the first dip.
    var x: Double = 0
    /// The dip it's over right now.
    var near: Int = 0
    /// Counts each time it comes to rest; `settledAt` is where.
    var settles: Int = 0
    var settledAt: Int = 0

    @ObservationIgnored var spacing: Double = 68
    @ObservationIgnored var count: Int = 5
    @ObservationIgnored var reduced: Bool = false
    @ObservationIgnored private var v: Double = 0
    /// A dip it's being sent to, or nil when it's free.
    @ObservationIgnored private var seek: Int?
    @ObservationIgnored private(set) var dragging: Bool = false
    @ObservationIgnored private var grab: Double = 0
    @ObservationIgnored private var px: Double = 0
    @ObservationIgnored private var pt: CFTimeInterval = 0
    @ObservationIgnored private var pv: Double = 0
    @ObservationIgnored private var moved: Bool = false
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var running: Bool = false
    private let ticker = FrameTicker()

    /// How hard a dip pulls, pt/s² at its steepest.
    private static let deep: Double = 2600
    /// How much the track slows it (1 glass … 8 felt).
    private static let grip: Double = 3
    /// The marble's radius.
    static let radius: Double = 22

    private var end: Double { Double(count - 1) * spacing }

    /// Puts it in a dip at once.
    func place(_ i: Int) {
        x = Double(i) * spacing
        v = 0
        near = i
        seek = nil
    }

    /// Sends it to a dip: a spring pulls it there, then the dip takes it.
    func go(_ i: Int) {
        // A carry that never ended (the page took the touch) mustn't hold it: sending it ends the carry.
        dragging = false
        seek = max(0, min(count - 1, i))
        run()
    }

    // The finger on the marble.
    func carry(at location: Double) {
        dragging = true
        seek = nil
        grab = location - x
        px = x
        pt = CACurrentMediaTime()
        pv = 0
        run()
    }

    func move(to location: Double) {
        guard dragging else { return }
        let nx = max(-5, min(end + 5, location - grab))
        let now = CACurrentMediaTime()
        let dt = max(0.001, now - pt)
        pv = pv * 0.55 + (nx - px) / dt * 0.45
        px = nx
        pt = now
        x = nx
    }

    /// Lets go: it leaves with the speed of your hand.
    func drop() {
        guard dragging else { return }
        dragging = false
        v = max(-2600, min(2600, pv))
        run()
    }

    func stop() {
        ticker.stop()
        running = false
    }

    private func run() {
        guard !running else { return }
        running = true
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.032, max(0, now - last))
        last = now
        if !dragging {
            if reduced, let target = seek {
                x = Double(target) * spacing
                v = 0
                seek = nil
            }
            for _ in 0..<4 {
                let h = dt / 4
                let a: Double
                if let target = seek {
                    // Sent somewhere: a spring pulls it there.
                    a = 330 * (Double(target) * spacing - x) - 25 * v
                } else {
                    // Free: it rolls downhill into the nearest dip.
                    a = -Self.deep * sin(x / spacing * .pi * 2) - Self.grip * v
                }
                v += a * h
                x += v * h
                if x < -5 {
                    x = -5
                    v = abs(v) * 0.4
                    BoardSound.marble(.wall)
                }
                if x > end + 5 {
                    x = end + 5
                    v = -abs(v) * 0.4
                    BoardSound.marble(.wall)
                }
            }
            // Close: let the dip take it.
            if let target = seek, abs(Double(target) * spacing - x) < spacing * 0.3, abs(v) < 260 { seek = nil }
        }
        let at = max(0, min(count - 1, Int((x / spacing).rounded())))
        if at != near {
            // Over a ridge.
            near = at
            BoardSound.marble(.ridge)
        }
        let still = !dragging && seek == nil && abs(v) < 5 && abs(x - Double(at) * spacing) < 0.5
        if still {
            x = Double(at) * spacing
            v = 0
            if moved { BoardSound.marble(.knock) }
            moved = false
            stop()
            settledAt = at
            settles += 1
        } else {
            moved = true
        }
    }
}

struct MarblePick: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let options: [String]
    /// A small mark over each word: Mind's faces, or the cycle log's drops (a `Text` can hold symbols).
    var marks: [Text] = []
    /// Each dip's colour: the marble takes the one it's over.
    let colors: [Color]
    /// The pick, or nil before anything is picked.
    let selected: Int?
    var label = "How you feel"
    /// The track's size: 1 is the design's (a 44pt marble); less draws the marble, dips and track smaller
    /// (blood group's eight dips use 0.7). The words stay full size.
    var size: CGFloat = 1
    /// The widest gap between two dips, before `size`: the design's 68, or less to keep the track short.
    var maxSpacing: CGFloat = 68
    let onChange: (Int) -> Void

    init(options: [String], marks: [Text] = [], colors: [Color], selected: Int?, label: String = "How you feel",
         size: CGFloat = 1, maxSpacing: CGFloat = 68, onChange: @escaping (Int) -> Void) {
        self.options = options
        self.marks = marks
        self.colors = colors
        self.selected = selected
        self.label = label
        self.size = size
        self.maxSpacing = maxSpacing
        self.onChange = onChange
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = MarbleMotion()
    @State private var width: CGFloat = 0
    /// The track and words' height as drawn.
    @State private var natural: CGFloat = 0
    /// The finger came down on the marble (carry it) rather than elsewhere on the track (send it there).
    @State private var carrying: Bool?
    /// True while a finger is on the track. When the touch is taken away (the page scrolls) it resets without
    /// the gesture ending, so the marble is let go then too; before, it was left held and never settled, and
    /// the mood stayed on the first one it touched (Okay).
    @GestureState private var pressing = false
    /// Touched once: the marble is no longer just waiting.
    @State private var touched = false
    /// The last pick this marble reported itself. When `selected` comes back as that, it's our own echo,
    /// not a pick from outside, so the marble doesn't stop for it (that cut a roll of two or three dips
    /// short at the first one).
    @State private var reported: Int?

    /// From the end of the track to the first dip.
    private static let pad: CGFloat = 36

    private var n: Int { max(options.count, 2) }
    /// From one dip to the next: the design's 68, or less so it fits the width.
    /// (At least 46, so the dips never overlap; past that the whole pick scales down to fit.)
    private var spacing: CGFloat { max(46, min(maxSpacing, (width / size - Self.pad * 2) / CGFloat(n - 1))) }
    /// A dip: the design's 48, or less so there's always 6pt of track between two dips.
    private var dip: CGFloat { min(48, spacing - 6) }
    private var trackWidth: CGFloat { Self.pad * 2 + spacing * CGFloat(n - 1) }
    private var waiting: Bool { selected == nil && !touched }
    /// The track's scale on screen: its size, and smaller still if even that is wider than the room.
    private var k: CGFloat {
        guard width > 0 else { return size }
        return min(size, width / trackWidth)
    }

    var body: some View {
        // Laid over a full-width strip, so the pick never pushes the page wider than the screen (it did, and
        // the whole page was stretched); its height is the pick's own.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: natural > 0 ? natural : 60 * k + 52)
            .overlay(alignment: .top) {
                VStack(spacing: 12 * min(1, k + 0.2)) {
                    track
                        .scaleEffect(k, anchor: .topLeading)
                        .frame(width: trackWidth * k, height: 60 * k, alignment: .topLeading)
                    words
                }
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { natural = $0 }
            }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
            width = new
            motion.count = n
            motion.spacing = Double(spacing)
            motion.place(selected ?? (n - 1) / 2)
        }
        .onAppear {
            motion.count = n
            motion.reduced = reduced
        }
        .onChange(of: motion.near) { _, at in
            // The pick follows the dip under the marble once you've touched it, so whatever it shows is
            // what's saved, even if it hasn't come to rest yet (the settle below confirms it).
            guard touched, at != selected else { return }
            reported = at
            onChange(at)
        }
        .onChange(of: motion.settles) {
            // Settled where it was already picked (or still waiting untouched): nothing to change.
            let at = motion.settledAt
            guard touched || selected != nil, at != selected else { return }
            reported = at
            onChange(at)
        }
        .onDisappear { motion.stop() }
        .onChange(of: selected) { _, new in
            // Cleared (saved, or reset): forget what we reported.
            if new == nil { reported = nil }
            // Our own report coming back: keep rolling to wherever it was sent.
            if new == reported { return }
            // Picked from outside (Change today's mood): roll there.
            if let new, !motion.dragging, motion.near != new || abs(motion.x - Double(new) * motion.spacing) > 0.5 { motion.go(new) }
        }
        .sensoryFeedback(.selection, trigger: motion.near)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(selected.map { options[$0] } ?? "Not picked")
        .accessibilityAdjustableAction { direction in
            touched = true
            let from = selected ?? motion.near
            switch direction {
            case .increment: motion.go(from + 1)
            case .decrement: motion.go(from - 1)
            @unknown default: break
            }
        }
    }

    // MARK: Track

    private var track: some View {
        let s = Double(spacing)
        // It sits 2.5pt lower in a dip than on a ridge, and turns as far as it has rolled.
        let lift = (1 - cos(motion.x / s * .pi * 2)) * 1.25
        let tone = colors.isEmpty ? Color(hex: 0xF0A020) : colors[min(motion.near, colors.count - 1)]
        return ZStack(alignment: .topLeading) {
            Capsule()
                .fill((photoTheme?.cream ?? Theme.ink).opacity(0.06).shadow(.inner(color: .black.opacity(0.12), radius: 2, y: 1)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1).offset(y: 1).mask(Capsule().offset(y: 1)))
            ForEach(0..<n, id: \.self) { i in
                Circle()
                    .fill(RadialGradient(colors: [(photoTheme?.cream ?? Theme.ink).opacity(0.13), (photoTheme?.cream ?? Theme.ink).opacity(0.07)], center: UnitPoint(x: 0.5, y: 0.3), startRadius: 0, endRadius: 24)
                        .shadow(.inner(color: .black.opacity(0.16), radius: 2, y: 2)))
                    .frame(width: dip, height: dip)
                    .offset(x: Self.pad + CGFloat(i) * spacing - dip / 2, y: 30 - dip / 2)
            }
            Marble(tone: tone, roll: motion.x / MarbleMotion.radius)
                .frame(width: 44, height: 44)
                .opacity(waiting ? 0.45 : 1)
                .animation(.easeOut(duration: 0.25), value: waiting)
                .animation(.easeInOut(duration: 0.3), value: motion.near)
                .offset(x: Self.pad - 22 + CGFloat(motion.x), y: 8 - CGFloat(lift))
        }
        .frame(width: trackWidth, height: 60)
        .contentShape(Capsule())
        // Ahead of the page's scroll, so a drag on the track carries the marble rather than scrolling.
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .updating($pressing) { _, state, _ in state = true }
                .onChanged { value in
                    let at = Double(value.location.x - Self.pad)
                    if carrying == nil {
                        touched = true
                        // On the marble: carry it. Anywhere else on the track: send it there (on lift).
                        carrying = abs(at - motion.x) <= MarbleMotion.radius + 6
                        if carrying == true { motion.carry(at: at) }
                    }
                    if carrying == true { motion.move(to: at) }
                }
                .onEnded { value in
                    if carrying == true {
                        motion.drop()
                    } else {
                        let at = Double(value.location.x - Self.pad)
                        motion.go(Int((at / Double(spacing)).rounded()))
                    }
                    carrying = nil
                }
        )
        .onChange(of: pressing) { _, now in
            guard !now, carrying != nil else { return }
            // The touch was taken without ending: let the marble go where it is.
            if carrying == true { motion.drop() }
            carrying = nil
        }
    }

    // MARK: Words

    private var words: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, word in
                let lit = !waiting && i == motion.near
                Button {
                    touched = true
                    motion.go(i)
                } label: {
                    VStack(spacing: 2) {
                        if marks.indices.contains(i) {
                            marks[i]
                                .font(Typography.button)
                                .foregroundStyle(colors.indices.contains(i) ? colors[i] : (photoTheme?.cream ?? Theme.ink))
                                .grayscale(lit || waiting ? 0 : 0.8)
                                .opacity(lit || waiting ? 1 : 0.6)
                        }
                        Text(word)
                            .font(Typography.caption)
                            .foregroundStyle(lit ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(width: spacing * k + 8)
                    .offset(y: lit ? -2 : 0)
                    .animation(reduced ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.3), value: lit)
                    .animation(.easeInOut(duration: 0.16), value: lit)
                }
                .buttonStyle(.plain)
                .offset(x: (Self.pad + CGFloat(i) * spacing) * k - (spacing * k + 8) / 2)
            }
        }
        .frame(width: trackWidth * k, alignment: .topLeading)
    }
}

/// The marble: its colour, a band through the glass that turns as it rolls, and the light on it and the dark
/// under it, which don't.
private struct Marble: View {
    let tone: Color
    let roll: Double

    var body: some View {
        ZStack {
            Circle().fill(tone)
            // What turns.
            ZStack {
                Ellipse()
                    .fill(RadialGradient(colors: [.white.opacity(0.5), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 13))
                    .frame(width: 44 * 1.2, height: 44 * 0.44)
                Circle()
                    .fill(RadialGradient(colors: [.black.opacity(0.22), .black.opacity(0)], center: .center, startRadius: 0, endRadius: 10))
                    .frame(width: 20, height: 20)
                    .offset(y: -15.8)
                Circle()
                    .fill(RadialGradient(colors: [.black.opacity(0.22), .black.opacity(0)], center: .center, startRadius: 0, endRadius: 10))
                    .frame(width: 20, height: 20)
                    .offset(y: 15.8)
            }
            .rotationEffect(.radians(roll))
            // What doesn't.
            Circle()
                .fill(RadialGradient(stops: [
                    .init(color: .white.opacity(0.95), location: 0),
                    .init(color: .white.opacity(0.95), location: 0.05 / 0.36),
                    .init(color: .white.opacity(0.3), location: 0.16 / 0.36),
                    .init(color: .white.opacity(0), location: 1),
                ], center: UnitPoint(x: 0.32, y: 0.26), startRadius: 0, endRadius: 44 * 0.36))
            Circle()
                .fill(RadialGradient(colors: [.black.opacity(0.34), .black.opacity(0)], center: UnitPoint(x: 0.66, y: 0.82), startRadius: 0, endRadius: 44 * 0.58 * 0.5))
            Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5)
        }
        .clipShape(Circle())
        .shadow(color: .black.opacity(0.3), radius: 0.75, y: 1)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 8)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 3)
        .allowsHitTesting(false)
    }
}
