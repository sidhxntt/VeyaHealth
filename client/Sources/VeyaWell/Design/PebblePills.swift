import QuartzCore
import SwiftUI

// Construct Design · pebble-pills, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=pebble-pills
//
// Four outlined pills, each holding a short line, lying against each other at odd angles like pebbles in a
// hand. They are thrown in from apart and settle on springs, then keep breathing a little. The picked one
// fills, and its neighbours shift out of its way. Left alone, the fill walks from one to the next.
//
// VeyaWell's version: Home's shortcuts (Mind, Women's or Men's Health, Ask Care+, History), piled on the
// Today band as if resting on it, with a fifth, fixed pebble at the top left (Today, always filled purple;
// the walking fill skips it). The outline and words are ink; a picked pill fills in its shortcut's own
// colour with white words. A tap picks it (with the tick) and opens it a moment later. Type is VeyaWell's.
// Reduced motion: the pills at rest, the pick still changes, nothing springs.

struct PebblePills: View {
    struct Item: Identifiable {
        let id: String
        /// A "\n" breaks the line.
        let title: String
        /// The picked pill's fill.
        let color: Color
        /// What VoiceOver reads.
        let label: String
        /// Always filled in its colour, never part of the walking fill (Home's Today pebble).
        var fixed = false
        let action: () -> Void
    }

    let items: [Item]
    var pick = 1
    var autoplay = true

    init(items: [Item], pick: Int = 1, autoplay: Bool = true) {
        self.items = items
        self.pick = pick
        self.autoplay = autoplay
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = PebbleMotion()
    @State private var active = -1

    /// The design's box; the pile is laid out in it, then scaled to the width.
    static let box = CGSize(width: 392, height: 262)

    /// Where each pill rests in the box: centre, size, turn.
    static let rest: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: Double)] = [
        (268, 58, 152, 84, -27),
        (190, 143, 154, 86, 28),
        (315, 170, 160, 82, 70),
        (80, 200, 156, 88, 0),
        // The fifth, in the gap at the top left: leaning against the Women's Health pebble's upper end.
        (86, 66, 150, 82, -18),
    ]

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / Self.box.width
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.prefix(Self.rest.count).enumerated()), id: \.element.id) { i, item in
                    pill(i, item)
                }
            }
            .frame(width: Self.box.width, height: Self.box.height, alignment: .topLeading)
            .scaleEffect(s, anchor: .topLeading)
        }
        .aspectRatio(Self.box.width / Self.box.height, contentMode: .fit)
        .onAppear {
            // A pick below 0: none is filled until one is tapped.
            active = pick < 0 ? -1 : max(0, min(3, pick))
            motion.active = active
            motion.reduced = reduced
            motion.start()
        }
        .onDisappear { motion.stop() }
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if visible { motion.start() } else { motion.stop() }
        }
        .task(id: autoplay) {
            // Left alone, the fill walks along every 2.1s.
            guard autoplay, !reduced else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.1))
                if CACurrentMediaTime() > motion.heldUntil {
                    withAnimation(Self.fill) { active = nextActive() }
                    motion.active = active
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shortcuts")
    }

    /// The next pebble the walking fill moves to, skipping the fixed ones.
    private func nextActive() -> Int {
        let walk = items.prefix(Self.rest.count).indices.filter { !items[$0].fixed }
        guard !walk.isEmpty else { return active }
        let after = walk.first { $0 > active } ?? walk[0]
        return after
    }

    /// The fill comes in over 0.35s, quick then settling.
    private static let fill = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.35)

    private func pill(_ i: Int, _ item: Item) -> some View {
        let p = Self.rest[i]
        let on = i == active || item.fixed
        let st = motion.state(i)
        let turn = p.r + st.r
        return Button {
            choose(i, item)
        } label: {
            VStack(spacing: 1) {
                ForEach(Array(item.title.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    Text(line)
                }
            }
            .font(Typography.subtext)
            .fontWeight(.medium)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(on ? Color.white : Theme.ink)
            // The words stay level however the pill lies.
            .rotationEffect(.degrees(-turn))
            .frame(width: p.w, height: p.h)
            .background { clay(on ? item.color : nil, turn: turn) }
            .contentShape(Capsule())
            .animation(Self.fill, value: on)
        }
        .buttonStyle(PebblePress())
        .rotationEffect(.degrees(turn))
        .offset(x: p.x - p.w / 2 + st.x, y: p.y - p.h / 2 + st.y)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// How far the clay's side shows under a pebble, in the layout's points.
    private static let depth: CGFloat = 7

    /// A pebble of clay, as the Health Profile's pieces are: the face (soft white clay, or the shortcut's own
    /// colour when it's the picked one), its darker side showing straight down the screen however the pebble
    /// lies, a soft light from the top left, a lit rim along the top and a soft shadow under it. No outline.
    private func clay(_ color: Color?, turn: Double) -> some View {
        // "Down the screen" in the pebble's own turned frame.
        let a = turn * .pi / 180
        let down = CGSize(width: sin(a), height: cos(a))
        let face: AnyShapeStyle = color.map { AnyShapeStyle($0) }
            ?? AnyShapeStyle(LinearGradient(colors: [ClaySlab.top.0, ClaySlab.top.1], startPoint: .topLeading, endPoint: .bottomTrailing))
        let side = color.map { clayShade($0, -0.32) } ?? ClaySlab.edge.1
        return ZStack {
            Capsule()
                .fill(.black.opacity(0.18))
                .offset(x: down.width * (Self.depth + 5), y: down.height * (Self.depth + 5))
                .blur(radius: 6)
            Capsule()
                .fill(side)
                .offset(x: down.width * Self.depth, y: down.height * Self.depth)
            Capsule()
                .fill(face)
            Capsule()
                .fill(RadialGradient(colors: [.white.opacity(0.5), .white.opacity(0)], center: UnitPoint(x: 0.28, y: 0.2),
                                     startRadius: 0, endRadius: 90))
            Capsule()
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0), .black.opacity(0.12)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }

    private func choose(_ i: Int, _ item: Item) {
        motion.heldUntil = CACurrentMediaTime() + 6
        if item.fixed {
            BoardSound.pebbleTick(i)
        } else if i != active {
            withAnimation(Self.fill) { active = i }
            motion.active = i
            BoardSound.pebbleTick(i)
        }
        // Let the fill be seen, then open it.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduced ? 0 : 280))
            item.action()
        }
    }
}

