import QuartzCore
import SwiftUI

// Construct Design · award-seal, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=award-seal

/// A round seal: a line of text set on a circle, turning slowly, inside a hairline ring, and a coil of
/// thin rings breathing in the middle, turning the other way. Touch it and it leans toward your finger
/// and turns faster. Tap it and it takes one fast turn, ticking as each word passes the top, then settles
/// back into its slow turn. With `autoplay` it takes that turn by itself now and then, silently.
/// Reduce Motion: it holds still; a tap still calls `onPress`.
struct AwardSeal: View {
    /// The words on the circle; a dot is set between them.
    let text: [String]
    /// The seal's diameter, in points.
    var size: CGFloat
    /// The colour of the line work.
    var tone: Color
    /// The slow turn, in degrees a second.
    var speed: Double
    /// What VoiceOver hears.
    var label: String
    var autoplay: Bool
    /// False on a card that is itself the button (the My Health board): the seal only turns and lets
    /// touches through to the card.
    var interactive: Bool
    var onPress: () -> Void

    init(
        text: [String],
        size: CGFloat = 250,
        tone: Color = Color(hex: 0xEEF3F9),
        speed: Double = 14,
        label: String = "Award seal",
        autoplay: Bool = false,
        interactive: Bool = true,
        onPress: @escaping () -> Void = {}
    ) {
        self.text = text
        self.size = size
        self.tone = tone
        self.speed = speed
        self.label = label
        self.autoplay = autoplay
        self.interactive = interactive
        self.onPress = onPress
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var spin = SealSpin()

    private var line: String { text.map { $0.uppercased() }.joined(separator: " · ") + " · " }

    var body: some View {
        let k = size / 200
        ZStack {
            // The hairline ring.
            Circle()
                .stroke(tone.opacity(0.55), lineWidth: 0.8 * k)
                .frame(width: 197.2 * k, height: 197.2 * k)

            // The words, turning.
            SealText(line: line, tone: tone, scale: k)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(spin.angle))

            // The coil, breathing and turning the other way, a little above the face.
            ZStack {
                ForEach(0..<5, id: \.self) { i in
                    Ellipse()
                        .stroke(tone, lineWidth: 0.9 * size * 0.46 / 80)
                        .frame(width: 2 * spin.loops[i] * size * 0.46 / 80, height: 42 * size * 0.46 / 80)
                        .offset(x: CGFloat(i - 2) * 3.4 * size * 0.46 / 80)
                        .rotationEffect(.degrees(-24 + Double(i) * 3))
                }
            }
            .frame(width: size * 0.46, height: size * 0.46)
            .rotationEffect(.degrees(-spin.angle * 1.35))
            .offset(x: spin.leanX * 18 * k * 0.28, y: spin.leanY * 18 * k * 0.28)
        }
        .frame(width: size, height: size)
        .rotation3DEffect(.degrees(-spin.leanY * 16), axis: (x: 1, y: 0, z: 0), perspective: 0.7)
        .rotation3DEffect(.degrees(spin.leanX * 16), axis: (x: 0, y: 1, z: 0), perspective: 0.7)
        .scaleEffect(spin.held ? 0.96 : 1)
        .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.25), value: spin.held)
        .contentShape(Circle())
        .gesture(touch, isEnabled: interactive)
        .allowsHitTesting(interactive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(text.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { press() }
        .onAppear { spin.start(speed: speed, words: max(1, text.count), autoplay: autoplay, reduced: reduced) }
        .onDisappear { spin.stop() }
    }

    /// Down: it leans toward the finger and turns faster. Up without moving far: one fast turn.
    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                spin.held = true
                spin.aim(x: value.location.x / size * 2 - 1, y: value.location.y / size * 2 - 1)
            }
            .onEnded { value in
                spin.held = false
                spin.aim(x: 0, y: 0)
                if hypot(value.translation.width, value.translation.height) < 12 { press() }
            }
    }

    private func press() {
        spin.kick(loud: true)
        BoardSound.sealTick(4)
        onPress()
    }
}

