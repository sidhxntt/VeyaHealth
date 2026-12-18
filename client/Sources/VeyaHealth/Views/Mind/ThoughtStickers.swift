import SwiftUI

// Construct Design · reactions, ported to SwiftUI for Mind's "Today's thought". Its motion is tuned by
// hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=reactions

/// Today's thought with reactions as stickers. The thought is just type on the card; a row of die-cut
/// stickers waits under it. Grab one and throw it at the thought: it leaves with the speed of your hand,
/// slaps down where the throw carries it, squashes, rocks to a stop a little crooked and stays there. The
/// thought takes the knock. A fresh sticker pops into the row. Stuck stickers can be slid somewhere else,
/// or peeled off: tap one, or drag it back down, and it comes away.
/// What's stuck is kept for each thought (`mind.thoughtStickers`). It doesn't play by itself here.
/// VoiceOver: a sticker in the row throws itself at the thought; a stuck one peels off.
/// Reduce Motion: stickers change place at once and nothing flies.
struct ThoughtStickersCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let thought: String
    let onAnother: () -> Void

    init(thought: String, onAnother: @escaping () -> Void) {
        self.thought = thought
        self.onAnother = onAnother
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("mind.thoughtStickers") private var saved = "{}"
    @State private var board = StickerBoard()
    @State private var knock = CGSize.zero

    private static let space = "thoughtStickers"

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Today's thought", systemImage: "quote.opening")
                        .font(Typography.caption)
                        .foregroundStyle(photoTheme.map { $0.light ? MindStyle.deep : MindStyle.light } ?? MindStyle.deep)
                    Spacer()
                    Button(action: onAnother) {
                        Label("Another", systemImage: "arrow.triangle.2.circlepath")
                            .font(Typography.caption)
                            .foregroundStyle(photoTheme.map { $0.light ? MindStyle.deep : MindStyle.light } ?? MindStyle.deep)
                    }
                    .buttonStyle(.plain)
                }
                Text(thought)
                    .font(Typography.cardTitle)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(knock)
                    .contentTransition(.opacity)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { board.message = $0 }
                // The row of stickers sits here.
                Color.clear.frame(height: 76)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { board.size = $0 }

            ForEach(board.items) { item in
                sticker(item)
            }
        }
        .coordinateSpace(.named(Self.space))
        .background(photoTheme.map { AnyShapeStyle($0.cream.opacity(0.1)) } ?? AnyShapeStyle(LinearGradient(colors: [MindStyle.light.opacity(0.35), Color.white.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1).allowsHitTesting(false))
        .onAppear { setUp() }
        .onDisappear { board.stop() }
        .onChange(of: thought) { board.load(StickerStore.stuck(for: thought, in: saved)) }
        .onChange(of: board.size) { board.layOut() }
        .onChange(of: board.message) { board.layOut() }
        .onChange(of: board.slaps) { knockMessage() }
    }

    private func setUp() {
        board.reduced = reduced
        board.onChange = { stuck in saved = StickerStore.save(stuck, for: thought, in: saved) }
        board.load(StickerStore.stuck(for: thought, in: saved))
    }

    /// The thought takes the knock: 5pt the way the sticker was going, springing back over 0.46 s.
    private func knockMessage() {
        guard !reduced else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { knock = board.knockDirection }
        withAnimation(.timingCurve(0.2, 1.9, 0.4, 1, duration: 0.46)) { knock = .zero }
    }

    // MARK: A sticker

    @ViewBuilder
    private func sticker(_ item: StickerBoard.Item) -> some View {
        let _ = board.frame
        if let b = board.bodies[item.id] {
            let held = board.held == item.id
            let kind = StickerBoard.kinds[item.kind]
            StickerArt(kind: kind)
                .frame(width: 64, height: 64)
                // Held: the far corner lifts off the page.
                .rotation3DEffect(.degrees(held ? -12 : 0), axis: (x: 1, y: 1, z: 0), anchor: UnitPoint(x: 0.2, y: 0.85), perspective: 0.27)
                .shadow(color: .black.opacity(held ? 0.28 : 0.16), radius: held ? 5 : 0.5, x: held ? -4 : 0, y: held ? 16 : 1)
                .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.38), value: held)
                .scaleEffect(b.s)
                .rotationEffect(.degrees(b.r))
                .opacity(item.st == .gone ? max(0, min(1, hypot(b.x - b.tx, b.y - b.ty) / 50)) : 1)
                .contentShape(Rectangle().size(width: 64, height: 64))
                .position(x: b.x, y: b.y)
                .zIndex(held ? 90 : item.st == .stuck ? 10 + Double(board.order(of: item.id)) : item.st == .gone ? 4 : 6)
                .allowsHitTesting(item.st != .gone)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                        .onChanged { value in
                            if board.held != item.id { board.grab(item.id, at: value.startLocation) }
                            board.drag(item.id, to: value.location, velocity: value.velocity)
                        }
                        .onEnded { value in
                            board.release(item.id, at: value.location, velocity: value.velocity)
                        }
                )
                .accessibilityElement()
                .accessibilityLabel(item.st == .tray ? "Throw the \(kind.name) sticker at the thought" : "\(kind.name) sticker, stuck. Activate to peel it off")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { item.st == .tray ? board.lob(item.id) : board.peel(item.id) }
        }
    }
}

