import QuartzCore
import SwiftUI
import UIKit

// Construct Design · script-over, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=script-over
//
// A wordmark lockup: a heavy condensed word in one flat colour, and a handwritten word lying across it at an
// angle (-11°). The handwriting writes itself, left to right like a pen, the tails under the line following
// a beat behind. Left alone, it rewrites itself (3.2 s after the last word was written: the word fades and
// lifts 10 units over 380 ms, then the pen writes the next one over `speed`, 1400 ms, the tails starting
// 200 ms late), and the big word breathes very slightly (each letter 1% taller and back, 5.5 s each way).
// On first showing, the big word's letters rise into place one after another (0.95 s each, 60 ms apart).
//
// The pen is a mask: a thick zigzag stroke (up, down, up, moving right) drawn from its start, so the reveal
// has a slanted, wobbly front like real writing, blurred 3.4; plus one straight stroke along the
// descenders. Drawn in the design's 1000 × 380 space, scaled to 92% of the width.
//
// VeyaWell's version: the app's type (SF Pro, heavy and compressed, for the big word; the system's script
// face for the hand), the app's colours passed in. With no `scripts` there's no hand: only the big word,
// rising and breathing (the splash's wordmark). It sits inside a card that is itself the button, so it
// doesn't take touches: it only rewrites itself (silently, as the design's self-play is), and the pen
// scratch (the design's press sound) isn't used. A hand word too wide for the space is written smaller.
// Reduced motion: the words are simply there; nothing moves.

@MainActor @Observable
final class ScriptMotion {
    /// Which of the hand's words is showing.
    var index: Int = 0
    /// The word going: 0 to 1 over 380 ms.
    var fade: Double = 0
    /// The two pen strokes, eased, 0 to 1. Nil: no pen yet, the first word simply there.
    var penA: Double?
    var penB: Double = 0
    /// Seconds since it first showed (the letters' rise and breath).
    var clock: Double = 0

    @ObservationIgnored var count: Int = 1
    @ObservationIgnored var speed: Double = 1400
    @ObservationIgnored var autoplay: Bool = true
    @ObservationIgnored private var phase: Phase = .idle
    @ObservationIgnored private var pt: Double = 0
    @ObservationIgnored private var idleFor: Double = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    private enum Phase { case idle, fade, write }

    static let fadeMs: Double = 380
    static let lagMs: Double = 200

    func start() {
        last = CACurrentMediaTime()
        ticker.start(fps: 60) { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    /// The pen writes the word now, after `delay` seconds (the word hidden until then).
    func write(after delay: Double) {
        fade = 0
        penA = 0
        penB = 0
        phase = .write
        pt = -delay * 1000
    }

    /// The design's pen ease: p − sin(2πp) / 2π × 0.55.
    static func ease(_ p: Double) -> Double { p - sin(2 * .pi * p) / (2 * .pi) * 0.55 }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Double = min(50, (now - last) * 1000)
        last = now
        clock += dt / 1000
        pt += dt
        switch phase {
        case .fade:
            let q = min(1, pt / Self.fadeMs)
            fade = q
            if q >= 1 {
                index = (index + 1) % max(1, count)
                fade = 0
                penA = 0
                penB = 0
                phase = .write
                pt = 0
            }
        case .write:
            let w = speed
            let pa = min(1, pt / w)
            let pb = min(1, max(0, (pt - Self.lagMs) / (w * 0.92)))
            penA = Self.ease(pa)
            penB = Self.ease(pb)
            if pt >= w + Self.lagMs {
                phase = .idle
                pt = 0
                idleFor = 0
            }
        case .idle:
            idleFor += dt
            // Self-play: rewrite every 3.2 s.
            if autoplay, count > 1, idleFor > 3200 {
                phase = .fade
                pt = 0
            }
        }
    }
}

struct ScriptOver: View {
    /// The heavy word (short, capitals).
    let word: String
    /// What the hand writes, in turn.
    let scripts: [String]
    /// The heavy word's colour.
    var tone: Color
    /// The hand's colour.
    var ink: Color = .white
    /// The handwriting's slant, in degrees.
    var angle: Double = -11
    /// How long one word takes to write, in ms.
    var speed: Double = 1400
    var autoplay = true
    /// The big word made of clay, as the Health Profile's and the quest's models are: its side showing below
    /// it, a soft light from the top left, a lit lip, a soft shadow under it, and the quest's slow sway.
    var clay = false

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = ScriptMotion()
    @State private var width: CGFloat = 0
    @State private var natural: CGFloat = 0

