import SwiftUI

// Construct Design · pixel-eyes, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=pixel-eyes
//
// A field of pale squares (14 across, 10 down) with a pair of eyes set in lit ones: Veya Health's little face,
// sitting in the gap above the pebbles on Home. They blink (every 3.4s), and wander (a step every 1.3s).
// Press and hold anywhere on the field and they become a level meter, as if you were talking to it; let go
// and it squints for a moment (0.62s, the squint sliding side to side), then answers with small eyes and a
// mouth that moves (1.7s). Each square switches on or off by itself; a change of shape runs through the field
// in a quick stagger (9ms a column, 5.4ms a row), so the shape is never faded as one picture. A square's
// colour changes over 80ms (linear) and a lit one swells to 103% over 180ms (cubic-bezier(.3, 1.35, .45, 1)).
// Left alone it listens and answers by itself every few seconds, and stops for six seconds after a touch.
//
// Veya Health's version: only the lit squares show, in the pebbles' purple (no field of pale squares behind), no
// outer glow (no shadows in the app), a soft tick on press and release through BoardSound with a haptic.
// No pointer to follow on a phone, so the eyes only wander. Reduced motion: the eyes are open and still;
// a hold shows one still meter, the answer one still face; it doesn't listen by itself.

@MainActor
@Observable
final class PixelEyesMotion {
    enum Mode { case idle, listen, think, speak }

    static let cols = 14
    static let rows = 10
    static let count = 140

    /// Bumped whenever the field needs drawing again.
    var frame: Int = 0
    var mode: Mode = .idle

    @ObservationIgnored var reduced = false
    /// How often it listens by itself; 0 = never.
    @ObservationIgnored var pace: Double = 1
    @ObservationIgnored var onTalk: ((Bool) -> Void)?
    /// Whether each square is lit, and when it last switched (ms).
    @ObservationIgnored private(set) var lit: [Bool] = PixelEyesMotion.idleShape.map { $0 == 1 }
    @ObservationIgnored private(set) var switchedAt: [Double] = Array(repeating: -10_000, count: 140)
    @ObservationIgnored private var planned: [UInt8] = Array(repeating: 0, count: 140)
    @ObservationIgnored private var due: [Double] = Array(repeating: -1, count: 140)
    @ObservationIgnored private var lastSwitch: Double = -10_000
    @ObservationIgnored private var last: Double = 0
    @ObservationIgnored private var t0: Double = -1
    @ObservationIgnored private var since: Double = 0
    @ObservationIgnored private var lastMode: Mode = .idle
    @ObservationIgnored private var lastCheck: Double = 0
    @ObservationIgnored private var holding = false
    @ObservationIgnored private var quiet: Double = 0
    @ObservationIgnored private var nextAt: Double = -1
    @ObservationIgnored private var timers: [Task<Void, Never>] = []
    @ObservationIgnored private var running = false
    @ObservationIgnored private let ticker = FrameTicker()

    static func now() -> Double { CACurrentMediaTime() * 1000 }

    // MARK: Running

    func start() {
        guard !running else { return }
        if reduced {
            still()
            return
        }
        running = true
        for i in 0..<Self.count { planned[i] = lit[i] ? 1 : 0 }
        due = Array(repeating: -1, count: Self.count)
        // Time runs from the first frame, so the first shape drawn is the one already showing.
        t0 = -1
        last = 0
        lastMode = mode
        if nextAt < 0 { nextAt = Self.now() + 4200 }
        ticker.start { [weak self] _ in self?.step() }
    }

    func stop() {
        running = false
        ticker.stop()
    }

    private func step() {
        let now = Self.now()
        var changed = false
        for i in 0..<Self.count where due[i] >= 0 && now >= due[i] {
            due[i] = -1
            let on = planned[i] == 1
            if lit[i] != on {
                lit[i] = on
                switchedAt[i] = now
                lastSwitch = now
                changed = true
            }
        }
        // Left alone, it listens and answers by itself (checked every 250ms).
        if now - lastCheck >= 250 {
            lastCheck = now
            if pace > 0, !holding, mode == .idle, now >= quiet, now >= nextAt {
                setMode(.listen)
                later(1500) { [weak self] in self?.answer() }
            }
        }
        if now - last >= 33 {
            last = now
            plan(now)
        }
        // Keep drawing while a square is still changing colour or size.
        if changed || now - lastSwitch < 200 { frame &+= 1 }
    }

