import SwiftUI

// Construct Design · breathe, ported to SwiftUI as the frame every Mind tool sits in. Its motion is tuned
// by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=breathe

// MARK: - The breath

/// One part of a breathing pattern: in, hold full, out, hold empty.
struct BreathPhase: Sendable {
    enum Kind: Sendable { case breatheIn, top, breatheOut, low }
    let kind: Kind
    let seconds: Double
    let word: String
}

/// A breathing pattern and where the breath is at any moment of it.
struct BreathPattern: Sendable, Equatable {
    let id: String
    let name: String
    let short: String
    let label: String
    let phases: [BreathPhase]

    static func == (a: BreathPattern, b: BreathPattern) -> Bool { a.id == b.id }

    static let box = BreathPattern(id: "box", name: "Box breathing", short: "4 · 4 · 4 · 4", label: "Box", phases: [
        BreathPhase(kind: .breatheIn, seconds: 4, word: "Breathe in"),
        BreathPhase(kind: .top, seconds: 4, word: "Hold"),
        BreathPhase(kind: .breatheOut, seconds: 4, word: "Breathe out"),
        BreathPhase(kind: .low, seconds: 4, word: "Hold"),
    ])
    static let relax = BreathPattern(id: "relax", name: "Relax", short: "4 · 7 · 8", label: "4·7·8", phases: [
        BreathPhase(kind: .breatheIn, seconds: 4, word: "Breathe in"),
        BreathPhase(kind: .top, seconds: 7, word: "Hold"),
        BreathPhase(kind: .breatheOut, seconds: 8, word: "Breathe out"),
    ])
    static let even = BreathPattern(id: "even", name: "Even breathing", short: "5 · 5", label: "Even", phases: [
        BreathPhase(kind: .breatheIn, seconds: 5, word: "Breathe in"),
        BreathPhase(kind: .breatheOut, seconds: 5, word: "Breathe out"),
    ])
    /// Panic SOS: in 4, out 6, no holding.
    static let calm = BreathPattern(id: "calm", name: "Slow breath", short: "4 · 6", label: "4·6", phases: [
        BreathPhase(kind: .breatheIn, seconds: 4, word: "Breathe in"),
        BreathPhase(kind: .breatheOut, seconds: 6, word: "Breathe out"),
    ])
    static let all: [BreathPattern] = [.box, .relax, .even]

    var cycle: Double { phases.reduce(0) { $0 + $1.seconds } }

    struct Moment {
        let index: Int
        let phase: BreathPhase
        /// Seconds left in this phase.
        let left: Double
        /// How full the breath is, 0 to 1.
        let level: Double
        /// Which cycle this is, from 0.
        let cycle: Int
    }

    static func ease(_ k: Double) -> Double { (1 - cos(.pi * k)) / 2 }

    /// Where the breath is at `t` seconds.
    func at(_ t: Double) -> Moment {
        let c = cycle
        var r = (t.truncatingRemainder(dividingBy: c) + c).truncatingRemainder(dividingBy: c)
        for (i, p) in phases.enumerated() {
            if r < p.seconds {
                let k = r / p.seconds
                let level: Double = switch p.kind {
                case .breatheIn: Self.ease(k)
                case .top: 1
                case .breatheOut: 1 - Self.ease(k)
                case .low: 0
                }
                return Moment(index: i, phase: p, left: p.seconds - r, level: level, cycle: Int(floor(t / c)))
            }
            r -= p.seconds
        }
        return Moment(index: 0, phase: phases[0], left: phases[0].seconds, level: 0, cycle: 0)
    }

    /// The strip's names under each phase: "In", "Hold", "Out".
    func labels(from t0: Double, to t1: Double) -> [BreathStrip.Label] {
        var out: [BreathStrip.Label] = []
        var base = floor(t0 / cycle) * cycle
        while base < t1 {
            var acc = base
            for p in phases {
                let word = p.kind == .breatheIn ? "In" : p.kind == .breatheOut ? "Out" : "Hold"
                out.append(BreathStrip.Label(t: acc + p.seconds / 2, word: word))
                acc += p.seconds
            }
            base += cycle
        }
        return out
    }
}

/// A run of steps drawn on the strip like breaths: each step rises over its things and drops at the end,
/// one dot per thing (Ground's senses, Thought check's questions).
struct StepTrack {
    struct Step { let count: Int; let word: String }
    let steps: [Step]

