import SwiftUI
import UIKit

// Construct Design · icon-plate, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=icon-plate
//
// A row of round icons, each a small lit glass ball. Left alone, a light travels from one to the next
// (a 6.4 s round, each ball 1.6 s after the one before it, brightening to 1.28 at 9% of the round and back
// by 26%). Press one: it sinks to 90% at once (90 ms) and springs back (the design's cubic-bezier
// .3,1.4,.5,1 over 420 ms), it lights up (brightness 1.3, saturation 1.3) and the others dim (0.86, 0.8),
// with a low tap and the ball's own note. Its action runs 220 ms later, so the press is seen first; the
// light lets go by itself 1.6 s after the press, as the design's does.
//
// Veya Health's version: no glass plate behind the balls and no pools of light under them (the balls sit
// straight on the sky, as the header's icons did, with no shadows); the balls are the app's own tints, and a ball can hold
// any content (a symbol, or the memoji) and wear a ring outside it (the health score).
// Reduced motion: the light doesn't travel and nothing springs; a press still lights the ball.

struct IconPlateRow: View {
    struct Item: Identifiable {
        let id: String
        /// The ball's colour: its light and its glass.
        let tint: Color
        /// What it does, for VoiceOver.
        let label: String
        var hint: String? = nil
        /// Inside the ball: a symbol or a picture, sized to fit the ball.
        let content: AnyView
        /// A ring just outside the ball, 0–1 of the way round, in a colour (the score ring).
        var ring: (progress: Double, color: Color)? = nil
        let action: () -> Void

        /// A white SF Symbol at half the ball.
        static func symbol(_ id: String, _ name: String, tint: Color, label: String, hint: String? = nil, action: @escaping () -> Void) -> Item {
            Item(id: id, tint: tint, label: label, hint: hint, content: AnyView(
                GeometryReader { geo in
                    Image(systemName: name)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .frame(width: geo.size.width * 0.46, height: geo.size.height * 0.46)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            ), action: action)
        }

        /// You: the memoji in a ball of the score's colour (mixed 55% with white, so the face reads), the
        /// score ring round it. `score` is 0–100.
        static func you(score: Int, action: @escaping () -> Void) -> Item {
            let tint = Theme.scoreColor(score)
            return Item(
                id: "you",
                tint: tint.mix(with: .white, by: 0.55),
                label: "Profile and settings, health score \(score)",
                content: AnyView(UserAvatar(size: 40).frame(maxWidth: .infinity, maxHeight: .infinity)),
                ring: (progress: Double(score) / 100, color: tint),
                action: action
            )
        }
    }

    let items: [Item]
    /// The balls' diameter (the touch area is never under 44pt).
    var size: CGFloat = 44
    var spacing: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit: Int?
    @State private var letGo: Task<Void, Never>?

    /// The travelling light's round, and the step from one ball to the next.
    private static let cycle: Double = 6.4
    private static let step: Double = 1.6
    private static var spring: Animation { .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.42) }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || lit != nil)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: spacing) {
                ForEach(items.indices, id: \.self) { i in
                    ball(i, pass: reduceMotion || lit != nil ? 0 : Self.pass(t - Double(i) * Self.step))
                }
            }
        }
        .onDisappear { letGo?.cancel() }
    }

    /// The travelling light on one ball: 0 to 1 by 9% of the round, back to 0 by 26%, ease-in-out.
    static func pass(_ t: Double) -> Double {
        let p = (t.truncatingRemainder(dividingBy: cycle) + cycle).truncatingRemainder(dividingBy: cycle) / cycle
        func ease(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
        if p < 0.09 { return ease(p / 0.09) }
        if p < 0.26 { return 1 - ease((p - 0.09) / 0.17) }
        return 0
    }

    private func ball(_ i: Int, pass: Double) -> some View {
        let item = items[i]
        let on = lit == i
        let dim = lit != nil && !on
        let brightness: Double = on ? 0.12 : dim ? -0.07 : 0.11 * pass
        let saturation: Double = on ? 1.3 : dim ? 0.8 : 1 + 0.25 * pass
        return Button { press(i) } label: {
            object(item)
                .brightness(brightness)
                .saturation(saturation)
                .scaleEffect(on && !reduceMotion ? 0.9 : 1)
                .animation(reduceMotion ? nil : Self.spring, value: on)
                .animation(.easeInOut(duration: 0.3), value: dim)
                .overlay {
                    if let ring = item.ring {
                        ProgressRing(progress: ring.progress, lineWidth: 3, color: ring.color, track: ring.color.opacity(0.18))
                            .frame(width: size + 12, height: size + 12)
                    }
                }
                .frame(minWidth: max(44, item.ring == nil ? size : size + 12), minHeight: max(44, item.ring == nil ? size : size + 12))
                .contentShape(Circle())
        }
        .buttonStyle(SinkStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(Text(item.label))
        .accessibilityHint(Text(item.hint ?? ""))
    }

    private func object(_ item: Item) -> some View {
        GlassBall(tint: item.tint, size: size) { item.content }
    }

    private func press(_ i: Int) {
        lit = i
        BoardSound.plate(i)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        letGo?.cancel()
        let action = items[i].action
        letGo = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            action()
            // It lets go by itself, as the reference does.
            try? await Task.sleep(for: .milliseconds(1380))
            guard !Task.isCancelled else { return }
            lit = nil
        }
    }
}

/// Under a finger the ball sinks to 90% at once (90ms), and springs back.
private struct SinkStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.09) : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.42),
                value: configuration.isPressed
            )
    }
}

/// One of the plate's glass balls on its own, for show (inside a card that is itself the button): lit from
/// the top left, darker at its rim, no shadows. With `travels`, the plate's light passes over it once a
/// round (6.4 s), unless Reduce Motion is on.
struct GlassBall<Content: View>: View {
    let tint: Color
    var size: CGFloat = 44
    var travels = false
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if travels && !reduceMotion {
            TimelineView(.animation) { context in
                let pass = IconPlateRow.pass(context.date.timeIntervalSinceReferenceDate)
                ball
                    .brightness(0.11 * pass)
                    .saturation(1 + 0.25 * pass)
            }
        } else {
            ball
        }
    }

    private var ball: some View {
        Circle()
            .fill(RadialGradient(
                stops: [
                    .init(color: tint.mix(with: .white, by: 0.82), location: 0),
                    .init(color: tint.mix(with: .white, by: 0.35), location: 0.3),
                    .init(color: tint, location: 0.78),
                    .init(color: tint.mix(with: .black, by: 0.25), location: 1),
                ],
                center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: size * 0.72
            ))
            .overlay(content().clipShape(Circle()))
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center),
                    lineWidth: max(1, size / 44)
                )
            )
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(colors: [.black.opacity(0), .black.opacity(0.28)], startPoint: .center, endPoint: .bottom),
                    lineWidth: 3 * max(1, size / 44)
                )
                .blur(radius: 2 * max(1, size / 44))
                .clipShape(Circle())
            )
            .frame(width: size, height: size)
    }
}

extension GlassBall where Content == AnyView {
    /// A white SF Symbol at 46% of the ball.
    init(symbol: String, tint: Color, size: CGFloat = 44, travels: Bool = false) {
        self.tint = tint
        self.size = size
        self.travels = travels
        self.content = {
            AnyView(
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .frame(width: size * 0.46, height: size * 0.46)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            )
        }
    }
}