// MARK: - The art

/// A die-cut sticker in a 64 × 64 box: the shape in its colour inside a 3.5pt white border, its word on it.
struct StickerArt: View {
    let kind: StickerBoard.Kind

    var body: some View {
        ZStack {
            shape
                .stroke(.white, style: StrokeStyle(lineWidth: 7, lineJoin: .round))
            shape.fill(.white)
            shape.fill(kind.color)
            if !kind.label.isEmpty {
                Text(kind.label)
                    .font(kind.label.count > 2 ? Typography.subtext : Typography.button)
                    .kerning(-0.2)
                    .foregroundStyle(kind.ink)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(width: 64, height: 64)
    }

    private var shape: Path {
        var p = Path()
        switch kind.shape {
        case .heart:
            p.move(to: CGPoint(x: 32, y: 55))
            p.addCurve(to: CGPoint(x: 6, y: 21.5), control1: CGPoint(x: 13, y: 41), control2: CGPoint(x: 6, y: 31))
            p.addCurve(to: CGPoint(x: 19, y: 8), control1: CGPoint(x: 6, y: 13.5), control2: CGPoint(x: 12, y: 8))
            p.addCurve(to: CGPoint(x: 32, y: 16), control1: CGPoint(x: 24.6, y: 8), control2: CGPoint(x: 29.2, y: 10.9))
            p.addCurve(to: CGPoint(x: 45, y: 8), control1: CGPoint(x: 34.8, y: 10.9), control2: CGPoint(x: 39.4, y: 8))
            p.addCurve(to: CGPoint(x: 58, y: 21.5), control1: CGPoint(x: 52, y: 8), control2: CGPoint(x: 58, y: 13.5))
            p.addCurve(to: CGPoint(x: 32, y: 55), control1: CGPoint(x: 58, y: 31), control2: CGPoint(x: 51, y: 41))
            p.closeSubpath()
        case .circle:
            p.addEllipse(in: CGRect(x: 7, y: 7, width: 50, height: 50))
        case .burst:
            for i in 0..<24 {
                let a = Double(i) / 24 * .pi * 2 - .pi / 2
                let r = i.isMultiple(of: 2) ? 28.0 : 22.5
                let pt = CGPoint(x: 32 + r * cos(a), y: 32 + r * sin(a))
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        case .square:
            p.addRoundedRect(in: CGRect(x: 8, y: 8, width: 48, height: 48), cornerSize: CGSize(width: 15, height: 15), style: .continuous)
        case .pill:
            p.addRoundedRect(in: CGRect(x: -6, y: 13, width: 76, height: 38), cornerSize: CGSize(width: 19, height: 19), style: .continuous)
        }
        return p
    }
}

// MARK: - Keeping them

/// What's stuck on each thought, as JSON in AppStorage: { thought: [[kind, x, y], …] } with x and y 0–1
/// across where stickers can stick.
enum StickerStore {
    static func stuck(for thought: String, in json: String) -> [StickerBoard.Saved] {
        guard let data = json.data(using: .utf8),
              let all = try? JSONDecoder().decode([String: [[Double]]].self, from: data),
              let list = all[thought]
        else { return [] }
        return list.compactMap { v in v.count == 3 ? StickerBoard.Saved(kind: Int(v[0]), x: v[1], y: v[2]) : nil }
    }

    static func save(_ stuck: [StickerBoard.Saved], for thought: String, in json: String) -> String {
        var all = (json.data(using: .utf8).flatMap { try? JSONDecoder().decode([String: [[Double]]].self, from: $0) }) ?? [:]
        all[thought] = stuck.map { [Double($0.kind), $0.x, $0.y] }
        // Keep the last few thoughts only.
        if all.count > 12 {
            let drop = Array(all.keys.filter { $0 != thought }.prefix(all.count - 12))
            for key in drop { all[key] = nil }
        }
        guard let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) else { return json }
        return text
    }
}

// MARK: - The physics

/// The stickers and their springs (stiffness 190, damping 15: under critical, so a throw overshoots once).
@MainActor @Observable
final class StickerBoard {
    enum Shape { case heart, circle, burst, square, pill }
    struct Kind {
        let name: String
        let label: String
        let shape: Shape
        let color: Color
        var ink: Color = .white
    }
    enum State { case tray, stuck, gone }
    struct Item: Identifiable, Equatable {
        let id: Int
        let kind: Int
        var st: State
    }
    struct Body {
        var x: Double, y: Double, vx = 0.0, vy = 0.0
        var s: Double, vs = 0.0, r: Double, vr = 0.0
        var tx: Double, ty: Double, ts: Double, tr: Double
        var fly = false
        init(x: Double, y: Double, s: Double, r: Double) {
            self.x = x; self.y = y; self.s = s; self.r = r
            tx = x; ty = y; ts = s; tr = r
        }
    }
    struct Saved { let kind: Int; let x: Double; let y: Double }

    /// The reference's five, in Veya Health's colours, with words for a kind thought.
    static let kinds: [Kind] = [
        Kind(name: "Love", label: "", shape: .heart, color: Color(hex: 0xEC5B8F)),
        Kind(name: "Yes", label: "yes", shape: .circle, color: MindStyle.accent),
        Kind(name: "Wow", label: "wow", shape: .burst, color: Theme.Metric.yellow, ink: Theme.ink),
        Kind(name: "Hundred", label: "100", shape: .square, color: Theme.ink),
        Kind(name: "Keep it", label: "keep it", shape: .pill, color: Theme.good),
    ]

    var items: [Item] = []
    var frame = 0
    var held: Int?
    var size = CGSize.zero
    var message = CGRect.zero
    /// Bumped at each slap; the card knocks the thought `knockDirection`.
    var slaps = 0
    @ObservationIgnored var knockDirection = CGSize.zero
    @ObservationIgnored var bodies: [Int: Body] = [:]
    @ObservationIgnored var reduced = false
    @ObservationIgnored var onChange: (([Saved]) -> Void)?
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var lean: [Int: Double] = [:]
    @ObservationIgnored private var pending: [Saved] = []
    @ObservationIgnored private var grabbed: (dx: Double, dy: Double, sx: Double, sy: Double, moved: Double)?
    @ObservationIgnored private var spot = 0
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var running = false
    @ObservationIgnored private let ticker = FrameTicker()

    private let tilt = 12.0
    /// How many can stick; the oldest comes off.
    private let limit = 8
    private let trayScale = 0.82
    private let spots: [(Double, Double)] = [(1, 0.52), (0.12, 1), (0.7, 0), (0.6, 1), (0.36, 1), (0.99, 1)]

    private var n: Int { Self.kinds.count }
    /// Where a sticker can stick: over the thought (and the line above it), 30pt in from the sides.
    private var zone: CGRect {
        CGRect(x: 30, y: 26, width: Swift.max(10, Double(size.width) - 60), height: Swift.max(10, Double(message.maxY) - 26 + 4))
    }
    private var trayY: Double { Double(size.height) - 18 - 34 }

    private func slot(_ kind: Int) -> CGPoint {
        let step = n > 1 ? min(72, (Double(size.width) - 80) / Double(n - 1)) : 0
        return CGPoint(x: Double(size.width) / 2 + (Double(kind) - Double(n - 1) / 2) * step, y: trayY)
    }

    private func point(_ fx: Double, _ fy: Double) -> CGPoint {
        CGPoint(x: zone.minX + min(1, Swift.max(0, fx)) * zone.width, y: zone.minY + min(1, Swift.max(0, fy)) * zone.height)
    }

    private static func noise(_ n: Double) -> Double {
        let v = sin(n * 12.9898) * 43758.5453
        return (v - floor(v)) * 2 - 1
    }

    func order(of id: Int) -> Int { items.filter { $0.st == .stuck }.firstIndex { $0.id == id } ?? 0 }

    // MARK: Setting up

    /// Puts out the row and what's stuck on this thought.
    func load(_ saved: [Saved]) {
        pending = saved
        items = []
        bodies = [:]
        lean = [:]
        next = 0
        layOut()
    }

    /// Once the card has its size: the row and the saved stickers in their places; afterwards it only
    /// moves the row (and the stuck ones' targets) to the new size.
    func layOut() {
        guard size.width > 100, message.height > 0 else { return }
        if items.isEmpty {
            for k in 0..<n {
                let p = slot(k)
                items.append(Item(id: next, kind: k, st: .tray))
                bodies[next] = Body(x: p.x, y: p.y, s: trayScale, r: 0)
                next += 1
            }
            for s in pending where (0..<n).contains(s.kind) {
                let p = point(s.x, s.y)
                lean[next] = Self.noise(Double(next) + 1)
                items.append(Item(id: next, kind: s.kind, st: .stuck))
                bodies[next] = Body(x: p.x, y: p.y, s: 1, r: (lean[next] ?? 0) * tilt)
                next += 1
            }
            pending = []
        } else {
            for item in items where item.st == .tray {
                let p = slot(item.kind)
                bodies[item.id]?.tx = p.x
                bodies[item.id]?.ty = p.y
            }
            kick()
        }
        frame &+= 1
    }

    func stop() {
        ticker.stop()
        running = false
    }

    // MARK: The hand

    func grab(_ id: Int, at p: CGPoint) {
        guard let b = bodies[id], items.first(where: { $0.id == id })?.st != .gone else { return }
        grabbed = (Double(p.x) - b.x, Double(p.y) - b.y, Double(p.x), Double(p.y), 0)
        bodies[id]?.vx = 0
        bodies[id]?.vy = 0
        bodies[id]?.fly = false
        held = id
        kick()
    }

    func drag(_ id: Int, to p: CGPoint, velocity: CGSize) {
        guard held == id, var g = grabbed else { return }
        bodies[id]?.vx = Double(velocity.width)
        bodies[id]?.x = Double(p.x) - g.dx
        bodies[id]?.y = Double(p.y) - g.dy
        g.moved = Swift.max(g.moved, hypot(Double(p.x) - g.sx, Double(p.y) - g.sy))
        grabbed = g
    }

    func release(_ id: Int, at p: CGPoint, velocity: CGSize) {
        guard held == id, let g = grabbed, let b = bodies[id], let item = items.first(where: { $0.id == id }) else { return }
        held = nil
        grabbed = nil
        if g.moved < 6 {
            if item.st == .tray { lob(id) } else { peel(id) }
            return
        }
        // The throw: the hand's speed, and where it carries the sticker.
        let vx = Double(velocity.width), vy = Double(velocity.height)
        let lx = b.x + vx * 0.16, ly = b.y + vy * 0.16
        if ly < zone.maxY + 22 {
            stick(id, x: lx, y: ly, vx: vx, vy: vy)
        } else {
            bodies[id]?.vx = Swift.max(-2600, min(2600, vx))
            bodies[id]?.vy = Swift.max(-2600, min(2600, vy))
            if item.st == .stuck { peel(id) } else { kick() }
        }
    }

    /// Throw a sticker from the row at the next spot (a tap, or VoiceOver).
    func lob(_ id: Int) {
        guard let b = bodies[id] else { return }
        let (fx, fy) = spots[spot % spots.count]
        spot += 1
        let p = point(fx, fy)
        stick(id, x: p.x, y: p.y, vx: (p.x - b.x) * 1.5, vy: -620)
    }

    /// Peel a stuck sticker off: it goes back to the row and is gone.
    func peel(_ id: Int, quiet: Bool = false) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].st == .stuck else { return }
        let home = slot(items[i].kind)
        bodies[id]?.tx = home.x
        bodies[id]?.ty = home.y
        bodies[id]?.ts = 0.35
        bodies[id]?.tr = 0
        bodies[id]?.fly = false
        bodies[id]?.vs += 2.4
        items[i].st = .gone
        if !quiet { BoardSound.sticker(.peel) }
        report()
        kick()
    }