    var total: Double { Double(steps.reduce(0) { $0 + $1.count }) }

    func level(_ t: Double) -> Double {
        var start = 0.0
        for s in steps {
            let n = Double(max(1, s.count))
            if t < start + n {
                let k = max(0, (t - start) / n)
                return BreathPattern.ease(min(1, k * 1.15))
            }
            start += n
        }
        return t < 0 ? 0 : 1
    }

    var labels: [BreathStrip.Label] {
        var start = 0.0
        return steps.map { s in
            defer { start += Double(max(1, s.count)) }
            return BreathStrip.Label(t: start + Double(max(1, s.count)) / 2, word: s.word)
        }
    }
}

// MARK: - The clock

/// Time for a Mind tool, at up to 60 frames a second: `t` runs while `running` (the breath), `pos` eases
/// toward `target` (a step tool's place on the strip), and `wall` always runs (the shape's slow lobes).
/// Each new whole second of `t` or `pos`, and each new phase, bumps `beat` (a tick, a pulse, a click).
@MainActor @Observable
final class BreathClock {
    var t = 0.0
    var pos = 0.0
    var wall = 0.0
    var beat = 0
    /// `wall` at the last beat: the strip's ring grows and fades from it.
    @ObservationIgnored var beatWall = -10.0
    @ObservationIgnored var running = false
    @ObservationIgnored var target = 0.0
    @ObservationIgnored var pattern: BreathPattern?
    @ObservationIgnored var onSecond: (() -> Void)?
    @ObservationIgnored var onPhase: ((BreathPhase.Kind) -> Void)?
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var lastSecond = -1
    @ObservationIgnored private var lastPhase = -1
    @ObservationIgnored private var lastStep = -1
    @ObservationIgnored private let ticker = FrameTicker()

    func start() {
        last = 0
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    /// Jump the step position (no rolling), for Reduce Motion or a reset.
    func jump(to value: Double) {
        target = value
        pos = value
    }

    func restartBreath(at value: Double = 0) {
        t = value
        lastSecond = Int(floor(value))
        lastPhase = pattern?.at(value).index ?? -1
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        if now - last < 0.015 { return }
        let dt = last == 0 ? 0 : min(0.1, now - last)
        last = now
        wall += dt
        if running {
            t += dt
            let second = Int(floor(t))
            let phase = pattern?.at(t).index ?? -1
            if phase != lastPhase, lastPhase != -1, let p = pattern?.at(t).phase {
                onPhase?(p.kind)
                beat &+= 1
                beatWall = wall
            } else if second != lastSecond {
                onSecond?()
                beat &+= 1
                beatWall = wall
            }
            lastSecond = second
            lastPhase = phase
        }
        // A step tool rolls to its next place over about half a second.
        if abs(target - pos) > 0.001 {
            pos += (target - pos) * 0.12
            let step = Int(floor(pos + 0.0001))
            if step != lastStep {
                if lastStep != -1 { onSecond?(); beat &+= 1; beatWall = wall }
                lastStep = step
            }
        } else {
            pos = target
        }
    }
}

// MARK: - The stage

/// A circle with two slow lobes on it: r = R·(1 + a·sin(5θ+φ) + 0.6a·sin(3θ−1.3φ)).
struct BreathBlob: Shape {
    var phase: Double
    var amp: Double

