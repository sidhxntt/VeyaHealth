import AudioToolbox
import SwiftUI
import UIKit

// Construct Design · notes (the board of tiles you throw around), ported to SwiftUI for the depth
// cards on Home and My Health. Only the arrangement and the motion come from it: the cards keep
// Veya Health's own depth style, art and type. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=notes

/// A card that can sit on a `HealthBoard`.
protocol BoardTile: Hashable, RawRepresentable where RawValue == String {
    /// Wide cards span both columns; the rest take one.
    var wide: Bool { get }
    /// The height of the card's face. Its 3D edge (`BoardMetrics.rise`) sits under it.
    var faceHeight: CGFloat { get }
}

/// The depth of a card's 3D edge, and Home's gap between cards.
enum BoardMetrics {
    static let rise: CGFloat = 6
    static let gap: CGFloat = 10
}

/// Home's four health areas.
enum HomeTile: String, BoardTile, CaseIterable {
    case metrics, labs, symptoms, prescriptions

    var wide: Bool { self == .prescriptions }

    /// A tall card is two small ones plus the gap, so the columns always line up.
    var faceHeight: CGFloat {
        switch self {
        case .metrics: 2 * (195 + BoardMetrics.rise) + BoardMetrics.gap - BoardMetrics.rise
        case .labs, .symptoms: 195
        case .prescriptions: 128
        }
    }

    static let standard: [HomeTile] = [.metrics, .labs, .symptoms, .prescriptions]
}

/// My Health's tools. Women's and Men's Health are there only when turned on.
enum MyHealthTile: String, BoardTile, CaseIterable {
    case profile, goals, workouts, mind, medicines, womensHealth, mensHealth, challenges

    var wide: Bool {
        switch self {
        case .womensHealth, .mensHealth, .challenges: true
        default: false
        }
    }

    var faceHeight: CGFloat {
        switch self {
        case .profile, .goals, .workouts, .mind, .medicines: 178
        case .womensHealth, .mensHealth: 160
        case .challenges: 170
        }
    }
}

/// Where each card sits for an order: two columns, a card goes into the shorter one, a wide card
/// goes under both. An order that would leave a gap in the board isn't allowed.
struct BoardLayout<Tile: BoardTile> {
    var frames: [Tile: CGRect] = [:]
    var height: CGFloat = 0
    var hasGaps = false

    init(order: [Tile], width: CGFloat, gap: CGFloat, rise: CGFloat) {
        let column = (width - gap) / 2
        var left: CGFloat = 0
        var right: CGFloat = 0
        for tile in order {
            let height = tile.faceHeight + rise
            if tile.wide {
                let y = max(left, right)
                if abs(left - right) > 0.5 { hasGaps = true }
                frames[tile] = CGRect(x: 0, y: y, width: width, height: height)
                left = y + height + gap
                right = left
            } else if right < left - 0.5 {
                frames[tile] = CGRect(x: column + gap, y: right, width: column, height: height)
                right += height + gap
            } else {
                frames[tile] = CGRect(x: 0, y: left, width: column, height: height)
                left += height + gap
            }
        }
        if abs(left - right) > 0.5 { hasGaps = true }
        height = max(0, max(left, right) - gap)
    }
}

/// Depth cards as a board you rearrange by hand. Hold a card and it lifts, leans with your finger
/// and the others part around it; let go and it flies to its place with the speed you gave it,
/// overshoots and lands with a thock. Flick it up hard to pin it to the top. The order is kept.
/// Over the board, top right, always: tiny Shuffle (another arrangement) and Reset (the usual order).
/// Reduce Motion: cards change places without springs, tilt or squash.
struct HealthBoard<Tile: BoardTile, Card: View>: View {
    private static var rise: CGFloat { BoardMetrics.rise }
    private static var space: String { "healthBoard" }
    private static var spring: Animation { .spring(response: 0.5, dampingFraction: 0.62) }

    /// The cards there are, in their usual order.
    private let tiles: [Tile]
    private let gap: CGFloat
    private let revealDelay: Double
    /// An eyebrow on the controls' line, left of the tiny Shuffle and Reset buttons ("Your health picture").
    private let header: String?
    /// A view in the eyebrow's place, for a screen title on the controls' line (My Health). Wins over `header`.
    private let lead: AnyView?
    /// True while a card is held, so the screen can stop scrolling under it.
    @Binding private var isHolding: Bool
    private let appeared: Bool
    private let onOpen: (Tile) -> Void
    private let card: (Tile) -> Card

    @AppStorage private var saved: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// On a photograph (Home, My Health, My Fitness): the eyebrow and the tiny buttons take its colours.
    @Environment(\.photoTheme) private var photo
    @State private var order: [Tile]
    @State private var held: Tile?
    /// The held card's slot stays where it was picked up, so it doesn't jump while the others move.
    @State private var frozen: Frozen?
    @State private var squashed: Tile?
    /// A tapped card, pushed into its edge for a moment before it opens.
    @State private var pressed: Tile?
    @State private var staggering = false
    @State private var width: CGFloat = 345
    @State private var motion: BoardMotion<Tile>

    private struct Frozen: Equatable {
        var tile: Tile
        var origin: CGPoint
    }

    /// `card` draws a card's face, with no Button: the board handles tap and hold itself, since a
    /// Button inside would take every touch first and the card could never be picked up.
    /// `storageKey` is where the order is saved.
    init(
        tiles: [Tile],
        storageKey: String,
        gap: CGFloat = BoardMetrics.gap,
        revealDelay: Double = 0.18,
        header: String? = nil,
        lead: AnyView? = nil,
        isHolding: Binding<Bool>,
        appeared: Bool,
        onOpen: @escaping (Tile) -> Void,
        @ViewBuilder card: @escaping (Tile) -> Card
    ) {
        self.tiles = tiles
        self.gap = gap
        self.revealDelay = revealDelay
        self.header = header
        self.lead = lead
        _isHolding = isHolding
        self.appeared = appeared
        self.onOpen = onOpen
        self.card = card
        _saved = AppStorage(wrappedValue: "", storageKey)
        _order = State(initialValue: tiles)
        _motion = State(initialValue: BoardMotion(live: tiles))
    }