    /// The big word is set at `display` (88) and scaled so it fills 96% of the width.
    private let size: CGFloat = 88
    private static let space = CGSize(width: 1000, height: 380)
    private static let fontSize: CGFloat = 250
    private static let base: CGFloat = 250

    var body: some View {
        let fit: CGFloat = width > 0 && natural > 0 ? width * 0.96 / natural : 1
        let line: CGFloat = size * 1.12
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: line * fit)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay {
                Group {
                    if clay { clayWord } else { bigWord }
                }
                .scaleEffect(fit)
            }
            .overlay { if !scripts.isEmpty { hand } }
            .accessibilityHidden(true)
            .onAppear {
                motion.count = scripts.count
                motion.speed = speed
                motion.autoplay = autoplay
                if !reduced { motion.start() }
            }
            .onDisappear { motion.stop() }
            .onChange(of: scripts.count) { motion.count = scripts.count }
    }

    // MARK: The big word

    private var bigWord: some View {
        letters(tone)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural = $0 }
    }

    /// How far the clay word's side shows below it, in the big word's own points (88pt type).
    private static let clayDepth: Int = 8

    /// The big word in clay (`clayShade` from the Health Profile's clay): a soft shadow on the ground, the
    /// side (copies stepping down a point at a time, darker toward the bottom), a lit lip along the top edges,
    /// the face, and a soft light from the top left across the whole word. It sways slowly, as the quest's
    /// model does when left alone (a few degrees, about a 9 s round). Reduced motion: still.
    private var clayWord: some View {
        let depth = Self.clayDepth
        let t = motion.clock
        return ZStack {
            letters(.black.opacity(0.3))
                .offset(y: CGFloat(depth) + 5)
                .blur(radius: 7)
            ForEach(Array((1...depth).reversed()), id: \.self) { k in
                letters(clayShade(tone, -0.22 - 0.16 * Double(k) / Double(depth)))
                    .offset(y: CGFloat(k))
            }
            letters(.white.opacity(0.7))
                .offset(y: -1.2)
            letters(tone)
                .overlay {
                    RadialGradient(colors: [.white.opacity(0.5), .white.opacity(0)], center: UnitPoint(x: 0.22, y: 0.1),
                                   startRadius: 0, endRadius: size * 3)
                        .mask { letters(.black) }
                }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.14)], startPoint: .center, endPoint: .bottom)
                        .mask { letters(.black) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural = $0 }
        }
        .compositingGroup()
        .rotation3DEffect(.degrees(reduced ? 0 : sin(t * 2 * .pi / 9) * 7), axis: (x: 0.18, y: 1, z: 0), perspective: 0.45)
        .rotation3DEffect(.degrees(reduced ? 0 : sin(t * 2 * .pi / 13 + 1) * 3), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
    }

    /// The word's letters in one colour, each rising into place and breathing.
    private func letters(_ fill: Color) -> some View {
        let line: CGFloat = size * 1.12
        let letters = Array(word)
        return HStack(spacing: 0) {
            ForEach(letters.indices, id: \.self) { i in
                Text(String(letters[i]))
                    .font(Typography.display)
                    .fontWeight(.heavy)
                    .fontWidth(.compressed)
                    .foregroundStyle(fill)
                    .fixedSize()
                    // Rising into place: from 108% down, the design's cubic-bezier(.2,.9,.25,1).
                    .offset(y: reduced ? 0 : (1 - rise(i)) * line * 1.08)
                    .frame(height: line)
                    .clipped()
                    // Breathing: 1% taller and back, each letter a little ahead of the last.
                    .scaleEffect(x: 1, y: reduced ? 1 : 1 + 0.01 * breath(i), anchor: .bottom)
            }
        }
        .fixedSize()
    }

    private func rise(_ i: Int) -> Double {
        let t = (motion.clock - 0.08 - Double(i) * 0.06) / 0.95
        return Self.bezier(min(1, max(0, t)), 0.2, 0.9, 0.25, 1)
    }

    private func breath(_ i: Int) -> Double {
        // 5.5 s each way, alternate, ease-in-out; delay 1.4 s, each letter 0.18 s ahead.
        let t = motion.clock - (1.4 - Double(i) * 0.18)
        guard t > 0 else { return 0 }
        let k = t / 5.5
        let leg = k.truncatingRemainder(dividingBy: 1)
        let p = Int(k) % 2 == 0 ? leg : 1 - leg
        return Self.bezier(p, 0.42, 0, 0.58, 1)
    }

    /// A CSS cubic-bezier timing curve at x.
    static func bezier(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        func at(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var lo: Double = 0
        var hi: Double = 1
        for _ in 0..<20 {
            let mid = (lo + hi) / 2
            if at(mid, x1, x2) < x { lo = mid } else { hi = mid }
        }
        return at((lo + hi) / 2, y1, y2)
    }

    // MARK: The hand

    /// The handwriting across the word: 92% of the width, its middle 2% right and 6% down of the hand's own
    /// size from the lockup's middle, turned by `angle`.
    private var hand: some View {
        let w: CGFloat = max(1, width) * 0.92
        let h: CGFloat = w * Self.space.height / Self.space.width
        let script = scripts.isEmpty ? "" : scripts[motion.index % scripts.count]
        let fade = motion.fade
        let penA = motion.penA
        let penB = motion.penB
        return Canvas { g, size in
            let s = size.width / Self.space.width
            g.scaleBy(x: s, y: s)
            g.drawLayer { l in
                l.opacity = 1 - fade
                l.translateBy(x: 0, y: -fade * 10)
                drawScript(script, in: &l, penA: penA, penB: penB)
            }
        }
        .frame(width: w, height: h)
        .offset(x: w * 0.02, y: h * 0.06)
        .rotationEffect(.degrees(angle))
        .allowsHitTesting(false)
    }

    private func drawScript(_ script: String, in l: inout GraphicsContext, penA: Double?, penB: Double) {
        // The word, sized down if it would run past 92% of the space.
        var fs = Self.fontSize
        var text = l.resolve(Text(script).font(Typography.script(fs)).foregroundStyle(ink))
        var box = text.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        if box.width > Self.space.width * 0.92 {
            fs *= Self.space.width * 0.92 / box.width
            text = l.resolve(Text(script).font(Typography.script(fs)).foregroundStyle(ink))
            box = text.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        }
        let baseline = text.firstBaseline(in: box)
        let bx: CGFloat = Self.space.width / 2 - box.width / 2
        let by: CGFloat = Self.base - baseline
        let bw = box.width
        let bh = box.height
        let rect = CGRect(x: bx, y: by, width: bw, height: bh)

        // The word with a 1.6-unit outline of its own colour (the design's 3.2 stroke, painted under).
        for k in 0..<8 {
            let a = Double(k) * .pi / 4
            l.draw(text, in: rect.offsetBy(dx: 1.6 * cos(a), dy: 1.6 * sin(a)))
        }
        l.draw(text, in: rect)

        // The pen: only what it has written so far shows.
        guard let penA else { return }
        let sw: CGFloat = Self.fontSize * 0.21
        let step: CGFloat = Self.fontSize * 0.125
        let top: CGFloat = by + sw * 0.32
        let bot: CGFloat = Self.base + Self.fontSize * 0.06
        var zig = Path()
        var x: CGFloat = bx - sw * 0.6
        var up = true
        zig.move(to: CGPoint(x: x, y: bot))
        while x < bx + bw + sw {
            x += step
            zig.addLine(to: CGPoint(x: x, y: up ? top : bot))
            up.toggle()
        }
        let deep: CGFloat = max(by + bh, Self.base + Self.fontSize * 0.08)
        let mid: CGFloat = (Self.base + deep) / 2
        var tails = Path()
        tails.move(to: CGPoint(x: bx - sw, y: mid))
        tails.addLine(to: CGPoint(x: bx + bw + sw, y: mid))
        let tailWidth: CGFloat = deep - Self.base + Self.fontSize * 0.14

        l.blendMode = .destinationIn
        l.drawLayer { m in
            m.addFilter(.blur(radius: 3.4))
            if penA > 0 {
                m.stroke(zig.trimmedPath(from: 0, to: min(1, penA)), with: .color(.white),
                         style: StrokeStyle(lineWidth: sw, lineCap: .round, lineJoin: .round))
            }
            if penB > 0 {
                m.stroke(tails.trimmedPath(from: 0, to: min(1, penB)), with: .color(.white),
                         style: StrokeStyle(lineWidth: tailWidth, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
