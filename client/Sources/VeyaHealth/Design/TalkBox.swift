import SwiftUI

// Construct Design · talk-box, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=talk-box

/// A small moulded device you speak to, like a toy radio, made big enough to hold a whole screen of the
/// app: a pale inset screen (`screen`), a speaker grill of punched holes, a keyboard key, a white "Hold to
/// speak" key and a dark send key. The grill runs as a level meter while it hears you (your real voice
/// level, or the made-up levels of the demo), and a ring of light leaves its middle when `ping` changes.
/// It leans by itself, slowly; its light, its side wall and its shadow move with the lean.
///
/// The keys: back (where the reference has its keyboard key), the white key (it holds `field`, what you
/// type: a tap types, `onType`; a hold of a quarter second or more speaks, `onHoldStart` / `onHoldEnd`)
/// and send. `hearing` holds the
/// white key down and turns the grill into a meter; `sending` holds the send key down.
/// Reduce Motion: it doesn't lean and the grill stands still.
struct TalkBox<Screen: View, Field: View>: View {
    var tone: Color
    var ink: Color
    var glint: Color
    var hearing: Bool
    /// The field has the keyboard: touches go to it instead of to tap-or-hold.
    var editing: Bool
    /// 0 to 1, the real voice level; nil plays the reference's made-up levels.
    var level: Double?
    /// Drawn in the grill's holes: three dots taking turns while Care+ thinks, a tick when it's answered.
    var glyph: TalkGlyph
    var ping: Int
    var sending: Bool
    var onBack: () -> Void
    /// A tap on the white key: start typing.
    var onType: () -> Void
    var onHoldStart: () -> Void
    var onHoldEnd: () -> Void
    var onSend: () -> Void
    /// What's typed, on the white key beside its mic.
    var field: Field
    var screen: Screen
    /// Room kept clear inside the box at its top and bottom when it fills the whole display (Care+): the status
    /// bar and the home indicator. The screen starts below the top one and the keys sit above the bottom one.
    var edges: EdgeInsets

