import SwiftUI

// Construct Design · streak-flame, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=streak-flame

/// A streak you keep alive. The flame is the week: small after a day, tall by the end of it. Its three
/// layers lick on their own clocks over a soft glow. When another day is kept, a spark leaves that day's
/// dot and lands in the fire, which flares past its new size and settles; embers lift off; the number
/// rolls. Seven days in a row and the week is perfect.
/// Driven by your data (`week`, `streak`); `interactive` lets a press check in.
/// Reduce Motion: the flame stands still and changes size without a bounce; no spark, no embers.
struct StreakFlame: View {
    enum Day: Equatable { case done, today, todo, missed }

    /// This week, Monday to Sunday.
    let week: [Day]
    /// The number shown under the flame.
    let streak: Int
    /// The flame.
    var tone: Color
    /// Show the number and "day streak" under the flame.
    var showsCount: Bool
    /// Pale dots and letters, for a coloured card.
    var onColor: Bool
    var interactive: Bool
    /// Draws the fire (flame, glow, embers) this much bigger; the count and the week stay their size.
    var flameScale: CGFloat
    var onCheckIn: () -> Void

    init(
        week: [Day],
        streak: Int,
        tone: Color = Color(hex: 0xFF4B1F),
        showsCount: Bool = true,
        onColor: Bool = false,
        interactive: Bool = false,
        flameScale: CGFloat = 1,
        onCheckIn: @escaping () -> Void = {}
    ) {
        self.week = week
        self.streak = streak
        self.tone = tone
        self.showsCount = showsCount
        self.onColor = onColor
        self.interactive = interactive
        self.flameScale = flameScale
        self.onCheckIn = onCheckIn
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    /// Counts new kept days; restarts the flare, the spark and the embers.
    @State private var burst = 0
    @State private var flaredAt = Date.distantPast

    private static let pitch: CGFloat = 30
    private static let embers: [CGSize] = [
        CGSize(width: -30, height: -64), CGSize(width: 22, height: -78), CGSize(width: -10, height: -96),
        CGSize(width: 34, height: -52), CGSize(width: -38, height: -40), CGSize(width: 8, height: -70),
    ]
    /// The spring the flame grows on: it overshoots hard, so it flares.
    private static let grow = Animation.timingCurve(0.3, 1.9, 0.4, 1, duration: 0.76).delay(0.25)

    private var kept: Int { week.filter { $0 == .done }.count }
    private var lit: Bool { kept > 0 }
    /// The flame's size is the week: 44% plus 8% a kept day. With nothing kept (the grey, still flame) it's
    /// as big as a flame mid-week (three kept days, 68%), not the design's small 30%, so the card never looks
    /// empty.
    private var size: CGFloat { kept == 0 ? 0.44 + 0.56 * 3 / 7 : 0.44 + 0.56 * CGFloat(kept) / 7 }
    private var ink: Color { onColor ? .white : Color(hex: 0x17181A) }
    private var mid: Color { tone == Color(hex: 0xFF4B1F) ? Color(hex: 0xFF9A0A) : tone.mix(with: .white, by: 0.45) }
    private var core: Color { tone == Color(hex: 0xFF4B1F) ? Color(hex: 0xFFE08A) : tone.mix(with: .white, by: 0.86) }

    var body: some View {
        VStack(spacing: 0) {
            hearth
            if showsCount { count.padding(.top, 2) }
            weekRow.padding(.top, 14)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .contentShape(Rectangle())
        .onTapGesture { if interactive { onCheckIn() } }
        .allowsHitTesting(interactive)
        .onChange(of: kept) { old, new in
            guard new > old else { return }
            burst += 1
            flaredAt = .now
            if interactive { play(new) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kept >= 7 ? "Perfect week: \(streak) day streak" : "\(streak) day streak, \(kept) of 7 days kept this week")
    }

    // MARK: The fire

    private var hearth: some View {
        ZStack(alignment: .bottom) {
            // The glow, as big as the flame.
            Circle()
                .fill(RadialGradient(colors: [tone.opacity(0.3), tone.opacity(0)], center: .center, startRadius: 0, endRadius: 88 * flameScale))
                .frame(width: 176 * flameScale, height: 176 * flameScale)
                .scaleEffect(size, anchor: UnitPoint(x: 0.5, y: 0.88))
                .offset(y: 6 * flameScale)
                .opacity(lit ? 1 : 0)

            TimelineView(.animation(paused: reduced || !lit)) { timeline in
                flame(t: timeline.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: 124 * flameScale, height: 149 * flameScale)
            .scaleEffect(size, anchor: .bottom)
            .padding(.bottom, 2 * flameScale)

            if burst > 0 && !reduced {
                ForEach(Self.embers.indices, id: \.self) { i in
                    Ember(to: CGSize(width: Self.embers[i].width * flameScale, height: Self.embers[i].height * flameScale), index: i, color: i.isMultiple(of: 2) ? tone : mid)
                }
                .id(burst)
                .padding(.bottom, 30 * flameScale)
            }
        }
        .frame(width: 170 * flameScale, height: 154 * flameScale)
        .animation(reduced ? .easeOut(duration: 0.2) : Self.grow, value: size)
    }

    /// The three layers, each licking on its own clock, and the flare after a new day.
    private func flame(t: Double) -> some View {
        Canvas { context, canvas in
            let k = canvas.width / 100
            let since = Date.now.timeIntervalSince(flaredAt) - 0.25
            let flare = Self.flare(since)
            context.scaleBy(x: k, y: k)
            let layers: [(Path, Color, Double, Double)] = [
                (Self.outer, lit ? tone : Color(hex: 0xCFCFCD), 1.1, 0),
                (Self.middle, lit ? mid : Color(hex: 0xDEDEDC), 0.76, -0.3),
                (Self.inner, lit ? core : Color(hex: 0xECECEA), 0.54, -0.12),
            ]
            for (path, color, period, delay) in layers {
                let lick = lit && !reduced ? Self.lick((t - delay) / period) : (1, 1, 0)
                context.fill(path.applying(Self.bottomPivot(flare: flare, lick: lick)), with: .color(color))
            }
        }
    }

    /// scale and skew about the flame's foot (50, 116): the reference's transform-origin 50% 100%.
    private static func bottomPivot(flare: CGSize, lick: (Double, Double, Double)) -> CGAffineTransform {
        var m = CGAffineTransform(translationX: -50, y: -116)
        m = m.concatenating(CGAffineTransform(a: 1, b: 0, c: tan(lick.2 * .pi / 180), d: 1, tx: 0, ty: 0))
        m = m.concatenating(CGAffineTransform(scaleX: lick.0 * flare.width, y: lick.1 * flare.height))
        return m.concatenating(CGAffineTransform(translationX: 50, y: 116))
    }

    /// sf-lick, ease-in-out between its stops, played forwards then backwards.
    private static func lick(_ cycles: Double) -> (Double, Double, Double) {
        let c = cycles.truncatingRemainder(dividingBy: 2)
        let u = c < 0 ? c + 2 : c
        let p = u <= 1 ? u : 2 - u
        let stops: [(Double, (Double, Double, Double))] = [
            (0, (1, 1, 0)), (0.35, (0.96, 1.06, -3)), (0.7, (1.04, 0.95, 2.5)), (1, (0.98, 1.04, -1.5)),
        ]
        for i in 0..<(stops.count - 1) where p <= stops[i + 1].0 {
            let a = stops[i], b = stops[i + 1]
            var f = (p - a.0) / (b.0 - a.0)
            f = f * f * (3 - 2 * f)
            return (a.1.0 + (b.1.0 - a.1.0) * f, a.1.1 + (b.1.1 - a.1.1) * f, a.1.2 + (b.1.2 - a.1.2) * f)
        }
        return stops[stops.count - 1].1
    }

    /// sf-flare: (1, 1) → (0.9, 1.3) at 30% → (1, 1) over 0.62 s, on the reference's overshooting curve.
    private static func flare(_ t: Double) -> CGSize {
        guard t > 0, t < 0.62 else { return CGSize(width: 1, height: 1) }
        let p = t / 0.62
        if p < 0.3 {
            let f = ease(p / 0.3)
            return CGSize(width: 1 - 0.1 * f, height: 1 + 0.3 * f)
        }
        let f = ease((p - 0.3) / 0.7)
        return CGSize(width: 0.9 + 0.1 * f, height: 1.3 - 0.3 * f)
    }

    /// cubic-bezier(.3, 1.4, .5, 1), close enough: a quick rise that overshoots a little.
    private static func ease(_ x: Double) -> Double {
        let s = 1.70158 * 0.9
        let u = x - 1
        return 1 + u * u * ((s + 1) * u + s)
    }

    // MARK: The number and the week

    private var count: some View {
        VStack(spacing: 0) {
            Text("\(streak)")
                .font(Typography.numeral(40))
                .monospacedDigit()
                .foregroundStyle(ink)
                .contentTransition(.numericText(value: Double(streak)))
                .animation(reduced ? nil : .timingCurve(0.3, 1.45, 0.4, 1, duration: 0.7).delay(0.22), value: streak)
            Text(kept >= 7 ? "Perfect week" : "day streak")
                .font(Typography.caption)
                .fontWeight(kept >= 7 ? .semibold : .medium)
                .foregroundStyle(kept >= 7 ? ink : ink.opacity(0.55))
                .id(kept >= 7)
                .transition(.opacity.combined(with: .offset(y: 6)))
                .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.46).delay(0.3), value: kept >= 7)
        }
    }

    private var weekRow: some View {
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        let landing = week.lastIndex(of: .done) ?? 0
        return ZStack(alignment: .top) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let state = i < week.count ? week[i] : .todo
                    VStack(spacing: 5) {
                        dot(state)
                        Text(letters[i])
                            .font(Typography.caption)
                            .foregroundStyle(state == .done ? ink : ink.opacity(onColor ? 0.6 : 0.4))
                    }
                    .frame(width: Self.pitch)
                }
            }
            // The spark: leaves the newly kept day's dot and lands in the fire.
            if burst > 0 && !reduced {
                Spark(from: (CGFloat(landing) - 3) * Self.pitch, rise: 112 * flameScale, color: mid, ring: tone)
                    .id(burst)
            }
        }
    }

    @ViewBuilder
    private func dot(_ state: Day) -> some View {
        switch state {
        case .done:
            Circle().fill(ink).frame(width: 14, height: 14)
        case .today:
            Circle().fill(.white).frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(tone, lineWidth: 1.5))
                .scaleEffect(1.14)
                .overlay { if !reduced { Ping(color: tone) } }
        case .missed:
            Circle().fill(ink.opacity(onColor ? 0.25 : 0.12)).frame(width: 14, height: 14)
                .overlay(Image(systemName: "xmark").font(Typography.eyebrow).foregroundStyle(ink.opacity(0.5)).scaleEffect(0.7))
        case .todo:
            Circle().fill(onColor ? Color.white.opacity(0.35) : Color(hex: 0xDCDCDA)).frame(width: 14, height: 14)
        }
    }

    private func play(_ kept: Int) {
        BoardSound.flameCheckIn(kept)
    }

    // MARK: Paths (the reference's, in a 100 × 120 box)

    private static let outer: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 4))
        p.addCurve(to: CGPoint(x: 84, y: 76), control1: CGPoint(x: 56, y: 26), control2: CGPoint(x: 84, y: 44))
        p.addCurve(to: CGPoint(x: 50, y: 116), control1: CGPoint(x: 84, y: 98), control2: CGPoint(x: 69, y: 116))
        p.addCurve(to: CGPoint(x: 16, y: 76), control1: CGPoint(x: 31, y: 116), control2: CGPoint(x: 16, y: 98))
        p.addCurve(to: CGPoint(x: 32, y: 36), control1: CGPoint(x: 16, y: 58), control2: CGPoint(x: 26, y: 48))
        p.addCurve(to: CGPoint(x: 44, y: 50), control1: CGPoint(x: 36, y: 46), control2: CGPoint(x: 40, y: 50))
        p.addCurve(to: CGPoint(x: 50, y: 4), control1: CGPoint(x: 40, y: 34), control2: CGPoint(x: 44, y: 16))
        p.closeSubpath()
        return p
    }()

    private static let middle: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 46))
        p.addCurve(to: CGPoint(x: 70, y: 88), control1: CGPoint(x: 56, y: 60), control2: CGPoint(x: 70, y: 70))
        p.addCurve(to: CGPoint(x: 50, y: 116), control1: CGPoint(x: 70, y: 104), control2: CGPoint(x: 61, y: 116))
        p.addCurve(to: CGPoint(x: 30, y: 88), control1: CGPoint(x: 39, y: 116), control2: CGPoint(x: 30, y: 104))
        p.addCurve(to: CGPoint(x: 38, y: 64), control1: CGPoint(x: 30, y: 78), control2: CGPoint(x: 34, y: 72))
        p.addCurve(to: CGPoint(x: 46, y: 72), control1: CGPoint(x: 41, y: 70), control2: CGPoint(x: 44, y: 72))
        p.addCurve(to: CGPoint(x: 50, y: 46), control1: CGPoint(x: 44, y: 62), control2: CGPoint(x: 46, y: 54))
        p.closeSubpath()
        return p
    }()

    private static let inner: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 80))
        p.addCurve(to: CGPoint(x: 60, y: 102), control1: CGPoint(x: 54, y: 88), control2: CGPoint(x: 60, y: 94))
        p.addCurve(to: CGPoint(x: 50, y: 116), control1: CGPoint(x: 60, y: 110), control2: CGPoint(x: 55.5, y: 116))
        p.addCurve(to: CGPoint(x: 40, y: 102), control1: CGPoint(x: 44.5, y: 116), control2: CGPoint(x: 40, y: 110))
        p.addCurve(to: CGPoint(x: 50, y: 80), control1: CGPoint(x: 40, y: 94), control2: CGPoint(x: 46, y: 88))
        p.closeSubpath()
        return p
    }()
}

