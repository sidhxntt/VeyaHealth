import SwiftUI
import UIKit

// Construct Design · sun-orb, ported to SwiftUI as Veya Health's time picker. Its motion is tuned by hand: leave
// the physics. https://www.tobiadonadon.com/projects/construct/design?block=sun-orb
//
// A clock made of light. A ball of dark glass holds two soft lights and a ring of fine ticks; a small bright
// bead on the ring is the sun. Drag the bead round (or anywhere on the ball) and the day turns with it: noon
// at the top, midnight at the bottom, sunrise on the left. The lights inside follow the sun and change colour
// with the hour, from the orange and blue of sunrise to the white gold of noon, the rose and violet of sunset
// and the deep blue of night. The frosted disc in the middle reads the time and names the part of the day.
//
// Veya Health's version: no glow outside the ball (the design's halo and the bead's glow are left out), the app's type (`numeral(22)` for the time, `caption` for the part of the day), a
// binding to minutes since midnight in place of `time`/`onChange`, the hour tick as a `BoardSound` with a
// selection haptic. It snaps to 5 minutes as the design does. `speed` turns it by itself (a whole day in
// about 48 s at 1) while nobody has touched it for 6 s; pickers pass 0. VoiceOver: adjustable (5 minutes),
// with actions for an hour either way, sunrise and sunset; a hardware keyboard: Left and Right 5 minutes,
// Up and Down an hour. Reduce Motion: the lights don't breathe and nothing springs.

struct SunOrb: View {
    enum Clock { case twelve, twentyFour }

    /// Minutes since midnight, 0..<1440.
    @Binding var minutes: Int
    var clock: Clock = .twelve
    /// The ball's diameter (kept to 140...320).
    var size: CGFloat = 220
    /// How fast it turns by itself; 0 never.
    var speed: Double = 0
    /// A soft tick at every hour dragged through.
    var sound: Bool = true

    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var now: Double = 0
    @State private var held = false
    @State private var breathe = false
    @State private var visible = false
    @State private var touched = Date.distantPast
    @State private var lastHour = -1
    @State private var ready = false
    @FocusState private var focused: Bool

    private static let day = 1440.0
    private static let sunrise = 432.0
    private static let sunset = 1034.0

    var body: some View {
        let d = min(320, max(140, size))
        let m = now
        let sky = SunSky.at(m)
        let a = Angle.degrees(m / Self.day * 360 + 90)
        let night = m < 300 || m >= 1290

        ZStack {
            ball(d: d, a: a, sky: sky)
                .scaleEffect(held && !calm ? 0.975 : 1)
                .animation(calm ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.25), value: held)

            // The sun: a bead on the ring.
            ZStack {
                Circle()
                    .strokeBorder(.white.opacity(0.25), lineWidth: d * 0.014)
                    .frame(width: d * (0.075 + 0.028), height: d * (0.075 + 0.028))
                Circle()
                    .fill(night ? Color(hex: 0xDFE6FF) : .white)
                    .frame(width: d * 0.075, height: d * 0.075)
            }
            .scaleEffect(held && !calm ? 1.35 : 1)
            .animation(calm ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.25), value: held)
            .position(x: d - d * 0.022 - d * 0.0375, y: d / 2)
            .frame(width: d, height: d)
            .rotationEffect(a)
            .allowsHitTesting(false)

