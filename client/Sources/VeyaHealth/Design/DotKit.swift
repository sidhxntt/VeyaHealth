import SwiftUI

/// The digital twin's look for flat pieces beside it (the Health Profile's map, design A of three, chosen 7 Dec):
/// everything is fine dots that add up where they overlap on a dark ground. Streams of dots drift between two points, a
/// ball of dots turns slowly, a band of dots circles a number. Each dot keeps its own place and pace from frame to
/// frame (`noise`), so nothing flickers. **Landing**, as the twin gathers: when a piece appears its dots fly in from
/// around it and settle (the balls first, then the streams growing out from them, the band closing in), in about two
/// seconds. Reduce Motion: one still frame, already landed. Off screen (`dotsPaused`): the clock stops.
/// See DESIGN.md › Overall Health Profile › The map is in the twin's dots.
enum DotKit {
    /// A steady value in 0..<1 for a pair of numbers: the same on every frame.
    static func noise(_ a: Int, _ b: Int) -> Double {
        let value = sin(Double(a) * 127.1 + Double(b) * 311.7) * 43758.5453
        return value - value.rounded(.down)
    }

    /// A steady value clustered round 0 (about ±2 at the far ends): how far a dot sits from the middle of its band.
    static func spread(_ a: Int, _ b: Int) -> Double {
        (noise(a, b) + noise(a, b + 1) + noise(a, b + 2) + noise(a, b + 3) - 2) / 0.58
    }

    /// The clock the dots move by, kept small so it stays exact.
    static func seconds(_ date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36000)
    }

    /// 0...1, fast at first and settling: how far a dot has landed.
    static func ease(_ amount: Double) -> Double {
        1 - pow(1 - min(1, max(0, amount)), 3)
    }

    /// A colour made for light grounds, lifted towards white so its dots carry on black.
    static func lifted(_ color: Color) -> Color { color.mix(with: .white, by: 0.22) }

    static func dot(_ context: inout GraphicsContext, x: Double, y: Double, radius: Double, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }
}

private struct DotsPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The dot pieces are off screen: their clocks stop.
    var dotsPaused: Bool {
        get { self[DotsPausedKey.self] }
        set { self[DotsPausedKey.self] = newValue }
    }
}

/// Streams of fine dots drifting from point to point: thicker and denser with more connections, fading out before
/// each end (where a ball of dots stands) and before the middle (where the score is). A pair with no connection
/// is a thin, sparse, faint stream.
struct DotStreams: View {
    struct Stream {
        let from: CGPoint
        let to: CGPoint
        let color: Color
        /// How many connections it stands for: its width and how many dots it has.
        let count: Int
        /// 0...1: dimmed when the map is filtered to something else.
        let strength: Double
    }

