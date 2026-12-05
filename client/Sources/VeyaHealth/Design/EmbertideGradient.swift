import SwiftUI

/// Embertide: a living gradient from Construct Design (fluted glass · ember and teal). Ember orange, rust, slate
/// teal and a pale cream light folding through each other in a navy dark, seen through narrow fluted glass: the
/// ribs stay, the colours stream and swap places behind them. The design's WebGL shader as a Metal colour effect
/// (`Embertide.metal`); it fills what it's given, keeps moving without repeating, holds a still frame under
/// Reduce Motion and rests off screen. Colours: #03090F #08141D #173039 #3F6670 #D9D1BE #5E1F06 #B9501A #F29445
/// #7A2A44.
struct EmbertideGradient: View {
    /// How fast it moves (1 = as in the library, 0 = still).
    var speed: Double = 1
    /// Film grain (0 = none, 1 = as in the library).
    var grain: Double = 1
    /// How large the pattern is (1 = as in the library).
    var size: Double = 1
    /// Veya: how much lighter than the library (0 = as in the library).
    var lift: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.displayScale) private var displayScale
    @State private var clock = EmbertideClock()
    @State private var shown = false

    var body: some View {
        TimelineView(.animation(paused: reduce || !shown)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let t = clock.advance(to: now, speed: reduce ? 0 : speed)
            let frame: Double = reduce ? 1 : floor(now * 1000 / 83.333)
            GeometryReader { geo in
                Rectangle()
                    .colorEffect(ShaderLibrary.embertideGradient(
                        .float2(geo.size),
                        .float(Float(t.truncatingRemainder(dividingBy: 20000))),
                        .float(Float(frame.truncatingRemainder(dividingBy: 997))),
                        .float(Float(grain)),
                        .float(Float(size)),
                        .float(Float(min(displayScale, 1.5))),
                        .float(Float(lift))
                    ))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { shown = true }
        .onDisappear { shown = false }
        .onScrollVisibilityChange(threshold: 0.01) { shown = $0 }
    }
}

/// The design's clock: starts at 1054.7 and runs by the frame time (at most 0.1s a step) times the speed, so it
/// never jumps after a pause. A plain class: the timeline redraws it.
@MainActor
final class EmbertideClock {
    private var clock: Double = 1054.7
    private var last: Double?

    func advance(to now: Double, speed: Double) -> Double {
        if let last { clock += min(0.1, max(0, now - last)) * speed }
        last = now
        return clock
    }
}