            core(d: d, sky: sky, night: night)
                .allowsHitTesting(false)
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    held = true
                    touched = .now
                    let x = g.location.x - d / 2
                    let y = g.location.y - d / 2
                    let deg = atan2(y, x) * 180 / .pi
                    let picked = (((deg - 90).truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 360 * Self.day
                    paint((picked / 5).rounded() * 5, byHand: true)
                }
                .onEnded { _ in
                    held = false
                    // The binding may have kept it back (a weigh-in can't be later than now): show what's kept.
                    if Int(now.rounded()) != minutes { withAnimation(calm ? nil : .snappy) { now = Double(minutes) } }
                }
        )
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            switch press.key {
            case .rightArrow: step(5)
            case .leftArrow: step(-5)
            case .upArrow: step(60)
            default: step(-60)
            }
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel("Time of day")
        .accessibilityValue("\(Self.timeText(m, clock)), \(Self.word(m))")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 5 : -5)
        }
        .accessibilityAction(named: "An hour later") { step(60) }
        .accessibilityAction(named: "An hour earlier") { step(-60) }
        .accessibilityAction(named: "Sunrise") { set(Self.sunrise) }
        .accessibilityAction(named: "Sunset") { set(Self.sunset) }
        .onAppear {
            visible = true
            if !ready {
                now = Double(minutes)
                lastHour = minutes / 60
                ready = true
            }
            breathe = true
        }
        .onDisappear { visible = false }
        .onChange(of: minutes) { _, value in
            if !held, Int(now.rounded()) != value { now = Double(value) }
        }
        // Left alone, the day goes round by itself (only with a speed).
        .task(id: speed > 0 && visible && !calm && !held) {
            guard speed > 0, visible, !calm, !held else { return }
            var last = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let t = Date.now
                let dt = min(0.064, t.timeIntervalSince(last))
                last = t
                if t.timeIntervalSince(touched) > 6 { paint(now + dt * 30 * speed) }
            }
        }
    }

    // MARK: The ball

    private func ball(d: CGFloat, a: Angle, sky: SunSky) -> some View {
        ZStack {
            Circle().fill(RadialGradient(stops: [
                .init(color: Color(hex: 0x17161A), location: 0),
                .init(color: Color(hex: 0x0F0F12), location: 0.6),
                .init(color: Color(hex: 0x1C1B20), location: 1),
            ], center: .center, startRadius: 0, endRadius: d * 0.7071))

            // The two lights: on the line from the middle to the sun, so they turn with the day.
            ZStack {
                EllipticalGradient(stops: [
                    .init(color: sky.hot, location: 0),
                    .init(color: sky.hot.opacity(0.7), location: 0.55),
                    .init(color: sky.hot.opacity(0), location: 1),
                ])
                .frame(width: d * 0.74, height: d * 0.72)
                .scaleEffect(calm ? 1 : (breathe ? 1.08 : 0.92))
                .animation(calm ? nil : .easeInOut(duration: 5).repeatForever(autoreverses: true), value: breathe)
                .position(x: d * 0.81, y: d * 0.5)
                EllipticalGradient(stops: [
                    .init(color: sky.cool, location: 0),
                    .init(color: sky.cool.opacity(0.7), location: 0.55),
                    .init(color: sky.cool.opacity(0), location: 1),
                ])
                .frame(width: d * 0.7, height: d * 0.72)
                .scaleEffect(calm ? 1 : (breathe ? 0.92 : 1.08))
                .animation(calm ? nil : .easeInOut(duration: 6.5).repeatForever(autoreverses: true), value: breathe)
                .position(x: d * 0.19, y: d * 0.5)
            }
            .frame(width: d, height: d)
            .rotationEffect(a)
            .blur(radius: d * 0.095)

            // A ring of fine ticks: 72, every sixth long.
            Canvas { ctx, box in
                let k = box.width / 100
                for i in 0..<72 {
                    let t = Double(i) / 72 * .pi * 2
                    let long = i % 6 == 0
                    let r0 = long ? 39.5 : 41.5
                    var p = Path()
                    p.move(to: CGPoint(x: (50 + cos(t) * r0) * k, y: (50 + sin(t) * r0) * k))
                    p.addLine(to: CGPoint(x: (50 + cos(t) * 44.5) * k, y: (50 + sin(t) * 44.5) * k))
                    ctx.stroke(p, with: .color(.white.opacity(long ? 0.9 : 0.5)), style: StrokeStyle(lineWidth: (long ? 0.7 : 0.5) * k, lineCap: .round))
                }
            }
            .blendMode(.overlay)

            // The shine: a light along the top, a faint one along the bottom.
            EllipticalGradient(stops: [.init(color: .white.opacity(0.34), location: 0), .init(color: .white.opacity(0), location: 0.7)])
                .frame(width: d * 1.2, height: d * 0.68)
                .position(x: d * 0.5, y: d * 0.04)
            EllipticalGradient(stops: [.init(color: .white.opacity(0.12), location: 0), .init(color: .white.opacity(0), location: 0.7)])
                .frame(width: d * 1.4, height: d * 0.8)
                .position(x: d * 0.5, y: d * 1.04)

            Circle().strokeBorder(.white.opacity(0.1), lineWidth: d * 0.06).blur(radius: d * 0.05)
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
        }
        .frame(width: d, height: d)
        .clipShape(Circle())
        .compositingGroup()
    }

    // MARK: The frosted disc

    private func core(d: CGFloat, sky: SunSky, night: Bool) -> some View {
        let w = d * 0.52
        return VStack(spacing: 2) {
            Image(systemName: night ? "moon.fill" : "sun.max.fill")
                .font(Typography.subtext)
                .contentTransition(.symbolEffect(.replace))
            Text(Self.timeText(now, clock))
                .font(Typography.numeral(22))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 2)
            Text(Self.word(now))
                .font(Typography.caption)
                .opacity(0.92)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .frame(width: w, height: w)
        .background {
            ZStack {
                Circle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                Circle().fill(RadialGradient(stops: [
                    .init(color: sky.core.opacity(0.74), location: 0),
                    .init(color: sky.core.opacity(0.5), location: 0.7),
                ], center: UnitPoint(x: 0.5, y: 0.34), startRadius: 0, endRadius: w * 0.83))
                Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1)
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25)), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
        }
    }

    // MARK: Moving it

    private func step(_ by: Double) {
        touched = .now
        paint(((now + by) / 5).rounded() * 5, byHand: true)
    }

    private func set(_ to: Double) {
        touched = .now
        paint(to, byHand: true)
    }

    private func paint(_ value: Double, byHand: Bool = false) {
        let m = (value.truncatingRemainder(dividingBy: Self.day) + Self.day).truncatingRemainder(dividingBy: Self.day)
        now = m
        guard byHand else { return }
        let h = Int(m) / 60
        if h != lastHour {
            lastHour = h
            if sound { BoardSound.sunTick() }
            UISelectionFeedbackGenerator().selectionChanged()
        }
        let rounded = Int(m.rounded()) % Int(Self.day)
        if rounded != minutes { minutes = rounded }
    }

    // MARK: Words

    static func word(_ min: Double) -> String {
        let h = min / 60
        return h < 5 ? "Night" : h < 8 ? "Sunrise" : h < 11.5 ? "Morning" : h < 13.5 ? "Noon" : h < 17 ? "Afternoon" : h < 19.5 ? "Sunset" : h < 21.5 ? "Dusk" : "Night"
    }

    static func timeText(_ min: Double, _ clock: Clock) -> String {
        let m = ((Int(min.rounded()) % 1440) + 1440) % 1440
        let h = m / 60
        let mm = String(format: "%02d", m % 60)
        if clock == .twentyFour { return String(format: "%02d", h) + ":" + mm }
        return "\(h % 12 == 0 ? 12 : h % 12):\(mm) \(h < 12 ? "AM" : "PM")"
    }
}