    let streams: [Stream]
    /// The middle the streams keep clear of, and by how far.
    let center: CGPoint
    var clear: Double = 60
    /// How far from each end a stream starts.
    var ends: Double = 24
    /// On a dark ground the dots add up where they overlap; on a light one they're laid over each other.
    var adds = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dotsPaused) private var paused
    @State private var born = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || paused)) { timeline in
            let time = reduceMotion ? 0 : DotKit.seconds(timeline.date)
            // Landing: the streams grow out from their two ends once the balls have formed, each dot settling onto
            // its line from a wide scatter.
            let gather = reduceMotion ? 10 : (timeline.date.timeIntervalSince(born) - 0.45) / 1.3
            Canvas { context, _ in
                context.blendMode = adds ? .plusLighter : .normal
                for (index, stream) in streams.enumerated() {
                    let dx = Double(stream.to.x - stream.from.x), dy = Double(stream.to.y - stream.from.y)
                    let length = (dx * dx + dy * dy).squareRoot()
                    guard length > 1, stream.strength > 0 else { continue }
                    let ux = dx / length, uy = dy / length
                    let strands = min(stream.count, 8)
                    let dots = stream.count == 0 ? 30 : 80 + strands * 42
                    let width = stream.count == 0 ? 0.5 : 1.1 + Double(strands) * 0.5
                    let key = index * 7
                    for dot in 0..<dots {
                        let bright = DotKit.noise(key + 3, dot)
                        let pace = 0.5 + DotKit.noise(key + 2, dot)
                        let along = (DotKit.noise(key + 1, dot) + time * 0.018 * pace).truncatingRemainder(dividingBy: 1) * length
                        let landed = DotKit.ease(gather * 1.6 - min(along, length - along) / (length / 2) * 0.6)
                        guard landed > 0 else { continue }
                        let across = DotKit.spread(key + 4, dot * 5) * width * (1 + (1 - landed) * 6)
                        let x = Double(stream.from.x) + ux * along - uy * across, y = Double(stream.from.y) + uy * along + ux * across
                        let fromMiddle = ((x - Double(center.x)) * (x - Double(center.x)) + (y - Double(center.y)) * (y - Double(center.y))).squareRoot()
                        let fade = min(1, (along - ends) / 22, (length - ends - along) / 22, (fromMiddle - clear) / 14)
                        guard fade > 0 else { continue }
                        DotKit.dot(&context, x: x, y: y, radius: 0.5 + 0.55 * bright,
                                   color: stream.color.opacity(0.8 * fade * (0.45 + 0.55 * bright) * stream.strength * landed))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A ball of fine dots turning slowly, as the twin's skin is drawn: brightest where its surface is seen edge-on,
/// so the outline glows and the middle stays open for an icon; the far side shows through, fainter.
struct DotSphere: View {
    let color: Color
    let size: CGFloat
    var dots = 280
    /// Where in its turn it starts, so several side by side don't turn in step.
    var turn: Double = 0
    /// As `DotStreams.adds`.
    var adds = true
    /// Seconds before it starts to land.
    var delay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dotsPaused) private var paused
    @State private var born = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || paused)) { timeline in
            let angle = (reduceMotion ? 0 : DotKit.seconds(timeline.date) * 0.22) + turn
            // Landing: its dots fly in from around it, each along its own direction, a few at a time.
            let gather = reduceMotion ? 10 : (timeline.date.timeIntervalSince(born) - delay) / 1.1
            Canvas { context, canvas in
                context.blendMode = adds ? .plusLighter : .normal
                let radius = Double(size) / 2, middleX = Double(canvas.width) / 2, middleY = Double(canvas.height) / 2
                let cosine = cos(angle), sine = sin(angle), golden = Double.pi * (1 + 5.0.squareRoot())
                for index in 0..<dots {
                    let polar = acos(1 - 2 * (Double(index) + 0.5) / Double(dots)), around = golden * Double(index)
                    let x0 = sin(polar) * cos(around), y = cos(polar), z0 = sin(polar) * sin(around)
                    let x = x0 * cosine + z0 * sine, z = -x0 * sine + z0 * cosine
                    let landed = DotKit.ease(gather * 1.45 - DotKit.noise(9, index) * 0.45)
                    guard landed > 0 else { continue }
                    let reach = radius * (1 + (1 - landed) * 1.3)
                    let alpha = (0.2 + 0.8 * pow(1 - abs(z), 1.5)) * (z < 0 ? 0.5 : 1) * landed
                    DotKit.dot(&context, x: middleX + x * reach, y: middleY - y * reach, radius: (0.75 + 0.35 * max(z, 0)) * Double(size) / 52,
                               color: color.opacity(alpha))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A band of fine dots circling a number: dense and bright from the top round to `progress`, sparse and faint past
/// it. The dots drift round slowly; the bright part stays where it is.
struct DotBand: View {
    let progress: Double
    let color: Color
    var dots = 700
    /// As `DotStreams.adds`.
    var adds = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dotsPaused) private var paused
    @State private var born = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || paused)) { timeline in
            let time = reduceMotion ? 0 : DotKit.seconds(timeline.date)
            let age = timeline.date.timeIntervalSince(born)
            // Landing: the band closes in from outside, then the bright part sweeps round to the score.
            let gather = reduceMotion ? 10 : (age - 0.25) / 1.2
            let reached = progress * (reduceMotion ? 1 : DotKit.ease((age - 0.9) / 1.1))
            Canvas { context, canvas in
                context.blendMode = adds ? .plusLighter : .normal
                let middleX = Double(canvas.width) / 2, middleY = Double(canvas.height) / 2
                let radius = Double(min(canvas.width, canvas.height)) / 2 - 9
                for index in 0..<dots {
                    let bright = DotKit.noise(4, index)
                    let around = (DotKit.noise(1, index) + time * 0.006 * (0.5 + DotKit.noise(2, index))).truncatingRemainder(dividingBy: 1)
                    let on = around <= reached
                    if !on, bright > 0.45 { continue }
                    let landed = DotKit.ease(gather * 1.45 - DotKit.noise(5, index) * 0.45)
                    guard landed > 0 else { continue }
                    let angle = -Double.pi / 2 + around * 2 * .pi
                    let distance = (radius + DotKit.spread(3, index * 5) * (on ? 2.4 : 1.7)) * (1 + (1 - landed) * 0.55)
                    DotKit.dot(&context, x: middleX + cos(angle) * distance, y: middleY + sin(angle) * distance,
                               radius: on ? 0.6 + 0.5 * bright : 0.6, color: color.opacity((on ? 0.5 + 0.5 * bright : 0.28) * landed))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