/// An ember lifting off the fire and fading (0.9 s, 45 ms apart, after 0.3 s).
private struct Ember: View {
    let to: CGSize
    let index: Int
    let color: Color
    @State private var gone = false

    init(to: CGSize, index: Int, color: Color) {
        self.to = to
        self.index = index
        self.color = color
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: index.isMultiple(of: 2) ? 4 : 5, height: index.isMultiple(of: 2) ? 4 : 5)
            .keyframeAnimator(initialValue: EmberState(), trigger: gone) { content, v in
                content.offset(x: v.x, y: v.y).scaleEffect(v.scale).opacity(v.opacity)
            } keyframes: { _ in
                let wait = 0.3 + Double(index) * 0.045
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0, duration: wait)
                    LinearKeyframe(1, duration: 0.18)
                    CubicKeyframe(0, duration: 0.72)
                }
                KeyframeTrack(\.x) {
                    LinearKeyframe(0, duration: wait)
                    CubicKeyframe(to.width, duration: 0.9)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(0, duration: wait)
                    CubicKeyframe(to.height, duration: 0.9)
                }
                KeyframeTrack(\.scale) {
                    LinearKeyframe(0.4, duration: wait)
                    CubicKeyframe(0.2, duration: 0.9)
                }
            }
            .onAppear { gone = true }
            .allowsHitTesting(false)
    }

    private struct EmberState {
        var x = 0.0, y = 0.0, scale = 0.4, opacity = 0.0
    }
}

/// The spark from a day's dot up into the fire (0.33 s, accelerating).
private struct Spark: View {
    let from: CGFloat
    let rise: CGFloat
    let color: Color
    let ring: Color
    @State private var flown = false

    init(from: CGFloat, rise: CGFloat, color: Color, ring: Color) {
        self.from = from
        self.rise = rise
        self.color = color
        self.ring = ring
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 10, height: 10)
            .background(Circle().fill(ring.opacity(0.35)).padding(-3))
            .scaleEffect(flown ? 0.5 : 1)
            .opacity(flown ? 0 : 1)
            .offset(x: flown ? 0 : from, y: flown ? -rise : 2)
            .onAppear { withAnimation(.timingCurve(0.5, 0, 0.8, 0.5, duration: 0.33)) { flown = true } }
            .allowsHitTesting(false)
    }
}

/// Today's dot pings: a ring that grows to 2.3× and fades, every 1.6 s.
private struct Ping: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let e = 1 - pow(1 - t, 2)
            Circle()
                .strokeBorder(color, lineWidth: 1.5)
                .scaleEffect(1 + 1.3 * e)
                .opacity(0.7 * (1 - e))
        }
        .allowsHitTesting(false)
    }
}