    func path(in rect: CGRect) -> Path {
        let R = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        let n = 96
        for j in 0...n {
            let a = Double(j) / Double(n) * .pi * 2
            let r = R * (1 + amp * sin(5 * a + phase) + amp * 0.6 * sin(3 * a - phase * 1.3))
            let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            if j == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// The middle of the screen: 72 ticks round the session, and the soft shape that fills as you breathe in
/// (or as a step fills), with two fainter echoes trailing behind it. What it says sits inside, in dark ink.
struct BreathStage<Center: View>: View {
    let fill: Color
    /// 0 to 1: how full the shape is.
    let level: Double
    /// The level a moment ago, for the first echo.
    let echo: Double
    let wall: Double
    /// 0 to 1: how much of the ring is lit.
    let progress: Double
    let still: Bool
    let center: Center

    init(fill: Color, level: Double, echo: Double, wall: Double, progress: Double, still: Bool, @ViewBuilder center: () -> Center) {
        self.fill = fill
        self.level = level
        self.echo = echo
        self.wall = wall
        self.progress = progress
        self.still = still
        self.center = center()
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let k = side / 360
            let lv = still ? 0.8 : level
            let scale = 0.58 + 0.42 * lv
            let ph = wall * 0.9
            ZStack {
                ring(k: k)
                BreathBlob(phase: ph, amp: 0.018)
                    .fill(fill.opacity(0.07))
                    .frame(width: 272 * k, height: 272 * k)
                    .scaleEffect(scale * 1.13)
                BreathBlob(phase: ph, amp: 0.018)
                    .fill(fill.opacity(0.16))
                    .frame(width: 272 * k, height: 272 * k)
                    .scaleEffect((0.58 + 0.42 * (still ? lv : echo)) * 1.06)
                BreathBlob(phase: ph, amp: still ? 0 : 0.018)
                    .fill(fill)
                    .frame(width: 272 * k, height: 272 * k)
                    .scaleEffect(scale)
                center
                    .foregroundStyle(Color(hex: 0x121318))
                    .frame(width: 210 * k * scale)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 1.6), value: fill)
        }
    }

    private func ring(k: CGFloat) -> some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let head = Int(floor(progress * 72))
            for i in 0..<72 {
                let a = Double(i) / 72 * .pi * 2 - .pi / 2
                let lit = Double(i) / 72 < progress
                let isHead = head == i && progress > 0 && progress < 1
                let r1 = (isHead ? 160 : 163) * k
                let r2 = 172 * k
                var p = Path()
                p.move(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                p.addLine(to: CGPoint(x: c.x + cos(a) * r2, y: c.y + sin(a) * r2))
                let color: Color = isHead ? .white : lit ? fill : .white.opacity(0.12)
                g.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: (isHead ? 2.6 : 2) * k, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The count inside the shape: each new number springs in from 8pt below at 94%.
struct BreathCount: View {
    let value: String

    var body: some View {
        ZStack {
            Text(value)
                .font(Typography.numeral(72))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .id(value)
                .transition(.asymmetric(
                    insertion: .offset(y: 8).combined(with: .scale(scale: 0.94)).combined(with: .opacity),
                    // The old number goes at once, so the two never show together.
                    removal: .identity
                ))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.72), value: value)
    }
}

// MARK: - The strip

/// The rhythm strip: the level over time as a line rolling past a fixed playhead, 118pt in. Behind it the
/// line is solid in the shape's colour over a faint fill; ahead it's dotted. A dot on every whole unit,
/// names under each part, and a white ball riding the line that sends out a ring at every `beat`.
struct BreathStrip: View {
    struct Label { let t: Double; let word: String }

    /// Where the playhead is, in seconds (or steps).
    let t: Double
    let level: (Double) -> Double
    let labels: [Label]
    let fill: Color
    /// Seconds since the last beat: a ring leaves the ball and fades over 0.55 s.
    let pulse: Double
    /// Points per second (or step).
    var px: Double = 24

    private static let head: Double = 118
    private static let top: Double = 14
    private static let bot: Double = 88

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width
            let y = Self.y(level(t))
            ZStack(alignment: .topLeading) {
                Canvas { g, size in draw(&g, width: size.width) }
                Circle().fill(.white)
                    .frame(width: 12, height: 12)
                    .position(x: Self.head, y: y)
            }
            .frame(width: W, height: 120)
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 28 / max(W, 1)),
                .init(color: .black, location: 1 - 28 / max(W, 1)),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing))
        }
        .frame(height: 120)
        .accessibilityHidden(true)
    }

    private static func y(_ lv: Double) -> Double { bot - (bot - top) * lv }

    private func draw(_ g: inout GraphicsContext, width W: Double) {
        let head = Self.head
        let t0 = t - head / px
        let t1 = t + (W - head) / px
        var line = Path()
        var x = 0.0
        while x <= W {
            let pt = CGPoint(x: x, y: Self.y(level(t0 + x / px)))
            if x == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
            x += 3
        }
        // The base, the past (filled, solid) and the future (dotted).
        var base = Path()
        base.move(to: CGPoint(x: 0, y: Self.bot))
        base.addLine(to: CGPoint(x: W, y: Self.bot))
        g.stroke(base, with: .color(.white.opacity(0.08)), lineWidth: 1)
        var area = line
        area.addLine(to: CGPoint(x: W, y: Self.bot))
        area.addLine(to: CGPoint(x: 0, y: Self.bot))
        area.closeSubpath()
        var past = g
        past.clip(to: Path(CGRect(x: 0, y: 0, width: head, height: 120)))
        past.fill(area, with: .color(fill.opacity(0.1)))
        past.stroke(line, with: .color(fill), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
        var future = g
        future.clip(to: Path(CGRect(x: head, y: 0, width: W - head, height: 120)))
        future.stroke(line, with: .color(.white.opacity(0.34)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 4]))
        // A dot on every whole unit.
        var k = ceil(t0)
        while k <= t1 {
            let dx = (k - t0) * px
            let dy = Self.y(level(k))
            let isPast = k <= t
            let r = isPast ? 1.6 : 2.2
            g.fill(Path(ellipseIn: CGRect(x: dx - r, y: dy - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(isPast ? 0.22 : 0.55)))
            k += 1
        }
        // Names under the middle of each part.
        for label in labels {
            let lx = (label.t - t0) * px
            guard lx > 14, lx < W - 14 else { continue }
            g.draw(Text(label.word).font(Typography.caption).foregroundStyle(Color(hex: 0x8A8F99)), at: CGPoint(x: lx, y: 112))
        }
        // The playhead.
        var playhead = Path()
        playhead.move(to: CGPoint(x: head, y: 4))
        playhead.addLine(to: CGPoint(x: head, y: Self.bot + 8))
        g.stroke(playhead, with: .color(.white.opacity(0.18)), lineWidth: 1)
        // The ring from the ball: 13pt, from 45% to 125% while fading from 90%, over 0.55 s on
        // cubic-bezier(.2, .7, .3, 1). Drawn every frame from its age, so it grows smoothly.
        if pulse >= 0, pulse < 0.55 {
            let k = Self.pulseEase(pulse / 0.55)
            let r = 13 * (0.45 + 0.8 * k)
            let by = Self.y(level(t))
            g.stroke(Path(ellipseIn: CGRect(x: head - r, y: by - r, width: r * 2, height: r * 2)),
                     with: .color(.white.opacity(0.9 * (1 - k))), lineWidth: 1.5)
        }
    }

    /// cubic-bezier(.2, .7, .3, 1): a quick start that eases out.
    private static func pulseEase(_ x: Double) -> Double {
        var lo = 0.0, hi = 1.0, u = x
        for _ in 0..<20 {
            u = (lo + hi) / 2
            let bx = 3 * (1 - u) * (1 - u) * u * 0.2 + 3 * (1 - u) * u * u * 0.3 + u * u * u
            if bx < x { lo = u } else { hi = u }
        }
        return 3 * (1 - u) * (1 - u) * u * 0.7 + 3 * (1 - u) * u * u * 1 + u * u * u
    }
}

