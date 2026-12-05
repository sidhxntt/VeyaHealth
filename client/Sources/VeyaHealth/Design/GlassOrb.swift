import SwiftUI
import UIKit

// Construct Design · glass-orb, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=glass-orb

/// A round button made as a ball of glass. It shows two coloured lights the way glass does: upside
/// down and the wrong way round (the lights themselves aren't drawn around it), with a bright window of
/// light on top and a pool of light thrown into its own shadow. The light wanders slowly, the
/// highlight leaning one way while the colours inside slide the other. Press it: the ball squashes
/// with a soft rising note, and the plus folds into a tick, then back.
/// Everything is drawn in SwiftUI: no picture, no blur material.
/// Reduce Motion: the light holds still, and the plus changes to the tick without the squash.
struct GlassOrb: View {
    enum Glyph: Equatable {
        /// Folds into a tick when pressed, and back after 1.7s.
        case plus
        /// Already done (a tick that stays).
        case tick
        /// An SF Symbol in white.
        case symbol(String)
    }

    var glyph: Glyph = .plus
    var warm = Color(hex: 0xFF3D24)
    var cool = Color(hex: 0x0F8F9C)
    /// The ball's diameter.
    var size: CGFloat = 160
    /// What the button does, for VoiceOver.
    var label: String
    var sound = true
    /// The dark shadow under the ball (and the pool of light inside it). Off where the orb
    /// sits in a bar, so it reads as clean glass.
    var shadow = true
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var light = OrbLight()
    @State private var done = false
    /// Restarts the squash.
    @State private var hit = 0
    @State private var back: Task<Void, Never>?

    var body: some View {
        let s = size
        ZStack {
            if shadow { ground(s) }
            Button(action: press) {
                ball(s)
                    .contentShape(Circle())
            }
            .buttonStyle(OrbPressStyle(reduceMotion: reduceMotion))
            .accessibilityLabel(Text(label))
        }
        .frame(width: s, height: s)
        .onAppear { if !reduceMotion { light.start() } }
        .onDisappear {
            light.stop()
            back?.cancel()
        }
        .onChange(of: reduceMotion) { _, calm in
            if calm {
                light.stop()
                light.rest()
            } else {
                light.start()
            }
        }
    }

    /// Where the light is, -1 to 1 across and down.
    private var lx: CGFloat { CGFloat(light.x) }
    private var ly: CGFloat { CGFloat(light.y) }