    var body: some View {
        let layout = arrangement(order)
        VStack(spacing: 12) {
            // Top right of the cards: the eyebrow or the screen's title (if any), then tiny Shuffle and Reset.
            HStack(alignment: lead == nil ? .center : .bottom, spacing: 0) {
                if let lead {
                    lead
                } else if let header {
                    Eyebrow(header, color: photo.map { $0.cream.opacity(0.78) } ?? Theme.subtle)
                }
                Spacer(minLength: 8)
                shuffleButton
                resetButton
            }
            .padding(.leading, 4)
            .frame(minHeight: 30)
            .reveal(appeared, delay: max(0, revealDelay - 0.06), rise: 12)

            ZStack(alignment: .topLeading) {
                ForEach(Array(tiles.enumerated()), id: \.element) { index, tile in
                    tileView(tile, index: index, layout: layout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: layout.height, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .onAppear { restoreOrder() }
        .onChange(of: tiles) { restoreOrder() }
    }

    // MARK: A card

    private func tileView(_ tile: Tile, index: Int, layout: BoardLayout<Tile>) -> some View {
        let slot = layout.frames[tile] ?? .zero
        let origin = frozen?.tile == tile ? frozen?.origin ?? slot.origin : slot.origin
        let offset = motion.offset[tile] ?? .zero
        let lifted = held == tile
        let moving = lifted || frozen?.tile == tile || motion.flying == tile
        let lean = motion.lean[tile] ?? .zero
        let leanAmount = min(1, hypot(lean.width, lean.height))
        let place = order.firstIndex(of: tile) ?? 0

        return card(tile)
            .environment(\.keyPressed, pressed == tile)
            .frame(width: slot.width, height: max(0, slot.height - Self.rise))
            .frame(width: slot.width, height: slot.height, alignment: .top)
            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            // UIKit recognizers on the card itself: a tap opens it, a hold picks it up, and a
            // swipe fails both so the screen still scrolls.
            .gesture(TapToOpen { tap(tile) })
            .gesture(HoldToMove(space: Self.space) { phase, point, time in
                handle(phase, tile: tile, at: point, time: time)
            })
            .scaleEffect(x: squashed == tile ? 1.03 : 1, y: squashed == tile ? 0.955 : 1, anchor: .bottom)
            // Held, it leans in 3D toward where your hand is taking it, and tips with its sideways speed.
            .rotation3DEffect(
                .degrees(leanAmount * 12),
                axis: leanAmount > 0.001 ? (x: -lean.height, y: lean.width, z: 0) : (x: 1, y: 0, z: 0),
                perspective: 0.6
            )
            .rotationEffect(.degrees(motion.tilt[tile] ?? 0))
            .scaleEffect(lifted ? 1.045 : 1)
            .offset(y: lifted ? -7 : 0)
            .shadow(color: Theme.ink.opacity(lifted ? 0.22 : 0), radius: lifted ? 26 : 0, y: lifted ? 32 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.6), value: lifted)
            .offset(x: origin.x + offset.width, y: origin.y + offset.height)
            .animation(
                moving || reduceMotion ? nil : Self.spring.delay(staggering ? Double(place) * 0.045 : 0),
                value: order
            )
            .zIndex(lifted ? 30 : motion.flying == tile ? 20 : squashed == tile ? 10 : 1)
            .reveal(appeared, delay: revealDelay + 0.07 * Double(index), rise: 20)
            .accessibilityAction { onOpen(tile) }
            .accessibilityAction(named: Text("Move earlier")) { nudge(tile, by: -1) }
            .accessibilityAction(named: Text("Move later")) { nudge(tile, by: 1) }
            .accessibilityHint(Text("Place \(place + 1) of \(order.count). Hold to move it."))
    }

    // MARK: Tap

    private func tap(_ tile: Tile) {
        // Letting go of a held card isn't a tap.
        guard motion.grip == nil, motion.flying == nil, CACurrentMediaTime() - motion.releasedAt > 0.35 else { return }
        pressed = tile
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            pressed = nil
            onOpen(tile)
        }
    }

    // MARK: Pick up, carry, throw

    private func handle(_ phase: HoldToMove.Phase, tile: Tile, at point: CGPoint, time: TimeInterval) {
        switch phase {
        case .began:
            guard motion.grip == nil, motion.flying == nil, let slot = arrangement(motion.live).frames[tile] else { return }
            motion.grip = Grip(tile: tile, start: point, origin: slot.origin, last: point, time: time)
            frozen = Frozen(tile: tile, origin: slot.origin)
            held = tile
            isHolding = true
            BoardFeel.pickUp()

        case .changed:
            guard var grip = motion.grip, grip.tile == tile else { return }
            let dt = max(0.001, time - grip.time)
            grip.vx = grip.vx * 0.55 + (Double(point.x - grip.last.x) / dt) * 0.45
            grip.vy = grip.vy * 0.55 + (Double(point.y - grip.last.y) / dt) * 0.45
            grip.last = point
            grip.time = time
            motion.grip = grip

            let dx = point.x - grip.start.x
            let dy = point.y - grip.start.y
            motion.offset[tile] = CGSize(width: dx, height: dy)
            if !reduceMotion {
                motion.tilt[tile] = clamp(grip.vx / 1000 * 9, 9)
                motion.lean[tile] = CGSize(width: clamp(grip.vx / 1600, 1), height: clamp(grip.vy / 1600, 1))
            }

            // Which place is the card over? The others make room.
            guard let size = arrangement(motion.live).frames[tile]?.size else { return }
            let centre = CGPoint(x: grip.origin.x + dx + size.width / 2, y: grip.origin.y + dy + size.height / 2)
            var best = motion.live
            var bestDistance = CGFloat.infinity
            for index in motion.live.indices {
                let candidate = Self.moved(motion.live, tile, to: index)
                let candidateLayout = arrangement(candidate)
                guard !candidateLayout.hasGaps, let frame = candidateLayout.frames[tile] else { continue }
                let distance = hypot(frame.midX - centre.x, frame.midY - centre.y)
                if distance < bestDistance - 0.5 {
                    bestDistance = distance
                    best = candidate
                }
            }
            if best != motion.live {
                setOrder(best)
                BoardFeel.slot()
            }

        case .ended:
            guard let grip = motion.grip, grip.tile == tile else { return }
            motion.grip = nil
            motion.releasedAt = CACurrentMediaTime()
            let still = time - grip.time > 0.08
            let vx = still ? 0 : clamp(grip.vx, 2600)
            let vy = still ? 0 : clamp(grip.vy, 2600)

            // A hard flick upward pins it to the top.
            let pinned = vy < -1050 && abs(vy) > abs(vx) * 1.2
            if pinned {
                for index in 0..<min(3, motion.live.count) {
                    let candidate = Self.moved(motion.live, tile, to: index)
                    if !arrangement(candidate).hasGaps {
                        if candidate != motion.live { setOrder(candidate) }
                        break
                    }
                }
            }
            let final = motion.live
            saved = Self.store(final)

            // Hand the card from its frozen slot to its new one without a jump, then let it fly there.
            let target = arrangement(final).frames[tile]?.origin ?? grip.origin
            let carried = motion.offset[tile] ?? .zero
            let start = CGSize(
                width: grip.origin.x + carried.width - target.x,
                height: grip.origin.y + carried.height - target.y
            )
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                frozen = nil
                held = nil
                motion.offset[tile] = start
            }
            // Held a moment longer, so letting go isn't also read as a tap that opens the card.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if held == nil { isHolding = false }
            }

            if reduceMotion {
                motion.settle(tile)
                BoardFeel.land(speed: 0, pinned: pinned)
                return
            }
            motion.fly(tile, from: start, velocity: CGVector(dx: vx, dy: vy)) { speed in
                BoardFeel.land(speed: speed, pinned: pinned)
                squash(tile)
            }
        }
    }