/// The seal's motion, frame by frame: the slow turn, a decaying burst of speed after a press (a tick as
/// each word passes the top), the lean toward the finger, and the coil's breathing.
@MainActor @Observable
final class SealSpin {
    var angle = 0.0
    var leanX = 0.0
    var leanY = 0.0
    var held = false
    var loops: [Double] = Array(repeating: 8, count: 5)

    @ObservationIgnored private var speed = 14.0
    @ObservationIgnored private var words = 1
    @ObservationIgnored private var autoplay = false
    @ObservationIgnored private var extra = 0.0
    @ObservationIgnored private var hover = 0.0
    @ObservationIgnored private var loud = false
    @ObservationIgnored private var tx = 0.0
    @ObservationIgnored private var ty = 0.0
    @ObservationIgnored private var idle = 0.0
    @ObservationIgnored private var lastStep = 0
    @ObservationIgnored private var clock = 0.0
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    func start(speed: Double, words: Int, autoplay: Bool, reduced: Bool) {
        self.speed = speed
        self.words = words
        self.autoplay = autoplay
        // Reduce Motion: it holds still.
        guard !reduced else { return }
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    func aim(x: Double, y: Double) {
        tx = min(1, max(-1, x))
        ty = min(1, max(-1, y))
        if held { idle = 0 }
    }

    /// A press adds speed (degrees a second); loud ones tick.
    func kick(loud: Bool) {
        extra = max(extra, 620)
        self.loud = loud
        idle = 0
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(50, max(0, (now - last) * 1000))
        last = now
        let s = dt / 1000
        clock += s
        hover += ((held ? 1 : 0) - hover) * (1 - exp(-dt / 220))
        extra *= exp(-dt / 520)
        if extra < 4 {
            extra = 0
            loud = false
        }
        let v = speed * (1 + hover * 3.2) + extra
        angle = (angle + v * s).truncatingRemainder(dividingBy: 360)
        // A tick as each word passes the top.
        let step = Int(angle / 360 * Double(words))
        if step != lastStep {
            lastStep = step
            if loud && extra > 40 { BoardSound.sealTick(min(3, Int(extra / 180))) }
        }
        // By itself: a turn every few seconds while nobody is on it.
        if autoplay && !held {
            idle += s
            if idle > 5.2 {
                idle = 0
                extra = 520
                loud = false
            }
        }
        leanX += (tx - leanX) * (1 - exp(-dt / 140))
        leanY += (ty - leanY) * (1 - exp(-dt / 140))
        loops = (0..<5).map { i in
            let w = 0.5 + 0.5 * sin(clock * (1.5 + v / 90) - Double(i) * 0.62)
            return 4.4 + 7.4 * w
        }
    }
}

/// The line set on a circle (radius 78 of 200), starting at the left and running clockwise over the top,
/// spread to fill 484 of its 490 units, each letter upright to the circle.
private struct SealText: View {
    let line: String
    let tone: Color
    let scale: CGFloat

    var body: some View {
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let radius = 78 * scale
            // The label is `caption` (12pt), drawn at 10.4 of the seal's 200 units.
            let glyph = 10.4 * scale / 12
            let letters = line.map { context.resolve(Text(String($0)).font(Typography.caption).foregroundStyle(tone)) }
            let widths = letters.map { $0.measure(in: CGSize(width: 200, height: 200)).width * glyph }
            let natural = widths.reduce(0, +)
            let gap = max(0, (484 * scale - natural) / CGFloat(max(1, letters.count)))
            var along: CGFloat = 0
            for (letter, width) in zip(letters, widths) {
                let theta = Double.pi + Double((along + width / 2) / radius)
                along += width + gap
                var c = context
                c.translateBy(x: center.x + radius * cos(theta), y: center.y + radius * sin(theta))
                c.rotate(by: .radians(theta + .pi / 2))
                c.scaleBy(x: glyph, y: glyph)
                c.draw(letter, at: .zero, anchor: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}