    /// Which squares should be lit now; a square that should change is given its moment.
    private func plan(_ now: Double) {
        if t0 < 0 {
            t0 = now
            since = now
        }
        let m = mode
        let sweep = m != lastMode
        if sweep { since = now }
        lastMode = m
        var bm = [UInt8](repeating: 0, count: Self.count)
        switch m {
        case .listen:
            Self.drawMeter(&bm, now)
        case .speak:
            Self.drawSpeak(&bm, now)
        case .think:
            let dx = [-1, 0, 1, 0][Int((now - since) / 170) % 4]
            for ox in [2, 8] {
                for c in 0..<4 {
                    for r in 0..<2 { Self.put(&bm, ox + c + dx, 4 + r) }
                }
            }
        case .idle:
            let wander = Self.wander[Int((now - t0) / 1300) % Self.wander.count]
            let b = (now - t0 + 1700).truncatingRemainder(dividingBy: 3400)
            let open = b < 270 ? [2, 1, 0, 0, 1, 2][Int(b / 45)] : 3
            Self.drawEyes(&bm, wander.0, wander.1, open)
        }
        for i in 0..<Self.count where bm[i] != planned[i] {
            planned[i] = bm[i]
            // A change of shape runs through the field in a quick stagger; inside a shape, squares answer at once.
            let col = Double(i % Self.cols)
            let row = Double(i / Self.cols)
            due[i] = sweep ? now + (col + row * 0.6) * 9 : now
        }
    }

    // MARK: Talking

    func down() {
        guard !holding else { return }
        holding = true
        quiet = Self.now() + 6000
        cancelTimers()
        setMode(.listen)
        BoardSound.pixelTick(pressed: true)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        onTalk?(true)
    }

    func up() {
        guard holding else { return }
        holding = false
        quiet = Self.now() + 6000
        BoardSound.pixelTick(pressed: false)
        onTalk?(false)
        answer()
    }

    private func answer() {
        setMode(.think)
        later(620) { [weak self] in
            guard let self else { return }
            self.setMode(.speak)
            self.later(1700) { [weak self] in
                guard let self else { return }
                self.setMode(.idle)
                self.nextAt = Self.now() + 3600 / max(0.4, self.pace > 0 ? self.pace : 1)
            }
        }
    }

    private func setMode(_ m: Mode) {
        mode = m
        if reduced { still() }
    }

    /// Reduced motion: each state is one still shape.
    private func still() {
        var bm = [UInt8](repeating: 0, count: Self.count)
        switch mode {
        case .listen: Self.drawMeter(&bm, 1234)
        case .speak: Self.drawSpeak(&bm, 700)
        case .think: Self.drawEyes(&bm, 0, 0, 1)
        case .idle: Self.drawEyes(&bm, 0, 0, 3)
        }
        for i in 0..<Self.count {
            lit[i] = bm[i] == 1
            switchedAt[i] = -10_000
        }
        frame &+= 1
    }

    private func later(_ ms: Double, _ action: @escaping @MainActor () -> Void) {
        timers.append(Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(ms)))
            guard !Task.isCancelled else { return }
            action()
        })
    }

    private func cancelTimers() {
        timers.forEach { $0.cancel() }
        timers = []
    }

    // MARK: The shapes (the design's bitmaps)

    /// Four wide: .XX. is 6, XXXX is 15.
    private static let eye = [6, 15, 15, 15, 15, 6]
    private static let eyeSmall = [6, 15, 15, 6]
    private static let wander: [(Int, Int)] = [(0, 0), (1, 0), (0, 0), (-1, 0), (0, 0), (0, -1), (1, -1), (0, 0), (-1, 1), (0, 0)]

    static let idleShape: [UInt8] = {
        var bm = [UInt8](repeating: 0, count: 140)
        drawEyes(&bm, 0, 0, 3)
        return bm
    }()

    private static func put(_ bm: inout [UInt8], _ c: Int, _ r: Int) {
        if c >= 0, c < cols, r >= 0, r < rows { bm[r * cols + c] = 1 }
    }

    /// open: 3 = the whole eye, 2 and 1 = closing, 0 = a line.
    private static func drawEyes(_ bm: inout [UInt8], _ dx: Int, _ dy: Int, _ open: Int) {
        let from = open == 3 ? 0 : open == 2 ? 1 : open == 1 ? 2 : 3
        let to = open == 3 ? 5 : open == 2 ? 4 : 3
        for ox in [2, 8] {
            guard from <= to else { continue }
            for r in from...to {
                let mask = open == 3 ? eye[r] : 15
                for c in 0..<4 where mask & (8 >> c) != 0 { put(&bm, ox + c + dx, 2 + r + dy) }
            }
        }
    }

    private static func drawMeter(_ bm: inout [UInt8], _ t: Double) {
        for c in 0..<cols {
            let env: Double = pow(sin(Double.pi * (Double(c) + 0.5) / Double(cols)), 0.7)
            let lv: Double = abs(sin(t * 0.011 + Double(c) * 0.9) * sin(t * 0.0047 + Double(c) * 2.3))
            let h = max(1, Int((env * (1.2 + 7 * lv)).rounded()))
            let top = 5 - Int((Double(h) / 2).rounded(.up))
            for k in 0..<h { put(&bm, c, top + k) }
        }
    }

    private static func drawSpeak(_ bm: inout [UInt8], _ t: Double) {
        for ox in [2, 8] {
            for (r, mask) in eyeSmall.enumerated() {
                for c in 0..<4 where mask & (8 >> c) != 0 { put(&bm, ox + c, 1 + r) }
            }
        }
        let envelope: [Double] = [0.5, 0.85, 1, 1, 0.85, 0.5]
        for i in 0..<6 {
            let lv: Double = abs(sin(t * 0.012 + Double(i) * 1.7) * sin(t * 0.0043 + Double(i)))
            let h = max(1, Int((envelope[i] * (1 + 2.4 * lv)).rounded()))
            let top = 7 - h / 2
            for k in 0..<h { put(&bm, 4 + i, top + k) }
        }
    }
}