    private func stick(_ id: Int, x: Double, y: Double, vx: Double, vy: Double) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let z = zone
        let l = Self.noise(Double(id) + x * 0.37 + y * 0.11)
        lean[id] = l
        bodies[id]?.tx = Swift.max(z.minX, min(z.maxX, x))
        bodies[id]?.ty = Swift.max(z.minY, min(z.maxY, y))
        bodies[id]?.ts = 1
        bodies[id]?.tr = l * tilt
        bodies[id]?.vx = Swift.max(-2600, min(2600, vx))
        bodies[id]?.vy = Swift.max(-2600, min(2600, vy))
        bodies[id]?.fly = true
        if items[i].st == .tray {
            items[i].st = .stuck
            // A fresh one pops into the row where this one was.
            let kind = items[i].kind
            let home = slot(kind)
            var fresh = Body(x: home.x, y: home.y, s: 0, r: Self.noise(Double(next)) * 40)
            fresh.ts = trayScale
            fresh.tr = 0
            bodies[next] = fresh
            items.append(Item(id: next, kind: kind, st: .tray))
            next += 1
            let stuck = items.filter { $0.st == .stuck }
            if stuck.count > limit, let oldest = stuck.first { peel(oldest.id, quiet: true) }
        }
        if reduced, var b = bodies[id] {
            b.fly = false
            bodies[id] = b
            slap(id)
        }
        report()
        kick()
    }

    /// The slap: the sticker squashes and rocks, the thought takes the knock, and a soft slap sounds.
    private func slap(_ id: Int) {
        guard let b = bodies[id] else { return }
        let sp = hypot(b.vx, b.vy) == 0 ? 1 : hypot(b.vx, b.vy)
        bodies[id]?.vs -= 3.4
        bodies[id]?.vr += Swift.max(-260, min(260, b.vx * 0.25))
        knockDirection = CGSize(width: b.vx / sp * 5, height: b.vy / sp * 5)
        slaps &+= 1
        BoardSound.sticker(.slap)
    }

    private func report() {
        let z = zone
        let stuck = items.filter { $0.st == .stuck }.compactMap { item -> Saved? in
            guard let b = bodies[item.id] else { return nil }
            return Saved(kind: item.kind, x: (b.tx - z.minX) / Swift.max(1, z.width), y: (b.ty - z.minY) / Swift.max(1, z.height))
        }
        onChange?(stuck)
    }

    // MARK: The springs

    private func kick() {
        guard !running else { return }
        running = true
        last = 0
        ticker.start { [weak self] link in self?.tick(link) }
    }

    private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = last == 0 ? 0.016 : min(0.032, now - last)
        last = now
        var alive = false
        var dead: [Int] = []
        for item in items {
            guard var b = bodies[item.id] else { continue }
            if held == item.id {
                // In the hand: lifted, leaning into the move.
                b.vs += (-280 * (b.s - 1.2) - 20 * b.vs) * dt
                b.s += b.vs * dt
                b.r += (Swift.max(-20, min(20, b.vx * 0.016)) - b.r) * min(1, dt * 12)
                b.vx *= 0.86
                alive = true
            } else {
                if reduced {
                    b.x = b.tx; b.y = b.ty; b.s = b.ts; b.r = b.tr
                    b.vx = 0; b.vy = 0; b.vs = 0; b.vr = 0
                } else {
                    for _ in 0..<2 {
                        let h = dt / 2
                        b.vx += (-190 * (b.x - b.tx) - 15 * b.vx) * h
                        b.vy += (-190 * (b.y - b.ty) - 15 * b.vy) * h
                        b.vs += (-320 * (b.s - b.ts) - 16 * b.vs) * h
                        b.vr += (-230 * (b.r - b.tr) - 11 * b.vr) * h
                        b.x += b.vx * h
                        b.y += b.vy * h
                        b.s += b.vs * h
                        b.r += b.vr * h
                    }
                }
                let far = hypot(b.x - b.tx, b.y - b.ty)
                if b.fly && far < 18 {
                    b.fly = false
                    bodies[item.id] = b
                    if item.st == .stuck { slap(item.id) }
                    b = bodies[item.id] ?? b
                }
                if item.st == .gone && far < 10 { dead.append(item.id) }
                let moving = far > 0.25 || hypot(b.vx, b.vy) > 3 || abs(b.s - b.ts) > 0.003 || abs(b.vs) > 0.02
                    || abs(b.r - b.tr) > 0.05 || abs(b.vr) > 0.5
                if moving {
                    alive = true
                } else {
                    b.x = b.tx; b.y = b.ty; b.s = b.ts; b.r = b.tr
                    b.vx = 0; b.vy = 0; b.vs = 0; b.vr = 0
                }
            }
            bodies[item.id] = b
        }
        if !dead.isEmpty {
            for id in dead { bodies[id] = nil }
            items.removeAll { dead.contains($0.id) }
        }
        frame &+= 1
        if !alive {
            ticker.stop()
            running = false
        }
    }
}
