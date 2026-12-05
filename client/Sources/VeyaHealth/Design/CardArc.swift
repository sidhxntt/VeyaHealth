import QuartzCore
import SwiftUI

// Construct Design · card-arc, ported to SwiftUI for Home's Today. Its motion is tuned by hand: leave the
// physics. https://www.tobiadonadon.com/projects/construct/design?block=card-arc
//
// A card picker shaped like the inside of a ring: tall cards stand on an arc, the ones at the sides lean in
// and grow a little, the centre one sits highest, and at both ends the arc fades into ghost cards of frosted
// glass. Behind the cards, horizontal streaks of coloured light run sideways. Each card is printed with a
// halftone dot screen that breathes, and a light sweeps across it now and then.
//
// Turn it with a sideways drag (it carries your speed), a tap on a side card, or the two round buttons; it
// lands on a card with a small spring and a soft tick. Veya Health's version: the cards are Today's to-dos in
// their own colours (no portraits: the dot screen is printed over each card's own colour), the streaks are
// the app's card colours, the type is Veya Health's. It doesn't turn by itself (the design says to turn
// autoplay off in an app). Up and down drags still scroll the page. Reduced motion: it changes card at
// once, no sweep, the streaks hold still.

// MARK: - Motion

/// Where the arc is (`off`, in cards), and the clock for the streaks and the dots. Left alone it springs to
/// `target` (stiffness 70, damping 13); dragged, it follows the finger and keeps your speed when you let go.
@MainActor @Observable
final class ArcMotion {
    var off = 0.0
    var t = 0.0

    @ObservationIgnored var target = 0.0
    @ObservationIgnored var count = 1
    @ObservationIgnored var reduced = false
    @ObservationIgnored private var vel = 0.0
    @ObservationIgnored private var dragFrom: Double?
    @ObservationIgnored private var dragV = 0.0
    @ObservationIgnored private var dragT: CFTimeInterval = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    /// Three or more cards go round in a ring; one or two sit in a row.
    var wraps: Bool { count >= 3 }

    func start() {
        guard !reduced else { return }
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    /// A card's place on the arc: 0 in the middle, ±1 beside it, round the ring the short way.
    func place(_ i: Int) -> Double {
        let v = Double(i) - off
        guard wraps else { return v }
        let n = Double(count)
        return ((v + n / 2).truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n) - n / 2
    }

    /// The card nearest the middle.
    var centre: Int {
        let r = Int(off.rounded())
        return wraps ? ((r % count) + count) % count : min(max(r, 0), count - 1)
    }

    private func clamp(_ v: Double) -> Double { wraps ? v : min(max(v, 0), Double(max(count - 1, 0))) }

    /// The count changed (a card was done): keep the arc on a real card.
    func fit(count n: Int) {
        count = max(n, 1)
        guard !wraps else { return }
        target = clamp(target.rounded())
        off = clamp(off)
    }

    func go(_ d: Int) {
        target = clamp(target.rounded() + Double(d))
        if reduced { off = target; vel = 0 }
    }

    func grab() {
        dragFrom = off
        vel = 0
        dragV = 0
        dragT = CACurrentMediaTime()
    }

    func drag(_ dx: CGFloat, spacing: CGFloat) {
        guard let from = dragFrom else { return }
        var n = from - Double(dx / max(spacing, 1))
        if !wraps { n = min(max(n, -0.35), Double(count - 1) + 0.35) }
        let now = CACurrentMediaTime()
        dragV = (n - off) / max(1, (now - dragT) * 1000)
        dragT = now
        off = n
    }

    /// Lets go: lands on the card the throw carries it to. True when that's a different card.
    func release() -> Bool {
        guard dragFrom != nil else { return false }
        dragFrom = nil
        let landing = clamp((off + max(-0.8, min(0.8, dragV * 120))).rounded())
        let changed = landing != target
        target = landing
        vel = dragV * 500
        if reduced { off = target; vel = 0 }
        return changed
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.05, max(0, now - last))
        last = now
        t += dt
        guard dragFrom == nil else { return }
        let a = (target - off) * 70 - vel * 13
        vel += a * dt
        off += vel * dt
        if abs(target - off) < 0.0005 && abs(vel) < 0.001 {
            off = target
            vel = 0
        }
    }
}

// MARK: - The arc

/// The arc of cards with the streaks behind. `card(i)` is the card's face; `glow(i)` its colour.
struct CardArcStage<Card: View>: View {
    let motion: ArcMotion
    let ids: [String]
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let colors: [Color]
    let card: (Int) -> Card