    /// Lands with a little squash, then springs back.
    private func squash(_ tile: Tile) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { squashed = tile }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.spring(response: 0.42, dampingFraction: 0.45)) {
                if squashed == tile { squashed = nil }
            }
        }
    }

    private func setOrder(_ next: [Tile]) {
        motion.live = next
        order = next
    }

    /// VoiceOver: move a card one valid place earlier or later.
    private func nudge(_ tile: Tile, by step: Int) {
        guard let current = order.firstIndex(of: tile) else { return }
        var index = current + step
        while index >= 0, index < order.count {
            let candidate = Self.moved(order, tile, to: index)
            if !arrangement(candidate).hasGaps {
                setOrder(candidate)
                saved = Self.store(candidate)
                BoardFeel.slot()
                return
            }
            index += step
        }
    }

    // MARK: Shuffle

    /// Over the board, top right: a tiny glass circle that deals the cards into another arrangement.
    private var shuffleButton: some View {
        Button(action: shuffle) {
            tiny("shuffle")
        }
        .buttonStyle(CardButtonStyle())
        .disabled(held != nil || motion.flying != nil)
        .accessibilityLabel(Text("Shuffle"))
        .accessibilityHint(Text("Moves the cards into a different order"))
    }

    /// Beside Shuffle: puts the cards back in their usual order. Faded when they already are.
    private var resetButton: some View {
        let usual = order == tiles
        return Button(action: reset) {
            tiny("arrow.counterclockwise")
        }
        .buttonStyle(CardButtonStyle())
        .disabled(usual || held != nil || motion.flying != nil)
        .opacity(usual ? 0.45 : 1)
        .animation(.easeOut(duration: 0.2), value: usual)
        .accessibilityLabel(Text("Reset"))
        .accessibilityHint(Text("Puts the cards back in their usual order"))
    }

    /// A 30pt glass circle with the icon, inside a 36 × 44pt touch area.
    @ViewBuilder private func tiny(_ symbol: String) -> some View {
        let icon = Image(systemName: symbol)
            .font(Typography.caption)
            .fontWeight(.semibold)
            .frame(width: 30, height: 30)
        Group {
            if let photo {
                // On a photograph: its smoked glass with an icon in its light.
                icon.foregroundStyle(photo.cream).photoGlass(radius: 15, shadow: false)
            } else {
                icon.foregroundStyle(Theme.ink).glassCard(radius: 15, shadow: false)
            }
        }
        .frame(width: 36, height: 44)
        .contentShape(Rectangle())
    }

    private func reset() {
        guard held == nil, motion.flying == nil, order != tiles else { return }
        deal(tiles)
    }

    /// Another gap-free arrangement, the cards moving one after another.
    private func shuffle() {
        guard held == nil, motion.flying == nil, order.count > 1 else { return }
        var next = order
        for _ in 0..<400 {
            let candidate = order.shuffled()
            if candidate != order, !arrangement(candidate).hasGaps {
                next = candidate
                break
            }
        }
        guard next != order else { return }
        deal(next)
    }

    /// Moves every card to a new order, one after another.
    private func deal(_ next: [Tile]) {
        staggering = true
        setOrder(next)
        saved = Self.store(next)
        BoardFeel.shuffle()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            staggering = false
        }
    }

    // MARK: Saving

    /// The saved order for the cards there are now: saved ones first, any new ones after them in
    /// their usual place. Falls back to the usual order if that would leave a gap.
    private func restoreOrder() {
        let ids = saved.split(separator: ",").map(String.init)
        var restored: [Tile] = []
        for id in ids {
            if let tile = Tile(rawValue: id), tiles.contains(tile), !restored.contains(tile) {
                restored.append(tile)
            }
        }
        restored += tiles.filter { !restored.contains($0) }
        let next = arrangement(restored).hasGaps ? tiles : restored
        if next != order { setOrder(next) }
    }

    private static func store(_ order: [Tile]) -> String {
        order.map(\.rawValue).joined(separator: ",")
    }

    // MARK: Helpers

    private func arrangement(_ order: [Tile]) -> BoardLayout<Tile> {
        BoardLayout(order: order, width: width, gap: gap, rise: Self.rise)
    }

    private func clamp(_ value: Double, _ limit: Double) -> Double {
        max(-limit, min(limit, value))
    }

    private static func moved(_ order: [Tile], _ tile: Tile, to index: Int) -> [Tile] {
        var rest = order.filter { $0 != tile }
        rest.insert(tile, at: max(0, min(rest.count, index)))
        return rest
    }
}

// MARK: - Motion

/// The card under your finger.
struct Grip<Tile: BoardTile> {
    var tile: Tile
    var start: CGPoint
    var origin: CGPoint
    var last: CGPoint
    var time: TimeInterval
    /// Smoothed speed in points per second.
    var vx: Double = 0
    var vy: Double = 0
}

/// Where the moving card is, frame by frame. A thrown card is pulled to its slot by a spring
/// (stiffness 250, damping 21) starting with the speed you let go at, so a fast throw overshoots.
@MainActor @Observable
final class BoardMotion<Tile: BoardTile> {
    var offset: [Tile: CGSize] = [:]
    var tilt: [Tile: Double] = [:]
    var lean: [Tile: CGSize] = [:]
    var flying: Tile?

    @ObservationIgnored var live: [Tile]
    @ObservationIgnored var grip: Grip<Tile>?
    /// When a held card was last let go, so the same touch isn't also read as a tap.
    @ObservationIgnored var releasedAt: CFTimeInterval = 0
    @ObservationIgnored private var flight: Flight?
    private let ticker = FrameTicker()

    private struct Flight {
        var tile: Tile
        var x: Double
        var y: Double
        var vx: Double
        var vy: Double
        var speed: Double
        var hit = false
        var last: CFTimeInterval?
        var onHit: (Double) -> Void
    }

    init(live: [Tile]) {
        self.live = live
    }

    func fly(_ tile: Tile, from start: CGSize, velocity: CGVector, onHit: @escaping (Double) -> Void) {
        flight = Flight(
            tile: tile, x: start.width, y: start.height, vx: velocity.dx, vy: velocity.dy,
            speed: hypot(velocity.dx, velocity.dy), onHit: onHit
        )
        flying = tile
        ticker.start { [weak self] link in self?.step(link) }
    }

    /// Straight to its place (Reduce Motion).
    func settle(_ tile: Tile) {
        offset[tile] = nil
        tilt[tile] = nil
        lean[tile] = nil
    }

