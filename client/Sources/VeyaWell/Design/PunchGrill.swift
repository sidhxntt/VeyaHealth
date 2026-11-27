import SwiftUI

// Construct Design · punch-grill, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=punch-grill

/// A moulded plastic plate with rows of punched holes, as a button. A sound is always moving through it:
/// a wave crosses from the left, the holes it reaches open wider and darker, and at its crest light comes
/// through them. Put a finger on it and the holes under it glow while rings run out from where it's been;
/// pressing sends a burst from that spot, the plate dips, and there's a soft thump. Left alone, a ring
/// starts somewhere new every couple of seconds. The plate leans toward the finger and its light and
/// shadow move with it.
///
/// Here it's shaped to the button it is: a capsule of `rows` rows, as many holes across as fit, with the
/// label on top. `action` runs on release, a moment after the burst, so the dip shows.
/// Reduce Motion: the wave stands still and the plate doesn't lean; the holes under a finger still glow
/// and a burst lights the plate for a moment. It pauses off screen and when the app isn't active.
struct PunchGrill<Label: View>: View {
    var tone: Color
    /// The holes, the wall's shade and the shadows: a deep shade of the plate's own colour.
    var ink: Color
    /// The first light through a hole; it warms to white at the crest.
    var glint: Color
    var rows: Int
    var sound: Bool
    var autoplay: Bool
    var action: () -> Void
    var label: Label

    init(
        tone: Color = Color(hex: 0x6D55C9),
        ink: Color = Color(hex: 0x1B0A3D),
        glint: Color = Color(red: 196 / 255, green: 182 / 255, blue: 1),
        rows: Int = 3,
        sound: Bool = true,
        autoplay: Bool = true,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.tone = tone
        self.ink = ink
        self.glint = glint
        self.rows = rows
        self.sound = sound
        self.autoplay = autoplay
        self.action = action
        self.label = label()
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    /// On a tilting card (the quest plane), the plate lies flat on the card and turns with it.
    @Environment(\.onQuestPlane) private var onPlane
    @Environment(\.scenePhase) private var phase
    @State private var field = PunchField()
    @State private var size = CGSize(width: 160, height: 48)
    @State private var onScreen = true
    @State private var dipped = false
    @State private var down = false
    @State private var lastBurst = -1e9

    private typealias M = PunchMetrics
    private var cols: Int { max(4, Int((size.width - 2 * M.side) / M.pitch)) }
    private var R: Int { max(1, rows) }
    private var grid: CGSize { CGSize(width: CGFloat(cols) * M.pitch, height: CGFloat(R) * M.pitch) }
    private var origin: CGPoint { CGPoint(x: (size.width - grid.width) / 2, y: (size.height - grid.height) / 2) }
    private var running: Bool { !reduced && onScreen && phase == .active }
    private var wall: Color { tone.mix(with: ink, by: 0.34) }
    private var light: [Color] { (0..<16).map { glint.mix(with: .white, by: Double($0) / 15) } }

    var body: some View {
        Button {
            // Enter or Space, or VoiceOver: a burst from the middle, as the reference's keyboard does.
            if CACurrentMediaTime() - lastBurst > 0.6 {
                burst(at: CGPoint(x: Double(cols - 1) / 2, y: Double(R - 1) / 2), byHand: true)
            }
            Task {
                try? await Task.sleep(for: .milliseconds(160))
                action()
            }
        } label: {
            plate
        }
        .buttonStyle(Bare())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !down {
                        down = true
                        burst(at: hole(value.startLocation), byHand: true)
                    }
                    point(value.location)
                }
                .onEnded { _ in
                    down = false
                    field.leave()
                }
        )
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onScrollVisibilityChange(threshold: 0.05) { onScreen = $0 }
        .onAppear { run() }
        .onDisappear { field.stop() }
        .onChange(of: running) { run() }
        .onChange(of: cols) { run() }
    }

    private func run() {
        field.configure(cols: cols, rows: R, autoplay: autoplay)
        if running { field.start() } else { field.stop() }
    }

    // MARK: The plate

    private var plate: some View {
        // On a tilting card it doesn't lean or drift on its own: it lies flat on the card, and the card's
        // perspective turns it, wall, shadow and light with it.
        let tx = reduced || onPlane ? 0 : field.tx
        let ty = reduced || onPlane ? 0 : field.ty
        let own: Double = onPlane ? 0 : 1
        return ZStack {
            // Its shadow on the table slides away from the lean.
            Capsule()
                .fill(ink.opacity(0.4))
                .padding(.leading, size.width * 0.06)
                .padding(.trailing, size.width * 0.02)
                .padding(.top, size.height * 0.14)
                .padding(.bottom, -size.height * 0.08)
                .blur(radius: 11)
                .offset(x: tx * -6 + 4, y: ty * -4 + 8)

            ZStack {
                // The side wall that shows as it leans (the reference's three stacked shadows).
                ForEach([3, 2, 1], id: \.self) { (k: Int) in
                    Capsule()
                        .fill(wall)
                        .offset(x: tx * -2 * CGFloat(k), y: 2.5 * CGFloat(k) + ty * CGFloat(k))
                }
                Capsule().fill(tone)
                    .shadow(color: ink.opacity(0.34), radius: 6, y: 12)
                // A lit top-left edge and a shaded bottom-right one.
                Capsule()
                    .strokeBorder(LinearGradient(stops: [
                        .init(color: .white.opacity(0.38), location: 0),
                        .init(color: .white.opacity(0.08), location: 0.3),
                        .init(color: ink.opacity(0.1), location: 0.7),
                        .init(color: ink.opacity(0.26), location: 1),
                    ], startPoint: .top, endPoint: .bottom), lineWidth: 2)
                    .blur(radius: 0.75)
                // The light on it, moving against the lean.
                Capsule()
                    .fill(RadialGradient(
                        colors: [.white.opacity(0.26), .white.opacity(0)],
                        center: UnitPoint(x: 0.16 - tx * 0.26, y: 0.02 - ty * 0.16),
                        startRadius: 0, endRadius: max(size.width, size.height) * 0.49))
                Capsule()
                    .fill(LinearGradient(stops: [
                        .init(color: .white.opacity(0.07), location: 0),
                        .init(color: .white.opacity(0), location: 0.4),
                        .init(color: ink.opacity(0.17), location: 1),
                    ], startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1)))
                holes
                label
                    .shadow(color: ink.opacity(0.35), radius: 2, y: 1)
            }
            .rotation3DEffect(.degrees(ty * -7 * own), axis: (x: 1, y: 0, z: 0), perspective: size.width / 1200)
            .rotation3DEffect(.degrees(tx * 8 * own), axis: (x: 0, y: 1, z: 0), perspective: size.width / 1200)
            .scaleEffect(dipped ? 0.975 : 1)
        }
        .contentShape(Capsule())
    }

    private var holes: some View {
        let tick = field.frame // redraw on every tick
        return Canvas { context, _ in
            _ = tick
            PunchMetrics.draw(in: &context, field: field, cols: cols, rows: R, still: reduced, ink: ink, light: light)
        }
        .frame(width: grid.width, height: grid.height)
        .allowsHitTesting(false)
    }

    // MARK: Touch

    private func hole(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / grid.width * CGFloat(cols) - 0.5,
                y: (p.y - origin.y) / grid.height * CGFloat(R) - 0.5)
    }

    private func point(_ p: CGPoint) {
        let h = hole(p)
        field.move(px: h.x, py: h.y,
                   gx: max(-1, min(1, (p.x - size.width / 2) / size.width)),
                   gy: max(-1, min(1, (p.y - size.height / 2) / size.height)))
    }

    /// A burst from a point of the grid (in holes); the plate dips for a moment.
    private func burst(at h: CGPoint, byHand: Bool) {
        lastBurst = CACurrentMediaTime()
        field.burst(x: h.x, y: h.y, byHand: byHand, still: reduced)
        guard byHand else { return }
        if sound { BoardSound.punchThump() }
        withAnimation(.easeOut(duration: 0.07)) { dipped = true }
        Task {
            try? await Task.sleep(for: .milliseconds(130))
            withAnimation(.timingCurve(0.3, 1.6, 0.5, 1, duration: 0.38)) { dipped = false }
        }
    }

    /// No press effect of its own: the plate's dip is the press.
    private struct Bare: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }
}