    init(
        tone: Color,
        ink: Color,
        glint: Color,
        hearing: Bool,
        editing: Bool,
        level: Double?,
        glyph: TalkGlyph = .none,
        ping: Int,
        sending: Bool,
        edges: EdgeInsets = EdgeInsets(),
        onBack: @escaping () -> Void,
        onType: @escaping () -> Void,
        onHoldStart: @escaping () -> Void,
        onHoldEnd: @escaping () -> Void,
        onSend: @escaping () -> Void,
        @ViewBuilder field: () -> Field,
        @ViewBuilder screen: () -> Screen
    ) {
        self.tone = tone
        self.ink = ink
        self.glint = glint
        self.hearing = hearing
        self.editing = editing
        self.level = level
        self.glyph = glyph
        self.ping = ping
        self.sending = sending
        self.edges = edges
        self.onBack = onBack
        self.onType = onType
        self.onHoldStart = onHoldStart
        self.onHoldEnd = onHoldEnd
        self.onSend = onSend
        self.field = field()
        self.screen = screen()
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var motion = TalkMotion()
    @State private var holding = false
    /// A press on the white key that becomes a hold after a quarter of a second.
    @State private var press: Task<Void, Never>?

    private typealias M = TalkMetrics

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let grillTop = H - edges.bottom - M.grillFromBottom
            let keysTop = H - edges.bottom - M.keysFromBottom
            let screenHeight = max(120, grillTop - 14 - M.inset - edges.top)
            ZStack(alignment: .topLeading) {
                TalkCast(motion: motion, ink: ink, reduced: reduced)
                ZStack(alignment: .topLeading) {
                    TalkShell(motion: motion, tone: tone, ink: ink, reduced: reduced)
                    screenWell(width: W - 2 * M.inset, height: screenHeight)
                        .offset(x: M.inset, y: M.inset + edges.top)
                    TalkGrill(motion: motion, ink: ink, glint: glint, still: reduced)
                        .frame(width: W - 60, height: M.grillHeight)
                        .offset(x: 30, y: grillTop)
                    keys
                        .frame(width: W - 2 * M.inset, height: 52)
                        .offset(x: M.inset, y: keysTop)
                }
                .modifier(TalkLean(motion: motion, reduced: reduced))
            }
            .frame(width: W, height: H)
            .onAppear { motion.configure(cols: Int((W - 60) / M.pitch)) }
            .onChange(of: W) { motion.configure(cols: Int((W - 60) / M.pitch)) }
        }
        .onAppear { run() }
        .onDisappear { motion.stop() }
        .onChange(of: running) { run() }
        .onChange(of: hearing, initial: true) { motion.hearing = hearing }
        .onChange(of: level, initial: true) { motion.level = level }
        .onChange(of: ping) { motion.ping() }
        .onChange(of: glyph, initial: true) { motion.show(glyph) }
    }

    private var running: Bool { !reduced && phase == .active }

    private func run() {
        if running { motion.start() } else { motion.stop() }
    }

    // MARK: The screen

    /// Pale, set into the body; the glare slides against the lean.
    private func screenWell(width: CGFloat, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return screen
            .frame(width: width, height: height)
            .background(LinearGradient(colors: [M.paper, M.paperLow], startPoint: .top, endPoint: .bottom))
            .clipShape(shape)
            .overlay {
                // inset 0 3px 8px, and a 1px rim
                shape.stroke(ink.opacity(0.24), lineWidth: 6).blur(radius: 4).offset(y: 3).clipShape(shape)
                    .allowsHitTesting(false)
                shape.strokeBorder(ink.opacity(0.1), lineWidth: 1).allowsHitTesting(false)
                TalkGlare(motion: motion, reduced: reduced).clipShape(shape).allowsHitTesting(false)
            }
            .background {
                // 0 1.5px 0 white .3, 0 -1px 0 dark .2: the lip of the cut-out.
                shape.fill(ink.opacity(0.2)).offset(y: -1)
                shape.fill(.white.opacity(0.3)).offset(y: 1.5)
            }
    }

    // MARK: The keys

    private var keys: some View {
        HStack(spacing: 8) {
            // Back, where the reference has its keyboard key.
            Button {
                BoardSound.talk(.key)
                onBack()
            } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.subtext)
                    .fontWeight(.bold)
                    .foregroundStyle(M.keyAInk)
                    .frame(width: 46, height: 50)
            }
            .buttonStyle(TalkKey(fill: M.keyA, ink: ink, down: false))
            .accessibilityLabel("Back")

            // The white key is where you ask: tap it to type, hold it to speak (let go to send).
            field
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 50)
                .overlay {
                    if !editing {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { _ in
                                        guard press == nil else { return }
                                        press = Task {
                                            try? await Task.sleep(for: .milliseconds(250))
                                            guard !Task.isCancelled else { return }
                                            holding = true
                                            BoardSound.talk(.down)
                                            onHoldStart()
                                        }
                                    }
                                    .onEnded { _ in
                                        press?.cancel()
                                        press = nil
                                        if holding {
                                            holding = false
                                            onHoldEnd()
                                        } else {
                                            BoardSound.talk(.key)
                                            onType()
                                        }
                                    }
                            )
                            .accessibilityElement()
                            .accessibilityLabel(hearing ? "Listening. Activate again to send." : "Ask Care+")
                            .accessibilityHint("Double-tap to type. Use the Speak action to ask out loud.")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { onType() }
                            .accessibilityAction(named: hearing ? "Send" : "Speak") {
                                // VoiceOver can't hold: the first Speak listens, Send sends.
                                if hearing { onHoldEnd() } else { BoardSound.talk(.down); onHoldStart() }
                            }
                    }
                }
                .modifier(TalkKeyFace(fill: M.keyB, ink: ink, down: hearing || holding))

            Button {
                BoardSound.talk(.send)
                onSend()
            } label: {
                Image(systemName: "arrow.up")
                    .font(Typography.subtext)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(TalkKey(fill: ink, ink: ink, down: sending, dark: true))
            .accessibilityLabel("Send")
        }
    }
}

// MARK: - Pieces that follow the lean (each reads the motion on its own, so the screen isn't redrawn)

/// The perspective is in the transform itself: rotateX(ty · −6°) rotateY(tx · 8°), 1500px away.
private struct TalkLean: ViewModifier {
    let motion: TalkMotion
    let reduced: Bool

    func body(content: Content) -> some View {
        let tx = reduced ? 0 : motion.tx, ty = reduced ? 0 : motion.ty
        content
            .rotation3DEffect(.degrees(ty * -6), axis: (x: 1, y: 0, z: 0), perspective: 0.25)
            .rotation3DEffect(.degrees(tx * 8), axis: (x: 0, y: 1, z: 0), perspective: 0.25)
    }
}

/// Its shadow on the table slides away from the lean.
private struct TalkCast: View {
    let motion: TalkMotion
    let ink: Color
    let reduced: Bool