// MARK: - Bar and dock

/// A glass round button (white 9%, a hairline, a lit top edge).
struct BreathGlassButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button {
            BoardSound.breath(.tap)
            action()
        } label: {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .modifier(BreathGlass(shape: Circle()))
        }
        .buttonStyle(BreathPress(scale: 0.92))
        .accessibilityLabel(label)
    }
}

struct BreathGlass<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(0.09), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.12)), lineWidth: 1))
    }
}

/// Presses spring: cubic-bezier(.3, 1.3, .45, 1).
struct BreathPress: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// ✕ on the left, the title over its short line in the middle, an optional glass button on the right.
struct BreathBar: View {
    struct Action {
        let symbol: String
        let label: String
        let action: () -> Void
    }

    let title: String
    let short: String
    let onClose: () -> Void
    var right: Action?

    var body: some View {
        HStack {
            BreathGlassButton(symbol: "xmark", label: "Close", action: onClose)
            Spacer(minLength: 8)
            VStack(spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(short)
                    .font(Typography.caption)
                    .monospacedDigit()
                    .opacity(0.36)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Color(hex: 0xF3F4F7))
            Spacer(minLength: 8)
            if let right {
                BreathGlassButton(symbol: right.symbol, label: right.label, action: right.action)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .frame(height: 48)
    }
}

/// The dock: a glass segmented control whose white 16% pill springs between options (or a glass line of
/// words when there's nothing to pick), and the 56pt white round button.
struct BreathDock: View {
    struct Option: Hashable { let label: String; var symbol: String? = nil }

    let options: [Option]
    let selected: Int
    var status: String = ""
    let onSelect: (Int) -> Void
    let mainSymbol: String
    let mainLabel: String
    var mainEnabled = true
    let onMain: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if options.isEmpty {
                Text(status)
                    .font(Typography.subtext)
                    .foregroundStyle(Color(hex: 0xF3F4F7).opacity(0.62))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 56)
                    .modifier(BreathGlass(shape: Capsule()))
            } else {
                segmented
            }
            Button {
                BoardSound.breath(.tap)
                onMain()
            } label: {
                Image(systemName: mainSymbol)
                    .font(Typography.button)
                    .foregroundStyle(Color(hex: 0x0A0B0E))
                    .frame(width: 56, height: 56)
                    .background(Color(hex: 0xF3F4F7).opacity(mainEnabled ? 1 : 0.4), in: Circle())
            }
            .buttonStyle(BreathPress(scale: 0.9))
            .disabled(!mainEnabled)
            .accessibilityLabel(mainLabel)
        }
    }

    private var segmented: some View {
        GeometryReader { geo in
            let w = (geo.size.width - 10) / CGFloat(max(1, options.count))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: w, height: 46)
                    .offset(x: 5 + w * CGFloat(selected))
                    .animation(.spring(response: 0.45, dampingFraction: 0.72), value: selected)
                HStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                        Button {
                            BoardSound.breath(.tap)
                            onSelect(i)
                        } label: {
                            Group {
                                if let symbol = option.symbol {
                                    Image(systemName: symbol).font(Typography.subtext)
                                } else {
                                    Text(option.label).font(Typography.subtext).monospacedDigit()
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                }
                            }
                            .foregroundStyle(i == selected ? .white : Color(hex: 0xF3F4F7).opacity(0.62))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .animation(.easeInOut(duration: 0.3), value: selected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(option.label)
                        .accessibilityAddTraits(i == selected ? .isSelected : [])
                    }
                }
                .padding(5)
            }
        }
        .frame(height: 56)
        .modifier(BreathGlass(shape: Capsule()))
    }
}