    init(motion: ArcMotion, ids: [String], cardWidth: CGFloat, cardHeight: CGFloat, colors: [Color], @ViewBuilder card: @escaping (Int) -> Card) {
        self.motion = motion
        self.ids = ids
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
        self.colors = colors
        self.card = card
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var sideways: Bool?
    @GestureState private var touching = false

    /// Degrees between cards on the ring.
    // Computed: a generic type can't hold a stored static.
    private static var step: Double { 14 }
    private var spacing: CGFloat { cardWidth * 1.04 }
    /// How high the centre card stands above the others (5% of a card).
    private var lift: CGFloat { cardHeight * 0.05 }

    var body: some View {
        let radius = spacing / sin(Self.step * .pi / 180)
        let perspective = cardWidth * 5.4
        ZStack(alignment: .bottom) {
            ArcStreaks(t: reduced ? 3 : motion.t, colors: colors)
                .frame(height: cardHeight * 0.85)
                .padding(.bottom, cardHeight * 0.1)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)

            ForEach(Array(ids.enumerated()), id: \.element) { i, _ in
                let s = motion.place(i)
                let far = abs(s)
                let near = max(0, 1 - far)
                let ghost = min(1, max(0, (far - 1.15) / 0.7))
                let shown = min(1, max(0, (2.75 - far) / 0.55))
                let a = s * Self.step * .pi / 180
                let z = radius * (1 - cos(a))
                // translateZ, by hand: closer is bigger, and moves out from the middle.
                let k = perspective / max(perspective - z, 1)
                let isCentre = i == motion.centre

                card(i)
                    // The dot screen is printed by the card itself, under its words (`ArcHalftone`), so
                    // the words and icons stay clear; it gets the clock only near the middle.
                    .environment(\.arcHalftone, !reduced && far < 1.9 ? ArcHalftone.Print(t: motion.t, index: i) : nil)
                    .frame(width: cardWidth, height: cardHeight)
                    .allowsHitTesting(isCentre)
                    .opacity(1 - ghost)
                    .overlay {
                        // The ends of the arc: frosted glass.
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1))
                            .opacity(ghost)
                            .allowsHitTesting(false)
                    }
                    .overlay {
                        // A side card is tapped to bring it to the middle, not pressed through.
                        if !isCentre {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    motion.go(Int(s.rounded()))
                                    BoardSound.arcTick()
                                }
                        }
                    }
                    .rotation3DEffect(.degrees(-s * Self.step), axis: (x: 0, y: 1, z: 0), anchor: .center, perspective: cardHeight / perspective)
                    .scaleEffect(k * (1 - ghost * 0.08), anchor: .bottom)
                    .offset(x: radius * sin(a) * k, y: -lift * near * k)
                    .opacity(shown)
                    .zIndex(10 - (far * 2).rounded())
                    .accessibilityHidden(!isCentre)
            }
        }
        // Room under the cards for their shadows, which the edge fade would otherwise cut.
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight + lift + 24 + 28, alignment: .bottom)
        // The arc fades out at both edges.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06), .init(color: .black, location: 0.94), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        .contentShape(Rectangle())
        .simultaneousGesture(turn)
        .onChange(of: touching) { _, now in if !now { letGo() } }
        .sensoryFeedback(.selection, trigger: motion.centre)
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: motion.go(1)
            case .decrement: motion.go(-1)
            @unknown default: break
            }
        }
    }

    /// A sideways drag turns the arc; an up-and-down one is left to the page.
    private var turn: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if sideways == nil {
                    sideways = abs(value.translation.width) > abs(value.translation.height)
                    if sideways == true { motion.grab() }
                }
                if sideways == true { motion.drag(value.translation.width, spacing: spacing) }
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        defer { sideways = nil }
        guard sideways == true else { return }
        if motion.release() { BoardSound.arcTick() }
    }
}

// MARK: - Under the arc

/// The bar under the arc: back, the chosen card's dot and name, next.
struct CardArcBar: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    let color: Color
    let id: String
    let canTurn: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    /// The name's colour (white on onboarding's night).
    var words: Color = Theme.subtle

    var body: some View {
        HStack(spacing: 12) {
            round("chevron.left", label: "Previous", action: onPrevious)
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                    .shadow(color: color, radius: 5)
                    .animation(.easeInOut(duration: 0.3), value: color)
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(words)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(id)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .frame(minWidth: 168)
            .animation(.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.4), value: id)
            .accessibilityElement(children: .combine)
            round("chevron.right", label: "Next", action: onNext)
        }
        .frame(maxWidth: .infinity)
        .opacity(canTurn ? 1 : 0)
        .allowsHitTesting(canTurn)
    }

    private func round(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .frame(width: 30, height: 30)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.75)), in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Streaks

/// Horizontal streaks of coloured light running sideways behind the cards: 30 of them, seeded the same each
/// time, each pulsing and stretching as it goes, blurred a touch.
private struct ArcStreaks: View {
    let t: Double
    let colors: [Color]

    private struct Streak {
        let x, y, len, th, v, a, ph: Double
        let c: Int
    }