    var body: some View {
        GeometryReader { geo in
            let tx = reduced ? 0 : motion.tx, ty = reduced ? 0 : motion.ty
            RoundedRectangle(cornerRadius: geo.size.width * 0.24, style: .continuous)
                .fill(ink.opacity(0.42))
                .padding(.leading, geo.size.width * 0.07)
                .padding(.trailing, geo.size.width * 0.03)
                .padding(.top, geo.size.height * 0.11)
                .padding(.bottom, -geo.size.height * 0.05)
                .blur(radius: 15)
                .offset(x: tx * -16 + 10, y: ty * -10 + 22)
        }
        .allowsHitTesting(false)
    }
}

/// The moulded body: a lit top-left edge, a shaded bottom-right one, and a side wall that shows as it leans.
private struct TalkShell: View {
    let motion: TalkMotion
    let tone: Color
    let ink: Color
    let reduced: Bool

    var body: some View {
        let tx = reduced ? 0 : motion.tx, ty = reduced ? 0 : motion.ty
        let shape = RoundedRectangle(cornerRadius: 46, style: .continuous)
        let wall = tone.mix(with: ink, by: 0.34)
        ZStack {
            ForEach([3, 2, 1], id: \.self) { (k: Int) in
                shape.fill(wall).offset(x: tx * -2 * CGFloat(k), y: 2.5 * CGFloat(k) + ty * CGFloat(k))
            }
            shape.fill(tone)
                .shadow(color: ink.opacity(0.34), radius: 6, y: 12)
            shape.strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(0.38), location: 0),
                .init(color: .white.opacity(0.1), location: 0.08),
                .init(color: ink.opacity(0.08), location: 0.9),
                .init(color: ink.opacity(0.26), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: 2.5)
            .blur(radius: 1)
            GeometryReader { geo in
                shape.fill(RadialGradient(
                    colors: [.white.opacity(0.26), .white.opacity(0)],
                    center: UnitPoint(x: 0.16 - tx * 0.26, y: 0.02 - ty * 0.16),
                    startRadius: 0, endRadius: geo.size.width * 0.6))
            }
            shape.fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.07), location: 0),
                .init(color: .white.opacity(0), location: 0.4),
                .init(color: ink.opacity(0.17), location: 1),
            ], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)))
        }
        .allowsHitTesting(false)
    }
}

/// A band of light across the screen glass that slides against the lean.
private struct TalkGlare: View {
    let motion: TalkMotion
    let reduced: Bool

    var body: some View {
        GeometryReader { geo in
            LinearGradient(stops: [
                .init(color: .white.opacity(0), location: 0.3),
                .init(color: .white.opacity(0.5), location: 0.44),
                .init(color: .white.opacity(0), location: 0.58),
            ], startPoint: UnitPoint(x: 0, y: 0.2), endPoint: UnitPoint(x: 1, y: 0.8))
            .opacity(0.5)
            .offset(x: (reduced ? 0 : motion.tx) * -0.34 * geo.size.width)
        }
    }
}

/// The grill: rows of punched holes, drawn on a canvas every tick.
private struct TalkGrill: View {
    let motion: TalkMotion
    let ink: Color
    let glint: Color
    let still: Bool

    var body: some View {
        let tick = motion.frame
        let light = (0..<16).map { glint.mix(with: .white, by: Double($0) / 15) }
        Canvas { g, size in
            _ = tick
            TalkMetrics.draw(in: &g, size: size, motion: motion, ink: ink, light: light, still: still)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Keys

/// A key: sits on its own hard shadow and goes down 3.5pt when pressed.
private struct TalkKeyFace: ViewModifier {
    let fill: Color
    let ink: Color
    let down: Bool
    var dark = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay(alignment: .top) {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.22 : 0.9), .white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.08)), lineWidth: 1)
            }
            .overlay(alignment: .bottom) {
                shape.strokeBorder(LinearGradient(colors: [.clear, Theme.ink.opacity(dark ? 0 : 0.1)], startPoint: UnitPoint(x: 0.5, y: 0.9), endPoint: .bottom), lineWidth: 1.5)
            }
            .background {
                shape.fill(ink.opacity(dark ? 0.5 : 0.36)).offset(y: down ? 0.5 : 4)
            }
            .shadow(color: ink.opacity(dark ? 0.26 : 0.24), radius: down ? 1 : 4, y: down ? 1 : 6)
            .offset(y: down ? 3.5 : 0)
            .animation(.easeOut(duration: 0.1), value: down)
    }
}