/// A pressed pill's words give a touch (the design scales its label to 97%).
private struct PebblePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// The pills' springs: each pill's nudge from its resting place and its extra turn. Thrown in from apart,
/// they settle (position: stiffness 62, damping 9.5; turn: 46, 8), keep breathing a little, and lean away
/// from the picked one (up to 8pt within 220pt of it).
@MainActor @Observable
final class PebbleMotion {
    struct Nudge {
        var x: Double = 0
        var y: Double = 0
        var r: Double = 0
        var vx: Double = 0
        var vy: Double = 0
        var vr: Double = 0
    }

    var nudges: [Nudge] = PebblePills.rest.enumerated().map { (i, p) -> Nudge in
        let side: Double = i % 2 == 1 ? 1 : -1
        let x: Double = (Double(p.x) - 213) * 0.4 + side * 18
        let y: Double = (Double(p.y) - 143) * 0.5 - 26
        let r: Double = side * Double(14 + i * 4)
        return Nudge(x: x, y: y, r: r)
    }

    @ObservationIgnored var active = 1
    @ObservationIgnored var reduced = false
    /// A hand was on it: the fill doesn't walk until 6s after.
    @ObservationIgnored var heldUntil: CFTimeInterval = 0
    @ObservationIgnored private var t = 0.0
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    func state(_ i: Int) -> Nudge { nudges.indices.contains(i) ? nudges[i] : Nudge() }

    func start() {
        if reduced {
            nudges = nudges.map { _ in Nudge() }
            return
        }
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.034, max(0, now - last))
        last = now
        t += dt
        let rest = PebblePills.rest
        let a = rest[min(max(active, 0), rest.count - 1)]
        var next = nudges
        for i in next.indices {
            let p = rest[i]
            var tx = sin(t * 0.7 + Double(i) * 1.9) * 1.4
            var ty = cos(t * 0.6 + Double(i) * 1.3) * 1.3
            var tr = sin(t * 0.5 + Double(i) * 2.2) * 0.7
            if active >= 0, i != active {
                let dx = Double(p.x - a.x), dy = Double(p.y - a.y)
                let d = max(hypot(dx, dy), 1)
                let f = max(0, 1 - d / 220) * 8
                tx += dx / d * f
                ty += dy / d * f
                tr += (dx > 0 ? 1 : -1) * f * 0.25
            }
            var s = next[i]
            s.vx += (62 * (tx - s.x) - 9.5 * s.vx) * dt
            s.vy += (62 * (ty - s.y) - 9.5 * s.vy) * dt
            s.vr += (46 * (tr - s.r) - 8 * s.vr) * dt
            s.x += s.vx * dt
            s.y += s.vy * dt
            s.r += s.vr * dt
            next[i] = s
        }
        nudges = next
    }
}