    private static let streaks: [Streak] = {
        var s: Int64 = 11
        func rnd() -> Double {
            s = (s * 16807) % 2_147_483_647
            return Double(s) / 2_147_483_647
        }
        return (0..<30).map { i in
            Streak(x: rnd(), y: 0.1 + 0.8 * rnd(), len: 0.05 + 0.16 * rnd(), th: 1.1 + 3 * rnd() * rnd(),
                   v: (rnd() < 0.5 ? -1 : 1) * (0.015 + 0.06 * rnd()), a: 0.7 + 0.3 * rnd(), ph: rnd() * 6.28, c: i)
        }
    }()

    var body: some View {
        Canvas { g, size in
            g.addFilter(.blur(radius: 1.1))
            let w = size.width, h = size.height
            for s in Self.streaks {
                let len0 = s.len * w
                let span = w + len0 * 2
                let x = ((s.x * w + s.v * w * t).truncatingRemainder(dividingBy: span) + span).truncatingRemainder(dividingBy: span) - len0
                let pulse = 0.62 + 0.38 * sin(t * 0.9 + s.ph)
                let a = min(1, s.a * pulse) * 0.55
                guard a > 0.02 else { continue }
                let len = len0 * (0.75 + 0.35 * pulse)
                let th = s.th * 2.5
                let color = colors.isEmpty ? Theme.Card.myHealth : colors[s.c % colors.count]
                let peak = s.v > 0 ? 0.72 : 0.28
                let rect = CGRect(x: x, y: s.y * h - th / 2, width: len, height: th)
                g.fill(Path(roundedRect: rect, cornerRadius: th / 2), with: .linearGradient(
                    Gradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color.opacity(a), location: peak), .init(color: color.opacity(0), location: 1)]),
                    startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
                if s.th > 1.6 {
                    g.fill(Path(CGRect(x: x + len * 0.28, y: s.y * h - 0.5, width: len * 0.5, height: 1)), with: .color(.white.opacity(min(1, a * 0.9))))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Dots

/// The halftone print a card on the arc gets: the clock and its place. A card draws it with
/// `ArcHalftone.layer` between its colour and its words.
enum ArcHalftone {
    struct Print: Equatable {
        let t: Double
        let index: Int
    }

    /// The dots, for a card's background (over its fill, under its content).
    @ViewBuilder
    static func layer(_ print: Print?, radius: CGFloat) -> some View {
        if let print {
            HalftoneDots(t: print.t, index: print.index)
                .blendMode(.overlay)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .allowsHitTesting(false)
        }
    }
}

/// A card's dot screen, for its background: reads the print the arc gave it.
struct ArcHalftoneBackground: View {
    var radius: CGFloat = 28
    @Environment(\.arcHalftone) private var print

    var body: some View {
        ArcHalftone.layer(print, radius: radius)
    }
}

extension EnvironmentValues {
    /// Set by the card arc on the cards near the middle; nil elsewhere (no dots).
    @Entry var arcHalftone: ArcHalftone.Print? = nil
}

/// The halftone print over a card: a 45° dot screen, bigger dots where the card's light is (top right),
/// breathing a little, and a band of light sweeping across now and then (the same clocks as the design).
struct HalftoneDots: View {
    let t: Double
    let index: Int

    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height
            let cell = max(5, w / 34)
            let k2 = sqrt(0.5)
            let breath = 1 + 0.06 * sin(t * 1.25 + Double(index) * 1.7)
            let cyc = (t * 0.22 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
            let sweep = cyc < 0.52 ? -0.2 + (cyc / 0.52) * 1.4 : -1
            let span = w + h * 0.4
            let reach = Int(((w + h) * k2 / cell).rounded(.up)) + 2
            var dots = Path()
            for a in -reach...reach {
                for b in -reach...reach {
                    let u = (Double(a) + 0.5) * cell, v = (Double(b) + 0.5) * cell
                    let x = (u - v) * k2 + w / 2, y = (u + v) * k2 + h / 2
                    if x < -cell || y < -cell || x > w + cell || y > h + cell { continue }
                    // The card's light: brightest at the top right, falling off toward the bottom left.
                    let dx = x / w - 0.72, dy = y / h - 0.22
                    let l = min(1, max(0, 0.9 * exp(-(dx * dx * 2.2 + dy * dy * 1.6)) + 0.12 * (x / w)))
                    var kk = breath
                    if sweep > -1 {
                        let q = (x + y * 0.4) / span - sweep
                        kk += 0.42 * exp(-(q * q) / 0.012)
                    }
                    let r = min(cell * (0.04 + 0.5 * l) * kk, cell * 0.74)
                    if r < 0.2 { continue }
                    dots.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
            }
            g.fill(dots, with: .color(.white.opacity(0.26)))
        }
        .accessibilityHidden(true)
    }
}