struct PixelEyes: View {
    /// The lit squares: the pebbles' purple.
    var accent: Color = Theme.Card.myHealth
    /// The side of a square, in points.
    var cell: CGFloat = 23
    /// How often it listens by itself; 0 = never.
    var pace: Double = 1
    var onTalk: ((Bool) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = PixelEyesMotion()

    private var gap: CGFloat { cell * 0.11 }
    private var size: CGSize {
        CGSize(width: cell * 14 + gap * 13, height: cell * 10 + gap * 9)
    }

    var body: some View {
        let frame = motion.frame
        Canvas { ctx, _ in
            _ = frame
            draw(&ctx)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(RoundedRectangle(cornerRadius: cell * 0.3, style: .continuous))
        // Held: it listens; let go (or scroll away) and it answers. The long press never completes, so the
        // press lasts as long as the finger does.
        .onLongPressGesture(minimumDuration: 600, maximumDistance: 40, perform: {}, onPressingChanged: { pressing in
            if pressing { motion.down() } else { motion.up() }
        })
        .onAppear {
            motion.reduced = reduceMotion
            motion.pace = reduceMotion ? 0 : pace
            motion.onTalk = onTalk
            motion.start()
        }
        .onDisappear { motion.stop() }
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if visible { motion.start() } else { motion.stop() }
        }
        .accessibilityElement()
        .accessibilityLabel("Veya Health's face")
        .accessibilityValue(motion.mode == .listen ? "Listening" : motion.mode == .speak ? "Answering" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Makes it listen, then answer")
        .accessibilityAction {
            motion.down()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                motion.up()
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext) {
        let now = PixelEyesMotion.now()
        let radius = cell * 0.22
        for i in 0..<PixelEyesMotion.count {
            guard motion.lit[i] || now - motion.switchedAt[i] < 200 else { continue }
            let isLit = motion.lit[i]
            let since = now - motion.switchedAt[i]
            // Colour over 80ms, linear; size over 180ms on cubic-bezier(.3, 1.35, .45, 1).
            let p = min(1, max(0, since / 80))
            let q = Self.bezier(min(1, max(0, since / 180)))
            let litness = isLit ? p : 1 - p
            let scale = isLit ? 1 + 0.03 * q : 1.03 - 0.03 * q
            let col = CGFloat(i % PixelEyesMotion.cols)
            let row = CGFloat(i / PixelEyesMotion.cols)
            let base = CGRect(x: col * (cell + gap), y: row * (cell + gap), width: cell, height: cell)
            let rect = base.insetBy(dx: cell * (1 - scale) / 2, dy: cell * (1 - scale) / 2)
            let shape = Path(roundedRect: rect, cornerRadius: radius * scale, style: .continuous)
            // Only the lit squares show (no field of pale ones): an unlit square fades out over the same 80ms.
            ctx.fill(shape, with: .color(accent.opacity(litness)))
            // A soft top light and a darker bottom line, as the design's lit square.
            var inner = ctx
            inner.clip(to: shape)
            inner.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1)),
                       with: .color(.white.opacity(0.34 * litness)))
            inner.fill(Path(CGRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1)),
                       with: .color(.black.opacity(0.12 * litness)))
        }
    }

    /// cubic-bezier(.3, 1.35, .45, 1) at x.
    private static func bezier(_ x: Double) -> Double {
        func at(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var lo: Double = 0
        var hi: Double = 1
        for _ in 0..<16 {
            let mid = (lo + hi) / 2
            if at(mid, 0.3, 0.45) < x { lo = mid } else { hi = mid }
        }
        return at((lo + hi) / 2, 1.35, 1)
    }
}