/// The reference's numbers, and the hole drawing. (Not in the generic view: generic types can't keep
/// static stored properties.)
enum PunchMetrics {
    /// Points between holes.
    static let pitch: CGFloat = 12.5
    /// A hole's radius at rest.
    static let hole: CGFloat = 3.3
    /// From the capsule's ends to the first hole's cell (the reference's 30, made to fit a button).
    static let side: CGFloat = 18
    /// Where the rings start when it plays by itself, as fractions of the grid.
    static let spots: [(Double, Double)] = [(0.22, 0.3), (0.78, 0.64), (0.5, 0.2), (0.3, 0.8), (0.86, 0.26), (0.6, 0.72)]

    @MainActor
    static func draw(in g: inout GraphicsContext, field: PunchField, cols C: Int, rows R: Int, still: Bool, ink: Color, light: [Color]) {
        let t = still ? 0.9 : field.time
        let now = field.now
        let gain = 1.0
        let live = field.rings.filter { now - $0.at < 1.9 }
        for col in 0..<C {
            for row in 0..<R {
                // The travelling wave: a front that bends a little as it crosses.
                let front = sin(Double(col) * 0.34 + sin(Double(row) * 0.5 + t * 0.7) * 1.1 - t * 2.5)
                var d = pow(max(0, front), 1.7) * 0.76 * gain
                for r in live {
                    let age = now - r.at
                    let dist = hypot(Double(col) - r.x, Double(row) - r.y)
                    d += r.amp * exp(-pow(dist - age * r.speed, 2) / 3.2) * max(0, 1 - age / 1.9)
                }
                if field.over {
                    let dx = Double(col) - field.px, dy = Double(row) - field.py
                    d += 0.95 * exp(-(dx * dx + dy * dy) / 5.5)
                }
                d = min(1.25, d + field.flash)
                let x = (CGFloat(col) + 0.5) * pitch
                let y = (CGFloat(row) + 0.5) * pitch
                let open = min(1, d)
                let rad = hole * (1 + 0.38 * open)
                // The hole: wider and darker as the wave reaches it, a thin lit lip on its lower edge.
                g.opacity = 1
                g.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)),
                       with: .color(ink.opacity(0.44 + 0.3 * open)))
                var lip = Path()
                lip.addArc(center: CGPoint(x: x, y: y - 0.3), radius: rad + 0.15,
                           startAngle: .radians(0.5), endAngle: .radians(2.64), clockwise: false)
                g.stroke(lip, with: .color(.white.opacity(0.22)), lineWidth: 0.8)
                // Past halfway, light comes through, and spills a little around it.
                let glow = min(1, max(0, (d - 0.5) / 0.45))
                if glow > 0.01 {
                    let c = light[Int((glow * 15).rounded())]
                    g.opacity = glow * 0.24
                    let wide = rad * 1.75
                    g.fill(Path(ellipseIn: CGRect(x: x - wide, y: y - wide, width: wide * 2, height: wide * 2)), with: .color(c))
                    g.opacity = min(1, glow * 1.6)
                    g.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)), with: .color(c))
                }
            }
        }
        g.opacity = 1
    }
}