private struct TalkKey: ButtonStyle {
    let fill: Color
    let ink: Color
    let down: Bool
    var dark = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(TalkKeyFace(fill: fill, ink: ink, down: down || configuration.isPressed, dark: dark))
    }
}

// MARK: - Numbers and the grill's drawing

enum TalkMetrics {
    /// Four rows: the reference's seven less its top three, so the screen gets their height.
    static let rows = 4
    static let pitch: CGFloat = 9.6
    static var grillHeight: CGFloat { CGFloat(rows) * pitch }
    /// From the screen's edge to the body's (the reference's 22px).
    static let inset: CGFloat = 22
    /// The reference's grill top (352 of 516, here three rows lower) and keys top (440 of 516), measured
    /// from the bottom, so the screen takes whatever height the device has.
    static let grillFromBottom: CGFloat = 164 - 3 * 9.6
    static let keysFromBottom: CGFloat = 76
    static let paper = Color(hex: 0xF6F4F1)
    static let paperLow = Color(hex: 0xF1EEEA)
    static let keyA = Color(hex: 0xF3F0EC)
    static let keyAInk = Color(hex: 0x5D5853)
    static let keyB = Color(hex: 0xFBFAF8)

    @MainActor
    static func draw(in g: inout GraphicsContext, size: CGSize, motion: TalkMotion, ink: Color, light: [Color], still: Bool) {
        let cols = motion.cols
        let rows = Self.rows
        let x0 = (size.width - CGFloat(cols) * pitch) / 2
        let t = still ? 0.9 : motion.time
        let mix = motion.mix
        let age = CACurrentMediaTime() - motion.pingAt
        let shape = still ? motion.glyph : motion.shownGlyph
        let shapeMix = still ? (motion.glyph == .none ? 0 : 1) : motion.glyphMix
        let mid = Double(cols - 1) / 2
        for col in 0..<cols {
            let lv = col < motion.lv.count ? motion.lv[col] : 0
            let pk = col < motion.pk.count ? motion.pk[col] : 0
            let top = lv * Double(rows)
            let peak = min(rows - 1, Int(pk * Double(rows)))
            for row in 0..<rows {
                let x = x0 + (CGFloat(col) + 0.5) * pitch
                let y = (CGFloat(row) + 0.5) * pitch
                let up = rows - 1 - row // 0 at the bottom row
                let dx = Double(col) - Double(cols - 1) / 2
                let dy = (Double(row) - Double(rows - 1) / 2) * 1.6
                let dist = hypot(dx, dy)
                // idle: a slow ring leaving the middle; listening: a bar from the bottom with a held peak
                let idle = 0.3 * pow(max(0, sin(dist * 0.62 - t * 1.7)), 3)
                let bar = Double(up) < top ? 0.92 : (up == peak && pk > 0.08 ? 0.6 : 0)
                var lit = idle + (bar - idle) * mix
                if age < 1.1 {
                    let ring = exp(-pow(dist - age * 20, 2) / 5) * (1 - age / 1.1)
                    lit = max(lit, ring)
                }
                if shapeMix > 0.01 {
                    let mark = glyphLight(shape, col: Double(col) - mid, row: Double(row) - Double(rows - 1) / 2, t: t, still: still)
                    lit = max(lit * (1 - 0.7 * shapeMix), mark * shapeMix)
                }
                // the hole: dark (shallower where the idle ring passes), with a thin lit lip on its lower edge
                g.opacity = 1 - min(0.75, lit * 1.5)
                g.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(ink.opacity(0.52)))
                g.opacity = 1
                var lip = Path()
                lip.addArc(center: CGPoint(x: x, y: y - 0.25), radius: 2.6, startAngle: .radians(0.5), endAngle: .radians(2.64), clockwise: false)
                g.stroke(lip, with: .color(.white.opacity(0.2)), lineWidth: 0.7)
                // above a third it starts to glow: light through the hole and a little around it
                let glow = min(1, max(0, (lit - 0.3) / 0.6))
                if glow > 0.01 {
                    let c = light[Int((glow * 15).rounded())]
                    g.opacity = glow * 0.24
                    g.fill(Path(ellipseIn: CGRect(x: x - 4.4, y: y - 4.4, width: 8.8, height: 8.8)), with: .color(c))
                    g.opacity = min(1, glow * 1.6)
                    g.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(c))
                }
            }
        }
        g.opacity = 1
    }
}