    private func step(_ link: CADisplayLink) {
        guard var flight else {
            ticker.stop()
            return
        }
        let now = link.timestamp
        let dt = min(0.032, now - (flight.last ?? now - 1.0 / 60))
        flight.last = now

        flight.vx += (-flight.x * 250 - flight.vx * 21) * dt
        flight.vy += (-flight.y * 250 - flight.vy * 21) * dt
        flight.x += flight.vx * dt
        flight.y += flight.vy * dt
        let tile = flight.tile
        tilt[tile] = (tilt[tile] ?? 0) * max(0, 1 - 14 * dt)
        if let current = lean[tile] {
            let keep = max(0, 1 - 10 * dt)
            lean[tile] = CGSize(width: current.width * keep, height: current.height * keep)
        }
        offset[tile] = CGSize(width: flight.x, height: flight.y)

        let distance = hypot(flight.x, flight.y)
        if !flight.hit, distance < 9 {
            flight.hit = true
            flight.onHit(flight.speed)
        }
        if distance < 0.5, hypot(flight.vx, flight.vy) < 12 {
            settle(tile)
            flying = nil
            self.flight = nil
            ticker.stop()
            return
        }
        self.flight = flight
    }
}

/// Calls back on every screen refresh while running. A separate object, because a generic class
/// can't be a display link's target.
@MainActor
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private var tick: ((CADisplayLink) -> Void)?

    /// `fps` caps the rate, for slow ambient motion that doesn't need every refresh.
    func start(fps: Float? = nil, _ tick: @escaping (CADisplayLink) -> Void) {
        stop()
        self.tick = tick
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        if let fps {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
        }
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        tick = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        tick?(link)
    }
}

/// Hold, then drag. A UIKit long press, so a quick tap still opens the card and a swipe still
/// scrolls; once it's held, it reports where the finger is on the board.
struct HoldToMove: UIGestureRecognizerRepresentable {
    enum Phase { case began, changed, ended }

    var space: String
    var onChange: (Phase, CGPoint, TimeInterval) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.3
        recognizer.allowableMovement = 10
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(space))
        let time = CACurrentMediaTime()
        switch recognizer.state {
        case .began: onChange(.began, point, time)
        case .changed: onChange(.changed, point, time)
        case .ended, .cancelled, .failed: onChange(.ended, point, time)
        default: break
        }
    }
}

/// A quick tap.
struct TapToOpen: UIGestureRecognizerRepresentable {
    var onTap: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { onTap() }
    }
}

// MARK: - The 3D edge

extension EnvironmentValues {
    /// Set by the board on a card that was just tapped, so its face pushes into its edge.
    @Entry var keyPressed = false
}

extension View {
    /// A card as a key: the face sits on a thick edge in a darker shade of its own colour, and
    /// a tap pushes the face down into the edge.
    /// `hollow`: for a see-through face (glass), the edge shows only where it's below the face, not through it.
    func keyFace(edge: Color, rise: CGFloat = BoardMetrics.rise, radius: CGFloat = 30, hollow: Bool = false) -> some View {
        modifier(KeyFace(edge: edge, rise: rise, radius: radius, hollow: hollow))
    }

    /// The edge for a depth card's colour.
    func keyFace(_ tint: DepthTint, radius: CGFloat = 30) -> some View {
        keyFace(edge: tint.base.mix(with: .black, by: 0.3), radius: radius)
    }
}

private struct KeyFace: ViewModifier {
    let edge: Color
    let rise: CGFloat
    let radius: CGFloat
    var hollow = false
    @Environment(\.keyPressed) private var pressed

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .offset(y: pressed ? rise * 0.6 : 0)
            .scaleEffect(pressed ? 0.985 : 1)
            .background {
                shape
                    .fill(edge)
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.18)], startPoint: .center, endPoint: .bottom),
                            lineWidth: 1
                        )
                    )
                    .offset(y: rise)
                    .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
                    .mask {
                        if hollow {
                            // Everything but the face: a larger plate with the face's shape cut out of it.
                            ZStack {
                                Rectangle().padding(-(rise + 4) * 2)
                                shape.offset(y: pressed ? rise * 0.6 : 0).blendMode(.destinationOut)
                            }
                            .compositingGroup()
                        } else {
                            Rectangle().padding(-(rise + 4) * 2)
                        }
                    }
            }
            .animation(.spring(duration: 0.2, bounce: 0.3), value: pressed)
    }
}

// MARK: - Sound and touch

/// Haptics, and the tiny synthesized sounds from the reference: a tick when a card is picked up,
/// a finer tick as it passes each place, a thock when it lands. They play as system sounds, so
/// they mix with music and stay quiet when the phone is on silent.
@MainActor
enum BoardFeel {
    static func pickUp() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.9)
        BoardSound.play(.pickUp)
    }

    static func slot() {
        UISelectionFeedbackGenerator().selectionChanged()
        BoardSound.play(.slot)
    }

    static func land(speed: Double, pinned: Bool) {
        UIImpactFeedbackGenerator(style: pinned ? .rigid : .medium)
            .impactOccurred(intensity: min(1, 0.6 + speed / 4000))
        BoardSound.play(pinned ? .pin : .land)
    }

    static func shuffle() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        BoardSound.play(.shuffle)
    }
}

@MainActor
enum BoardSound {
    enum Kind: String, CaseIterable {
        case pickUp, slot, land, pin, shuffle, orb, searchTop, searchNone, searchOpen, deckOpen, deckClose, deckFan, deckGather, deckPick, asyncClick, asyncSaved, asyncError, storyDone, tapeTick, loopSlap, loopRiffle, loopBring, loopBack, questKnock, questOpen, questClose, questWhoosh, questTick, questBell
    }

    private struct Tone {
        var f: Double
        var to: Double?
        var d: Double = 0.04
        var g: Double = 0.04
        var noise = false
        var at: Double = 0
    }

    private static var ids: [Kind: SystemSoundID] = [:]
    private static let rate = 44_100.0
    /// The reference's Web Audio gains, brought up to a soft system-sound level.
    private static let loudness = 7.0