    private func press() {
        if !reduceMotion { hit += 1 }
        if sound { BoardSound.play(.orb) }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        if glyph == .plus {
            done = true
            back?.cancel()
            back = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1700))
                if !Task.isCancelled { done = false }
            }
        }
        action()
    }

    // MARK: The backdrop

    /// The shadow under the ball, and inside it the pool of light the ball throws.
    private func ground(_ s: CGFloat) -> some View {
        let shade = Color(.sRGB, red: 6 / 255, green: 30 / 255, blue: 23 / 255)
        let pool = Color(.sRGB, red: 1, green: 244 / 255, blue: 236 / 255)
        return ZStack {
            Rectangle()
                .fill(EllipticalGradient(
                    stops: [
                        .init(color: shade.opacity(0.62), location: 0),
                        .init(color: shade.opacity(0.26), location: 0.52),
                        .init(color: shade.opacity(0), location: 1),
                    ],
                    center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
                ))
                .frame(width: 1.08 * s, height: 0.44 * s)
                .blur(radius: 0.05 * s)
                .offset(x: lx * -0.05 * s, y: 0.46 * s)
            Rectangle()
                .fill(EllipticalGradient(
                    stops: [
                        .init(color: .white.opacity(0.9), location: 0),
                        .init(color: pool.opacity(0.45), location: 0.5),
                        .init(color: pool.opacity(0), location: 1),
                    ],
                    center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
                ))
                .frame(width: 0.6 * s, height: 0.13 * s)
                .blur(radius: 0.022 * s)
                .opacity(0.9)
                .offset(x: lx * -0.1 * s, y: 0.535 * s)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: The ball

    private func ball(_ s: CGFloat) -> some View {
        ZStack {
            // A soft shadow tucked under the ball, and a tight one at its foot.
            if shadow {
                Circle()
                    .fill(Color(.sRGB, red: 4 / 255, green: 18 / 255, blue: 14 / 255, opacity: 0.6))
                    .frame(width: 0.72 * s, height: 0.72 * s)
                    .blur(radius: 0.13 * s)
                    .offset(y: 0.16 * s)
            }
            inside(s)
                .shadow(color: Color(.sRGB, red: 4 / 255, green: 18 / 255, blue: 14 / 255, opacity: shadow ? 0.25 : 0), radius: 0.025 * s, y: 0.02 * s)
            shade(s)
            spec(s)
            glint(s)
            glyphView(s)
        }
        .frame(width: s, height: s)
        .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: hit) { content, scale in
            content.scaleEffect(x: scale.width, y: scale.height, anchor: UnitPoint(x: 0.5, y: 0.92))
        } keyframes: { _ in
            KeyframeTrack(\.width) {
                MoveKeyframe(1.09)
                LinearKeyframe(0.955, duration: 0.2356, timingCurve: Self.out)
                LinearKeyframe(1.02, duration: 0.186, timingCurve: Self.out)
                LinearKeyframe(1, duration: 0.1984, timingCurve: Self.out)
            }
            KeyframeTrack(\.height) {
                MoveKeyframe(0.86)
                LinearKeyframe(1.05, duration: 0.2356, timingCurve: Self.out)
                LinearKeyframe(0.985, duration: 0.186, timingCurve: Self.out)
                LinearKeyframe(1, duration: 0.1984, timingCurve: Self.out)
            }
        }
    }

    private static var out: UnitCurve {
        .bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
    }

    /// Inside: the room upside down. The pale backdrop is brightest at the bottom, the cool light
    /// sits where the warm one is outside and the warm where the cool one is, and all of it slides
    /// against the light.
    private func inside(_ s: CGFloat) -> some View {
        let w = 1.44 * s
        let hot = Color(.sRGB, red: 1, green: 250 / 255, blue: 244 / 255)
        return ZStack(alignment: .topLeading) {
            blob([(cool, 0), (cool, 0.3), (cool.opacity(0.62), 0.64), (cool.opacity(0), 1)])
                .frame(width: 0.70 * w, height: 0.96 * w)
                .offset(x: -0.16 * w, y: -0.10 * w)
            blob([(warm, 0), (warm, 0.28), (warm.opacity(0.62), 0.62), (warm.opacity(0), 1)])
                .frame(width: 0.74 * w, height: 0.98 * w)
                .offset(x: 0.44 * w, y: 0.04 * w)
            blob([(hot.opacity(0.85), 0), (hot.opacity(0), 1)])
                .frame(width: 0.34 * w, height: 0.22 * w)
                .offset(x: 0.34 * w, y: 0.66 * w)
        }
        .frame(width: w, height: w, alignment: .topLeading)
        .rotationEffect(.degrees(lx * -7))
        .offset(x: lx * -0.085 * s, y: ly * -0.07 * s)
        .frame(width: s, height: s)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x9FBDB2), location: 0),
                    .init(color: Color(hex: 0xCFE3DA), location: 0.55),
                    .init(color: Color(hex: 0xEEF7F2), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .clipShape(Circle())
    }

    private func blob(_ stops: [(Color, CGFloat)]) -> some View {
        Rectangle().fill(EllipticalGradient(
            stops: stops.map { Gradient.Stop(color: $0.0, location: $0.1) },
            center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
        ))
    }

    /// The body of the ball: a soft light from the top left, a dark band inside the rim, the rim
    /// itself catching light, and a bright crescent at the bottom where light leaves the far side.
    private func shade(_ s: CGFloat) -> some View {
        let deep = Color(.sRGB, red: 4 / 255, green: 26 / 255, blue: 20 / 255)
        return ZStack {
            Rectangle()
                .fill(EllipticalGradient(
                    stops: [
                        .init(color: .white.opacity(0.82), location: 0),
                        .init(color: .white.opacity(0.2), location: 0.55),
                        .init(color: .white.opacity(0), location: 0.72),
                    ],
                    center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
                ))
                .frame(width: 1.16 * s, height: 0.8 * s)
                .position(x: 0.6 * s, y: 0.97 * s)
            Rectangle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: .white.opacity(0.42), location: 0),
                        .init(color: .white.opacity(0.1), location: 0.3),
                        .init(color: .white.opacity(0), location: 0.5),
                    ],
                    center: UnitPoint(x: 0.34, y: 0.22), startRadius: 0, endRadius: 1.02 * s
                ))
            Rectangle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: deep.opacity(0), location: 0),
                        .init(color: deep.opacity(0), location: 0.6),
                        .init(color: deep.opacity(0.2), location: 0.8),
                        .init(color: deep.opacity(0.4), location: 0.93),
                        .init(color: .white.opacity(0.5), location: 0.985),
                        .init(color: .white.opacity(0.25), location: 1),
                    ],
                    center: .center, startRadius: 0, endRadius: s / 2
                ))
        }
        .frame(width: s, height: s)
        .clipShape(Circle())
        // The rim catching light at the top, and a little at the bottom.
        .overlay(
            Circle()
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.85), location: 0),
                            .init(color: .white.opacity(0), location: 0.22),
                            .init(color: .white.opacity(0), location: 0.8),
                            .init(color: .white.opacity(0.55), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: max(1, 0.024 * s)
                )
                .blur(radius: 0.012 * s)
        )
        .allowsHitTesting(false)
    }

    /// The window of light on top: it leans with the light.
    private func spec(_ s: CGFloat) -> some View {
        Rectangle()
            .fill(EllipticalGradient(
                stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.42),
                    .init(color: .white.opacity(0.5), location: 0.72),
                    .init(color: .white.opacity(0), location: 1),
                ],
                center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
            ))
            .frame(width: 0.36 * s, height: 0.19 * s)
            .rotationEffect(.degrees(-30 + lx * 26))
            .position(x: 0.38 * s, y: 0.19 * s)
            .offset(x: lx * 0.13 * s, y: ly * 0.08 * s)
            .frame(width: s, height: s)
            .allowsHitTesting(false)
    }

    private func glint(_ s: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.4),
                    .init(color: .white.opacity(0), location: 1),
                ],
                center: .center, startRadius: 0, endRadius: 0.03 * s
            ))
            .frame(width: 0.06 * s, height: 0.06 * s)
            .position(x: 0.67 * s, y: 0.22 * s)
            .offset(x: lx * 0.09 * s, y: ly * 0.06 * s)
            .frame(width: s, height: s)
            .allowsHitTesting(false)
    }

    // MARK: The glyph

    /// The plus, made of two bars that fold into a tick.
    private func glyphView(_ s: CGFloat) -> some View {
        Group {
            switch glyph {
            case .symbol(let name):
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 0.36 * s, height: 0.36 * s)
                    .foregroundStyle(.white)
            case .plus, .tick:
                let ticked = glyph == .tick || done
                ZStack {
                    bar(s)
                        .scaleEffect(x: ticked ? 0.5 : 1, y: 1)
                        .rotationEffect(.degrees(ticked ? 45 : 0))
                        .offset(x: ticked ? -0.101 * s : 0, y: ticked ? 0.057 * s : 0)
                    bar(s)
                        .scaleEffect(x: ticked ? 0.9 : 1, y: 1)
                        .rotationEffect(.degrees(ticked ? 130 : 90))
                        .offset(x: ticked ? 0.057 * s : 0, y: 0)
                }
                .animation(reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.52), value: ticked)
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 0.03 * s, y: 0.012 * s)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func bar(_ s: CGFloat) -> some View {
        Capsule()
            .fill(.white)
            .frame(width: 0.34 * s, height: max(2, 0.036 * s))
    }
}