/// The two lights and the disc's tint at an hour: five moments of the day, eased between (smoothstep).
struct SunSky {
    let hot: Color
    let cool: Color
    let core: Color

    private static let stops: [(at: Double, hot: [Double], cool: [Double], core: [Double])] = [
        (0, [40, 70, 200], [14, 20, 70], [120, 140, 230]),
        (6.5, [255, 122, 30], [30, 70, 255], [255, 170, 120]),
        (12.5, [255, 214, 90], [60, 160, 255], [255, 226, 150]),
        (18, [255, 61, 110], [90, 30, 255], [255, 150, 190]),
        (21, [70, 60, 220], [16, 22, 90], [140, 140, 240]),
        (24, [40, 70, 200], [14, 20, 70], [120, 140, 230]),
    ]

    static func at(_ minute: Double) -> SunSky {
        let h = ((minute.truncatingRemainder(dividingBy: 1440)) + 1440).truncatingRemainder(dividingBy: 1440) / 60
        var i = 0
        while i < stops.count - 2 && h >= stops[i + 1].at { i += 1 }
        let a = stops[i], b = stops[i + 1]
        let k = max(0, min(1, (h - a.at) / (b.at - a.at)))
        let e = k * k * (3 - 2 * k)
        func mix(_ x: [Double], _ y: [Double]) -> Color {
            let c = zip(x, y).map { ($0 + ($1 - $0) * e).rounded() / 255 }
            return Color(red: c[0], green: c[1], blue: c[2])
        }
        return SunSky(hot: mix(a.hot, b.hot), cool: mix(a.cool, b.cool), core: mix(a.core, b.core))
    }
}

#Preview {
    @Previewable @State var minutes = 432
    SunOrb(minutes: $minutes)
        .padding(60)
}