extension TalkMetrics {
    /// How lit a hole is by the grill's mark, in holes from the middle (column and row).
    /// Thinking: three dots (3 holes wide, the middle two rows), five holes apart, lighting up in turn (0.35 s each, like the typing
    /// dots). Answered: a tick, a short stroke down to the bottom row and a long one up to the top.
    static func glyphLight(_ glyph: TalkGlyph, col: Double, row: Double, t: Double, still: Bool) -> Double {
        switch glyph {
        case .none:
            return 0
        case .thinking:
            var best = 0.0
            let phase = (t / 1.05).truncatingRemainder(dividingBy: 1)
            for i in 0..<3 {
                let cx = Double(i - 1) * 5
                guard abs(col - cx) <= 1.2, abs(row) <= 0.6 else { continue }
                var gap = abs(phase - Double(i) / 3)
                gap = min(gap, 1 - gap)
                let pulse = still ? 0.6 : 0.45 + 0.55 * exp(-pow(gap * 6, 2))
                best = max(best, pulse)
            }
            return best
        case .answered:
            func near(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
                let (ax, ay) = a, (bx, by) = b
                let dx = bx - ax, dy = by - ay
                let k = max(0, min(1, ((col - ax) * dx + (row - ay) * dy) / (dx * dx + dy * dy)))
                return hypot(col - (ax + k * dx), row - (ay + k * dy))
            }
            let d = min(near((-3, 0), (-1, 1.5)), near((-1, 1.5), (3, -1.5)))
            return d <= 0.6 ? 0.95 : 0
        }
    }
}

/// The mark the grill can show.
enum TalkGlyph: Equatable {
    case none, thinking, answered
}

/// The lean and the grill, one loop (the reference's 60-a-second rAF).
@MainActor @Observable
final class TalkMotion {
    var frame = 0
    // One per line: the observation macros can't take `var a = 0, b = 0`.
    var tx = 0.0
    var ty = 0.0
    var time = 0.9
    var mix = 0.0
    @ObservationIgnored var cols = 30
    @ObservationIgnored var lv: [Double] = Array(repeating: 0, count: 30)
    @ObservationIgnored var pk: [Double] = Array(repeating: 0, count: 30)
    @ObservationIgnored var pingAt = -1e9
    @ObservationIgnored var hearing = false
    @ObservationIgnored var level: Double?
    @ObservationIgnored var glyph: TalkGlyph = .none
    /// The mark being faded in or out (stays put while it fades out).
    @ObservationIgnored var shownGlyph: TalkGlyph = .none
    @ObservationIgnored var glyphMix = 0.0
    @ObservationIgnored private var heard = 0.0
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private let ticker = FrameTicker()

    func configure(cols: Int) {
        let n = max(8, cols)
        guard n != self.cols else { return }
        self.cols = n
        lv = Array(repeating: 0, count: n)
        pk = Array(repeating: 0, count: n)
    }

    func start() {
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    func show(_ glyph: TalkGlyph) {
        self.glyph = glyph
        if glyph != .none { shownGlyph = glyph }
        frame &+= 1
    }

    func ping() {
        pingAt = CACurrentMediaTime()
        frame &+= 1
    }

    private func step(_ link: CADisplayLink) {
        let ms = link.timestamp
        if ms - last < 0.015 { return } // 60 a second at most
        last = ms
        let t = ms
        let gx = 0.42 * sin(t * 0.52)
        let gy = 0.3 * sin(t * 0.37 + 1.1)
        tx += (gx - tx) * 0.07
        ty += (gy - ty) * 0.07
        mix += ((hearing ? 1 : 0) - mix) * 0.16
        glyphMix += ((glyph == .none ? 0 : 1) - glyphMix) * 0.16
        // Your voice drives the meter when there is one; otherwise the reference's made-up envelope.
        let env: Double
        if let level {
            heard += (level - heard) * 0.35
            env = 0.15 + 0.85 * heard
        } else {
            env = 0.3 + 0.6 * abs(sin(t * 2.9) * sin(t * 1.3 + 0.6))
        }
        for col in 0..<cols {
            let c = Double(col)
            let want = hearing ? env * pow(abs(sin(t * 6.1 + c * 0.83) * sin(t * 2.3 + c * 0.31)), 0.7) : 0
            lv[col] += (want - lv[col]) * (want > lv[col] ? 0.5 : 0.14)
            pk[col] = max(lv[col], pk[col] - 0.012)
        }
        time = t
        frame &+= 1
    }
}