/// The grill's clock, its rings, the finger and the lean.
@MainActor @Observable
final class PunchField {
    struct Ring {
        var x: Double, y: Double, at: Double, amp: Double, speed: Double
    }

    /// Bumped every tick, so the holes redraw.
    var frame = 0
    var time = 0.9
    var now = CACurrentMediaTime()
    var rings: [Ring] = []
    // One per line: the observation macros can't take `var a = 0, b = 0`.
    var tx = 0.0
    var ty = 0.0
    var px = -99.0
    var py = -99.0
    var over = false
    var flash = 0.0

    @ObservationIgnored private var gx = 0.0
    @ObservationIgnored private var gy = 0.0
    @ObservationIgnored private var lastTrail = 0.0
    @ObservationIgnored private var lastTouch = -1e9
    @ObservationIgnored private var nextAuto = 0.0
    @ObservationIgnored private var spot = 0
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var started = CACurrentMediaTime()
    @ObservationIgnored private var cols = 10
    @ObservationIgnored private var rows = 3
    @ObservationIgnored private var autoplay = true
    @ObservationIgnored private var still = false
    @ObservationIgnored private let ticker = FrameTicker()

    func configure(cols: Int, rows: Int, autoplay: Bool) {
        self.cols = cols
        self.rows = rows
        self.autoplay = autoplay
    }

    func start() {
        still = false
        started = CACurrentMediaTime()
        nextAuto = started + 0.9
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() {
        ticker.stop()
    }

    private func step(_ link: CADisplayLink) {
        let ms = link.timestamp
        if ms - last < 0.015 { return }
        last = ms
        now = CACurrentMediaTime()
        let t = now - started + 0.9
        if !over {
            gx = 0.4 * sin(t * 0.5)
            gy = 0.3 * sin(t * 0.36 + 1.2)
        }
        tx += (gx - tx) * 0.08
        ty += (gy - ty) * 0.08
        // By itself: a ring from the next fixed spot, unless someone was just here.
        if autoplay && now - lastTouch > 2.6 && now > nextAuto {
            nextAuto = now + 2.1
            let s = PunchMetrics.spots[spot % PunchMetrics.spots.count]
            spot += 1
            rings.append(Ring(x: s.0 * Double(cols - 1), y: s.1 * Double(rows - 1), at: now, amp: 0.95, speed: 12))
        }
        rings.removeAll { now - $0.at >= 1.9 }
        time = t
        frame &+= 1
    }

    func move(px: Double, py: Double, gx: Double, gy: Double) {
        self.px = px
        self.py = py
        over = true
        lastTouch = CACurrentMediaTime()
        self.gx = gx
        self.gy = gy
        let t = CACurrentMediaTime()
        if t - lastTrail > 0.15 {
            lastTrail = t
            rings.append(Ring(x: px, y: py, at: t, amp: 0.5, speed: 10))
        }
        now = t
        frame &+= 1
    }

    func leave() {
        over = false
        frame &+= 1
    }

    func burst(x: Double, y: Double, byHand: Bool, still: Bool) {
        let t = CACurrentMediaTime()
        rings.append(Ring(x: x, y: y, at: t, amp: byHand ? 1.5 : 0.95, speed: byHand ? 19 : 12))
        if rings.count > 14 { rings.removeFirst() }
        lastTouch = t
        now = t
        // Under Reduce Motion a burst is one lit frame, then the still plate again.
        if still {
            flash = 0.7
            frame &+= 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                self?.flash = 0
                self?.rings = []
                self?.frame &+= 1
            }
        }
    }
}