    static func play(_ kind: Kind) {
        if ids[kind] == nil { ids[kind] = make(kind) ?? 0 }
        guard let id = ids[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static func tones(_ kind: Kind) -> [Tone] {
        switch kind {
        case .pickUp:
            [Tone(f: 1900, d: 0.02, g: 0.035, noise: true)]
        case .slot:
            [Tone(f: 2600, d: 0.012, g: 0.022, noise: true)]
        case .land, .pin:
            // The thock. Phone speakers barely play under 300 Hz, so an octave up carries it.
            [
                Tone(f: kind == .pin ? 150 : 190, to: 80, d: 0.06, g: 0.05),
                Tone(f: kind == .pin ? 300 : 380, to: 160, d: 0.05, g: 0.03),
                Tone(f: 1100, d: 0.02, g: 0.03, noise: true),
            ]
        case .searchTop:
            // Search live: a tick when the best match changes.
            [Tone(f: 1500, to: 1150, d: 0.022, g: 0.022)]
        case .searchNone:
            // Search live: nothing found.
            [Tone(f: 190, to: 140, d: 0.05, g: 0.035), Tone(f: 380, to: 280, d: 0.04, g: 0.02)]
        case .searchOpen:
            // Search live: a result opened, two soft notes.
            [Tone(f: 660, d: 0.05, g: 0.04), Tone(f: 990, d: 0.06, g: 0.04, at: 0.07)]
        case .deckOpen:
            // The note deck (Construct Design · torus): a note lifts.
            [Tone(f: 220, to: 470, d: 0.06, g: 0.035), Tone(f: 1900, d: 0.02, g: 0.02, noise: true)]
        case .deckClose:
            [Tone(f: 470, to: 230, d: 0.06, g: 0.03)]
        case .deckFan:
            [Tone(f: 420, to: 780, d: 0.06, g: 0.03), Tone(f: 2400, d: 0.015, g: 0.02, noise: true)]
        case .deckGather:
            [Tone(f: 780, to: 400, d: 0.06, g: 0.03)]
        case .deckPick:
            [Tone(f: 880, d: 0.05, g: 0.03), Tone(f: 1320, d: 0.05, g: 0.03, at: 0.07)]
        case .asyncClick:
            // The async button (Construct Design): a click on press.
            [Tone(f: 300, d: 0.025, g: 0.04)]
        case .asyncSaved:
            // A rising pair when it saved.
            [Tone(f: 880, d: 0.045, g: 0.03), Tone(f: 1318.5, d: 0.055, g: 0.03, at: 0.07)]
        case .asyncError:
            // A low buzz when it didn't.
            [Tone(f: 196, d: 0.05, g: 0.035), Tone(f: 156, d: 0.06, g: 0.035, at: 0.075)]
        case .questKnock:
            // The quest model (Construct Design · dash): let go after a tilt, a soft low knock.
            [Tone(f: 180, to: 120, d: 0.06, g: 0.04)]
        case .questOpen:
            // A pin's card grows out: a rising pop.
            [Tone(f: 560, to: 840, d: 0.05, g: 0.045)]
        case .questClose:
            [Tone(f: 520, to: 380, d: 0.04, g: 0.035)]
        case .questWhoosh:
            // A log flying from the bar to the rider.
            [Tone(f: 1500, d: 0.06, g: 0.035, noise: true)]
        case .questTick:
            // It lands as the rider's tag.
            [Tone(f: 1250, d: 0.03, g: 0.04)]
        case .questBell:
            // The trophy reached: two bell notes.
            [Tone(f: 784, d: 0.06, g: 0.05), Tone(f: 622, d: 0.06, g: 0.05, at: 0.16)]
        case .loopSlap:
            // The result pile (Construct Design · loop): a heart sticker slapped on, a thud with a click.
            [Tone(f: 190, to: 90, d: 0.06, g: 0.06), Tone(f: 2300, d: 0.02, g: 0.03, noise: true)]
        case .loopRiffle:
            // Fanning the pile: five quick paper ticks.
            (0..<5).map { Tone(f: 1500 + Double($0) * 260, d: 0.018, g: 0.03, noise: true, at: Double($0) * 0.034) }
        case .loopBring:
            // A print brought to the top.
            [Tone(f: 520, to: 760, d: 0.05, g: 0.04), Tone(f: 1400, d: 0.03, g: 0.025, noise: true)]
        case .loopBack:
            // A print let go too slowly springs back.
            [Tone(f: 300, to: 220, d: 0.04, g: 0.03)]
        case .tapeTick:
            // Tape tags (Construct Design): a tape pressed back down, a tiny papery tick.
            [Tone(f: 1300, d: 0.035, g: 0.026, noise: true)]
        case .storyDone:
            // Stories (Construct Design · onboard): the last story's pill, two notes.
            [Tone(f: 660, d: 0.05, g: 0.04), Tone(f: 990, d: 0.06, g: 0.035, at: 0.06)]
        case .orb:
            // The glass orb's soft rising note.
            [Tone(f: 520, to: 1040, d: 0.058, g: 0.04)]
        case .shuffle:
            (0..<4).map { Tone(f: 1700 + Double($0) * 300, d: 0.016, g: 0.028, noise: true, at: Double($0) * 0.045) }
        }
    }

    private static var deckIDs: [Int: SystemSoundID] = [:]

    /// The note deck's card tick (Construct Design · torus): a paper flick and a note that steps up
    /// along the deck, wrapping every eight cards.
    static func deckCard(_ index: Int) {
        let key = index % 8
        if deckIDs[key] == nil {
            deckIDs[key] = make(name: "deck-\(key)", tones: [
                Tone(f: 2600, d: 0.012, g: 0.03, noise: true),
                Tone(f: 660 + Double(key) * 70, d: 0.03, g: 0.016),
            ]) ?? 0
        }
        guard let id = deckIDs[key], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var storyIDs: [Int: SystemSoundID] = [:]

    /// Stories (Construct Design · onboard): a page lands with a soft click and a quiet octave,
    /// a step higher for each page.
    static func storyPage(_ index: Int) {
        if storyIDs[index] == nil {
            storyIDs[index] = make(name: "story-\(index)", tones: [
                Tone(f: 520 + Double(index) * 90, d: 0.035, g: 0.04),
                Tone(f: 1040 + Double(index) * 180, d: 0.025, g: 0.015, at: 0.012),
            ]) ?? 0
        }
        guard let id = storyIDs[index], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var flickIDs: [Int: SystemSoundID] = [:]

    /// The result pile's flick (Construct Design · loop): 60 ms of paper noise whose pitch and
    /// loudness rise with the throw's speed (pt/ms), in five steps.
    static func loopFlick(_ speed: Double) {
        let step = min(4, max(0, Int((speed - 0.5) / 0.4)))
        if flickIDs[step] == nil {
            let s = 0.5 + Double(step) * 0.4
            flickIDs[step] = make(name: "flick-\(step)", tones: [
                Tone(f: 700 + min(1700, s * 900), d: 0.06, g: 0.035 + min(0.02, s * 0.01), noise: true),
            ]) ?? 0
        }
        guard let id = flickIDs[step], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var sealIDs: [Int: SystemSoundID] = [:]

    /// The award seal's tick (Construct Design): a short triangle that drops to 0.62 of itself, higher and
    /// louder the faster the seal is turning, in five steps (0 slow … 3 fastest; 4 the press itself).
    static func sealTick(_ level: Int) {
        let key = min(4, max(0, level))
        if sealIDs[key] == nil {
            let f = key == 4 ? 1500.0 : 1250 + Double(key) * 175
            let g = key == 4 ? 0.05 : 0.02 + Double(key) * 0.008
            sealIDs[key] = make(name: "seal-\(key)", tones: [Tone(f: f, to: f * 0.62, d: 0.04, g: g)]) ?? 0
        }
        guard let id = sealIDs[key], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var flameIDs: [Int: SystemSoundID] = [:]

    /// Streak flame's check-in (Construct Design): a click, a whoosh as the spark flies, then a rising
    /// tone that climbs with each day kept; the seventh day adds a high bell.
    static func flameCheckIn(_ kept: Int) {
        let n = min(7, max(1, kept))
        if flameIDs[n] == nil {
            var tones = [
                Tone(f: 2600, d: 0.015, g: 0.02, noise: true),
                Tone(f: 700, d: 0.24, g: 0.012, noise: true, at: 0.02),
                Tone(f: 260 + 40 * Double(n), to: 420 + 70 * Double(n), d: 0.16, g: 0.035, at: 0.3),
            ]
            if n == 7 { tones.append(Tone(f: 1320, d: 0.3, g: 0.025, at: 0.48)) }
            flameIDs[n] = make(name: "flame-\(n)", tones: tones) ?? 0
        }
        guard let id = flameIDs[n], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var thumpID: SystemSoundID?

    /// Punch grill's thump (Construct Design): a sine that drops from 190 to 70 Hz in 60 ms.
    static func punchThump() {
        if thumpID == nil { thumpID = make(name: "punch-thump", tones: [Tone(f: 190, to: 70, d: 0.06, g: 0.055)]) ?? 0 }
        guard let id = thumpID, id != 0 else { return }
        playInterfaceSound(id)
    }

    enum Talk: String { case down, key, send, done }
    private static var talkIDs: [Talk: SystemSoundID] = [:]

    /// Talk box's sounds (Construct Design): the white key going down (320→520), a key tap (1400→900),
    /// send (520→240), and a rising pair when an answer is done (C6, G6). Sines here; the reference
    /// shapes some as triangle and square waves.
    static func talk(_ kind: Talk) {
        if talkIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .down: [Tone(f: 320, to: 520, d: 0.05, g: 0.04)]
            case .key: [Tone(f: 1400, to: 900, d: 0.018, g: 0.022)]
            case .send: [Tone(f: 520, to: 240, d: 0.05, g: 0.045)]
            case .done: [Tone(f: 1046.5, d: 0.06, g: 0.04), Tone(f: 1568, d: 0.06, g: 0.04, at: 0.08)]
            }
            talkIDs[kind] = make(name: "talk-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = talkIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    enum Breath: String { case breatheIn, breatheOut, hold, click, tap }
    private static var breathIDs: [Breath: SystemSoundID] = [:]

    /// Breathe's sounds (Construct Design): a rising glide on a new in-breath (392→523), falling on an
    /// out-breath, a soft 660 Hz on a hold, a tiny band-passed click every second, a tap on a press.
    static func breath(_ kind: Breath) {
        if breathIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .breatheIn: [Tone(f: 392, to: 523, d: 0.06, g: 0.045)]
            case .breatheOut: [Tone(f: 523, to: 392, d: 0.06, g: 0.045)]
            case .hold: [Tone(f: 660, d: 0.04, g: 0.025)]
            case .click: [Tone(f: 3200, d: 0.012, g: 0.03, noise: true)]
            case .tap: [Tone(f: 1400, d: 0.02, g: 0.03)]
            }
            breathIDs[kind] = make(name: "breath-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = breathIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    enum Sticker: String { case slap, peel }
    private static var stickerIDs: [Sticker: SystemSoundID] = [:]

    /// Reactions' sounds (Construct Design): a slap when a sticker lands (a low 210→120 thud with a short
    /// 1400→700 snap), a rising 520→980 when one is peeled off.
    static func sticker(_ kind: Sticker) {
        if stickerIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .slap: [Tone(f: 210, to: 120, d: 0.055, g: 0.06), Tone(f: 1400, to: 700, d: 0.018, g: 0.03)]
            case .peel: [Tone(f: 520, to: 980, d: 0.04, g: 0.035)]
            }
            stickerIDs[kind] = make(name: "sticker-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = stickerIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var dripIDs: [Int: SystemSoundID] = [:]

    /// Tabs glide's drip (Construct Design): a quick upward chirp and a faint echo, pitched a little
    /// higher for each chip along the row.
    static func drip(_ index: Int) {
        if dripIDs[index] == nil {
            let f = 620 + Double(index) * 70
            dripIDs[index] = make(name: "drip-\(index)", tones: [
                Tone(f: f, to: f * 2.1, d: 0.038, g: 0.034),
                Tone(f: f * 1.5, to: f * 1.2, d: 0.024, g: 0.012, at: 0.15),
            ]) ?? 0
        }
        guard let id = dripIDs[index], id != 0 else { return }
        playInterfaceSound(id)
    }

    enum Marble: String { case ridge, knock, wall }
    private static var marbleIDs: [Marble: SystemSoundID] = [:]

    /// Marble pick (Construct Design): a tick of noise over each ridge, a low knock when it comes to rest,
    /// a bump at either end of the track.
    static func marble(_ kind: Marble) {
        if marbleIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .ridge: [Tone(f: 2100, d: 0.016, g: 0.03, noise: true)]
            case .knock: [Tone(f: 200, to: 140, d: 0.045, g: 0.04)]
            case .wall: [Tone(f: 260, to: 170, d: 0.04, g: 0.035)]
            }
            marbleIDs[kind] = make(name: "marble-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = marbleIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var pebbleIDs: [Int: SystemSoundID] = [:]

    /// Pebble pills' tick when the pick changes by hand (Construct Design): 1250Hz + 130 per pill, falling
    /// to 60% in 50ms.
    static func pebbleTick(_ index: Int) {
        if pebbleIDs[index] == nil {
            let f = 1250 + Double(index) * 130
            pebbleIDs[index] = make(name: "pebble-\(index)", tones: [Tone(f: f, to: f * 0.6, d: 0.055, g: 0.05)]) ?? 0
        }
        guard let id = pebbleIDs[index], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var arcID: SystemSoundID?

    /// Card arc's tick as a card lands (Construct Design): a soft sine falling from 1700 to 1100Hz in 28ms.
    static func arcTick() {
        if arcID == nil {
            arcID = make(name: "arc-tick", tones: [Tone(f: 1700, to: 1100, d: 0.028, g: 0.03)]) ?? 0
        }
        guard let id = arcID, id != 0 else { return }
        playInterfaceSound(id)
    }

    enum Pour: Hashable {
        case pickUp, land, show, hide, undo, log
        /// An hour passing under your finger (0–3 cycles the pitch).
        case tick(Int)
        /// A glug while pouring: 0–9, rising as the glass being poured into fills.
        case glug(Int)
    }
    private static var pourIDs: [Pour: SystemSoundID] = [:]

    /// Pocket (Construct Design), on the Water screen: a lift as a glass is picked up and a soft knock as it
    /// lands; glugs that rise from 380Hz to 1000Hz as the other glass fills; a tick per hour of the rewind;
    /// a rising or falling chirp as a drink is shown or hidden in the big glass; a drop for a logged drink.
    static func pour(_ kind: Pour) {
        let key: Pour = switch kind {
        case let .tick(h): .tick(((h % 4) + 4) % 4)
        case let .glug(n): .glug(min(9, max(0, n)))
        default: kind
        }
        if pourIDs[key] == nil {
            let name: String
            let tones: [Tone]
            switch key {
            case .pickUp:
                name = "pour-up"
                tones = [Tone(f: 520, to: 780, d: 0.05, g: 0.035)]
            case .land:
                name = "pour-land"
                tones = [Tone(f: 240, to: 150, d: 0.06, g: 0.045)]
            case .show:
                name = "pour-show"
                tones = [Tone(f: 880, to: 1180, d: 0.05, g: 0.03)]
            case .hide:
                name = "pour-hide"
                tones = [Tone(f: 1180, to: 880, d: 0.05, g: 0.03)]
            case .undo:
                name = "pour-undo"
                tones = [Tone(f: 700, to: 460, d: 0.06, g: 0.035), Tone(f: 520, to: 380, d: 0.06, g: 0.03, at: 0.07)]
            case .log:
                name = "pour-log"
                tones = [Tone(f: 300, to: 640, d: 0.06, g: 0.045), Tone(f: 1500, to: 1100, d: 0.03, g: 0.015, at: 0.05)]
            case let .tick(h):
                let f: Double = 1400 + Double(h) * 60
                name = "pour-tick-\(h)"
                tones = [Tone(f: f, to: f * 0.6, d: 0.03, g: 0.035)]
            case let .glug(n):
                let f: Double = 380 + Double(n) * 620 / 9
                name = "pour-glug-\(n)"
                tones = [Tone(f: f * 0.8, to: f, d: 0.07, g: 0.04)]
            }
            pourIDs[key] = make(name: name, tones: tones) ?? 0
        }
        guard let id = pourIDs[key], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var lookUpID: SystemSoundID?

    /// Look up (Construct Design): a soft rising note as he looks up, 520 → 880Hz over 50ms.
    static func lookUp() {
        if lookUpID == nil {
            lookUpID = make(name: "look-up", tones: [Tone(f: 520, to: 880, d: 0.058, g: 0.045)]) ?? 0
        }
        guard let id = lookUpID, id != 0 else { return }
        playInterfaceSound(id)
    }

    enum ToastSound: String { case click, resolve, drop, fling }
    private static var toastIDs: [ToastSound: SystemSoundID] = [:]

    /// The inline alert (Construct Design): a click on its action (filtered noise at 3000Hz, 18ms), two rising
    /// notes when it resolves (660 → 880Hz, then 990 → 1320Hz), a low drop as × lets it fall (420 → 150Hz),
    /// a swish as it's flicked away (noise at 1800Hz, 50ms).
    static func toast(_ kind: ToastSound) {
        if toastIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .click: [Tone(f: 3000, d: 0.018, g: 0.04, noise: true)]
            case .resolve: [Tone(f: 660, to: 880, d: 0.05, g: 0.035), Tone(f: 990, to: 1320, d: 0.06, g: 0.035, at: 0.09)]
            case .drop: [Tone(f: 420, to: 150, d: 0.06, g: 0.04)]
            case .fling: [Tone(f: 1800, d: 0.05, g: 0.03, noise: true)]
            }
            toastIDs[kind] = make(name: "toast-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = toastIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    enum ConfirmSound: String { case ask, back, confirm }
    private static var confirmIDs: [ConfirmSound: SystemSoundID] = [:]

    /// Confirm pop (Construct Design): a pop as it divides (240 → 520Hz), a click as it closes (520 → 300Hz),
    /// a thud as it deletes (440 → 220Hz, then 180 → 90Hz 70ms later).
    static func confirmPop(_ kind: ConfirmSound) {
        if confirmIDs[kind] == nil {
            let tones: [Tone] = switch kind {
            case .ask: [Tone(f: 240, to: 520, d: 0.046, g: 0.04)]
            case .back: [Tone(f: 520, to: 300, d: 0.03, g: 0.03)]
            case .confirm: [Tone(f: 440, to: 220, d: 0.05, g: 0.045), Tone(f: 180, to: 90, d: 0.06, g: 0.04, at: 0.07)]
            }
            confirmIDs[kind] = make(name: "confirm-\(kind.rawValue)", tones: tones) ?? 0
        }
        guard let id = confirmIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var plateIDs: [Int: SystemSoundID] = [:]

    /// Icon plate (Construct Design): a low tap as a ball sinks (180 → 120Hz, 30ms), then the ball's own
    /// note (660, 784, 523, 880Hz) 30ms later.
    static func plate(_ index: Int) {
        let i = ((index % 4) + 4) % 4
        if plateIDs[i] == nil {
            let notes: [Double] = [660, 784, 523, 880]
            plateIDs[i] = make(name: "plate-\(i)", tones: [
                Tone(f: 180, to: 120, d: 0.03, g: 0.05),
                Tone(f: notes[i], d: 0.06, g: 0.03, at: 0.03),
            ]) ?? 0
        }
        guard let id = plateIDs[i], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var sunID: SystemSoundID?

    /// Sun orb (Construct Design): a soft tick at every hour dragged through (1180Hz, gone in 28ms).
    static func sunTick() {
        if sunID == nil { sunID = make(name: "sun-tick", tones: [Tone(f: 1180, d: 0.028, g: 0.03)]) ?? 0 }
        guard let id = sunID, id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var dotIDs: [Bool: SystemSoundID] = [:]

    /// Dot month (Construct Design): a soft tick as a day is picked, falling to 70% in 45ms (600Hz; today
    /// 760Hz).
    static func dotTick(today: Bool) {
        if dotIDs[today] == nil {
            let f: Double = today ? 760 : 600
            dotIDs[today] = make(name: today ? "dot-today" : "dot-day", tones: [Tone(f: f, to: f * 0.7, d: 0.045, g: 0.035)]) ?? 0
        }
        guard let id = dotIDs[today], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var pixelIDs: [Bool: SystemSoundID] = [:]

    /// Pixel eyes (Construct Design): a soft tick as a hold starts (760 → 520Hz) and as it ends (520 → 760Hz),
    /// 45ms.
    static func pixelTick(pressed: Bool) {
        if pixelIDs[pressed] == nil {
            let tone = pressed ? Tone(f: 760, to: 520, d: 0.045, g: 0.03) : Tone(f: 520, to: 760, d: 0.045, g: 0.03)
            pixelIDs[pressed] = make(name: pressed ? "pixel-down" : "pixel-up", tones: [tone]) ?? 0
        }
        guard let id = pixelIDs[pressed], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var blurIDs: [Bool: SystemSoundID] = [:]

    /// Blur contexts (Construct Design): a soft sine tick on a press, 560→720Hz as a light is held,
    /// 420→300Hz as it is let go (55ms).
    static func blurTick(holding: Bool) {
        if blurIDs[holding] == nil {
            let tone = holding ? Tone(f: 560, to: 720, d: 0.055, g: 0.04) : Tone(f: 420, to: 300, d: 0.055, g: 0.04)
            blurIDs[holding] = make(name: holding ? "blur-hold" : "blur-let-go", tones: [tone]) ?? 0
        }
        guard let id = blurIDs[holding], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var orbitIDs: [Bool: SystemSoundID] = [:]

    /// Orbit text (Construct Design): a soft tick as the seal turns back, 900→1350Hz turning clockwise,
    /// 1300→820Hz turning back (45ms).
    static func orbitTick(up: Bool) {
        if orbitIDs[up] == nil {
            let tone = up ? Tone(f: 900, to: 1350, d: 0.045, g: 0.05) : Tone(f: 1300, to: 820, d: 0.045, g: 0.05)
            orbitIDs[up] = make(name: up ? "orbit-cw" : "orbit-ccw", tones: [tone]) ?? 0
        }
        guard let id = orbitIDs[up], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var glassID: SystemSoundID?

    /// Glass slide (Construct Design): a tick as the slide changes by hand, 1700→900Hz over 40ms.
    static func glassTick() {
        if glassID == nil { glassID = make(name: "glass-slide", tones: [Tone(f: 1700, to: 900, d: 0.045, g: 0.045)]) ?? 0 }
        guard let id = glassID, id != 0 else { return }
        playInterfaceSound(id)
    }

    enum DrumSound: String { case tick, band }
    private static var drumIDs: [DrumSound: SystemSoundID] = [:]

    /// The measure drum (Construct Design · agenda): a tiny tick per step under the needle (1650Hz, 12ms),
    /// a rising tock as a band comes under it (560 → 840Hz, 45ms).
    static func drum(_ kind: DrumSound) {
        if drumIDs[kind] == nil {
            let tone = kind == .tick ? Tone(f: 1650, d: 0.012, g: 0.014) : Tone(f: 560, to: 840, d: 0.045, g: 0.04)
            drumIDs[kind] = make(name: "drum-\(kind.rawValue)", tones: [tone]) ?? 0
        }
        guard let id = drumIDs[kind], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var rulerIDs: [Bool: SystemSoundID] = [:]

    /// The value ruler (Construct Design · time-ruler): a click for every step past the needle (2300Hz falling
    /// to 72% in 14ms), lower and a little louder on each long tick (1700Hz).
    static func ruler(big: Bool) {
        if rulerIDs[big] == nil {
            let f: Double = big ? 1700 : 2300
            rulerIDs[big] = make(name: big ? "ruler-big" : "ruler", tones: [Tone(f: f, to: f * 0.72, d: 0.014, g: big ? 0.03 : 0.022)]) ?? 0
        }
        guard let id = rulerIDs[big], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var beadIDs: [Int: SystemSoundID] = [:]

    /// Beads meeting on the bead rail (Construct Design · bead-rail): a filtered noise click (1700Hz, up to
    /// 2600Hz) over a low knock (520 → 380Hz), louder the harder they hit, in five steps of speed.
    static func beadClack(speed: Double) {
        let step = min(4, Int(max(0, speed - 110) / 300))
        if beadIDs[step] == nil {
            let v = 110 + Double(step) * 300 + 150
            beadIDs[step] = make(name: "bead-\(step)", tones: [
                Tone(f: 1700 + min(900, v * 0.5), d: 0.022, g: min(0.06, 0.012 + v / 26000), noise: true),
                Tone(f: 520, to: 380, d: 0.03, g: min(0.03, v / 40000)),
            ]) ?? 0
        }
        guard let id = beadIDs[step], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static var dialIDs: [Int: SystemSoundID] = [:]

    /// The dial donut's click as a slice passes the notch (Construct Design · donut chart): a short tick
    /// falling to 60%, higher the faster the ring turns (1500Hz, up to 2400Hz), in six steps.
    static func dial(speed: Double) {
        let step = min(5, Int(min(900, abs(speed) * 0.9) / 180))
        if dialIDs[step] == nil {
            let f = 1500 + Double(step) * 180
            dialIDs[step] = make(name: "dial-\(step)", tones: [Tone(f: f, to: f * 0.6, d: 0.022, g: 0.03)]) ?? 0
        }
        guard let id = dialIDs[step], id != 0 else { return }
        playInterfaceSound(id)
    }

    private static func make(_ kind: Kind) -> SystemSoundID? {
        make(name: kind.rawValue, tones: tones(kind))
    }

    private static func make(name: String, tones: [Tone]) -> SystemSoundID? {
        let length = (tones.map { $0.at + $0.d }.max() ?? 0.05) + 0.01
        var samples = [Double](repeating: 0, count: Int(length * rate))

        for tone in tones {
            let start = Int(tone.at * rate)
            let count = Int(tone.d * rate)
            var phase = 0.0
            var filter = Bandpass(frequency: tone.f, q: 1.2, rate: rate)
            for index in 0..<count where start + index < samples.count {
                let t = Double(index) / rate
                let attack = 0.004
                let envelope = t < attack ? t / attack : exp(-6.9 * (t - attack) / max(0.001, tone.d - attack))
                let value: Double
                if tone.noise {
                    value = filter.process(Double.random(in: -1...1) * (1 - Double(index) / Double(count))) * 2
                } else {
                    let frequency = tone.to.map { tone.f * pow($0 / tone.f, t / tone.d) } ?? tone.f
                    phase += 2 * .pi * frequency / rate
                    value = sin(phase)
                }
                samples[start + index] += value * envelope * tone.g * loudness
            }
        }

        guard let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let url = directory.appendingPathComponent("BoardSound-\(name).wav")
        do {
            try wav(samples).write(to: url, options: .atomic)
        } catch {
            return nil
        }
        var id: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError else { return nil }
        return id
    }

    /// 16-bit mono PCM.
    private static func wav(_ samples: [Double]) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(bytes)
        for sample in samples {
            append(Int16(max(-1, min(1, sample)) * Double(Int16.max)))
        }
        return data
    }

    /// A band-pass filter (constant 0 dB peak), as Web Audio's BiquadFilterNode.
    private struct Bandpass {
        private let b0: Double, b2: Double, a1: Double, a2: Double
        private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        init(frequency: Double, q: Double, rate: Double) {
            let w0 = 2 * .pi * frequency / rate
            let alpha = sin(w0) / (2 * q)
            let a0 = 1 + alpha
            b0 = alpha / a0
            b2 = -alpha / a0
            a1 = -2 * cos(w0) / a0
            a2 = (1 - alpha) / a0
        }

        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            return y
        }
    }
}