/// While a finger is on it, the ball sits down a little (wider, shorter, from its foot).
private struct OrbPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(
                x: configuration.isPressed && !reduceMotion ? 1.05 : 1,
                y: configuration.isPressed && !reduceMotion ? 0.92 : 1,
                anchor: UnitPoint(x: 0.5, y: 0.92)
            )
            .animation(
                .timingCurve(0.3, 1.4, 0.5, 1, duration: configuration.isPressed ? 0.11 : 0.46),
                value: configuration.isPressed
            )
    }
}

/// The light: two numbers, -1 to 1, eased along a slow loop. Everything that leans reads them.
@MainActor @Observable
final class OrbLight {
    var x = 0.0
    var y = 0.0

    @ObservationIgnored private var startedAt: CFTimeInterval?
    @ObservationIgnored private var last: CFTimeInterval?
    private let ticker = FrameTicker()

    func start() {
        last = nil
        ticker.start(fps: 30) { [weak self] link in self?.step(link) }
    }

    func stop() {
        ticker.stop()
    }

    /// Back to the middle (Reduce Motion).
    func rest() {
        x = 0
        y = 0
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.05, now - (last ?? now))
        last = now
        let origin = startedAt ?? now
        startedAt = origin
        let t = now - origin
        let toX = sin(t * 0.62) * 0.7
        let toY = cos(t * 0.47) * 0.45 - 0.1
        let k = 1 - exp(-3 * dt)
        x += (toX - x) * k
        y += (toY - y) * k
    }
}