// MARK: - The screen

/// A Mind tool in the breathe frame: the tool's own backdrop, the bar, the stage with its meta line, an
/// optional `extra` (a field, choices, a list) that the stage makes room for, the strip and the dock.
struct BreathScreen<Center: View, Extra: View>: View {
    let backdrop: CalmBackdrop
    let bar: BreathBar
    let stage: BreathStage<Center>
    let meta: String
    let extra: Extra
    let strip: BreathStrip
    let dock: BreathDock
    /// False leaves the stage (the blob and its ring) out, so the screen is just its words and list.
    let showsStage: Bool

    init(
        backdrop: CalmBackdrop,
        bar: BreathBar,
        stage: BreathStage<Center>,
        showsStage: Bool = true,
        meta: String,
        strip: BreathStrip,
        dock: BreathDock,
        @ViewBuilder extra: () -> Extra
    ) {
        self.backdrop = backdrop
        self.bar = bar
        self.stage = stage
        self.showsStage = showsStage
        self.meta = meta
        self.extra = extra()
        self.strip = strip
        self.dock = dock
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
                .padding(.horizontal, 16)
                .padding(.top, 4)
            if showsStage {
                stage
                    .frame(maxWidth: 360, minHeight: 150, maxHeight: 360)
                    .padding(.top, 14)
                    .layoutPriority(1)
            }
            if !meta.isEmpty {
                Text(meta)
                    .font(Typography.subtext)
                    .fontWeight(.regular)
                    .foregroundStyle(Color(hex: 0xF3F4F7).opacity(0.62))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 28)
                    .padding(.top, 14)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.4), value: meta)
            }
            extra
                .padding(.horizontal, 20)
            Spacer(minLength: 6)
            strip
            dock
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
        .foregroundStyle(Color(hex: 0xF3F4F7))
        .background { backdrop }
        .preferredColorScheme(.dark)
    }
}
