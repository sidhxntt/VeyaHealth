import SwiftUI

/// The CSS that the scene ported from Construct Design's web hero is written in (BloomScene):
/// timing curves, keyframe loops and elliptical radial gradients, so their numbers can be copied as they are.
enum SceneCurve {
    /// CSS `cubic-bezier(x1, y1, x2, y2)` at `x` (0…1).
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func sample(_ a: Double, _ b: Double, _ t: Double) -> Double {
            let u: Double = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        // Bisection: exact enough in 24 steps, and never fails on flat curves.
        var lo: Double = 0
        var hi: Double = 1
        var t = x
        for _ in 0..<24 {
            t = (lo + hi) / 2
            if sample(x1, x2, t) < x { lo = t } else { hi = t }
        }
        return sample(y1, y2, t)
    }

    /// CSS `ease-in-out`.
    static func easeInOut(_ x: Double) -> Double { bezier(0.42, 0, 0.58, 1, x) }
    /// CSS `ease-out`.
    static func easeOut(_ x: Double) -> Double { bezier(0, 0, 0.58, 1, x) }

    /// Where a looping animation is, 0…1, `t` seconds in; a negative `delay` starts it part-way, as in CSS.
    static func loop(_ t: Double, period: Double, delay: Double = 0) -> Double {
        let u = (t - delay) / period
        return u - u.rounded(.down)
    }

    /// Keyframes at 0%, 50% and 100% (out and back), each half eased in and out: 0 → 1 → 0.
    static func pulse(_ t: Double, period: Double, delay: Double = 0) -> Double {
        let u = loop(t, period: period, delay: delay)
        return u < 0.5 ? easeInOut(u * 2) : 1 - easeInOut((u - 0.5) * 2)
    }

    /// `animation: … ease-in-out infinite alternate`: 0 → 1, then back, each way taking `period`.
    static func alternate(_ t: Double, period: Double, reverse: Bool = false) -> Double {
        let u = loop(t, period: period * 2) * 2
        let k = easeInOut(u < 1 ? u : 2 - u)
        return reverse ? 1 - k : k
    }
}

/// A CSS `radial-gradient(rx ry at x y, …)` filling the view: an ellipse with `radii` centred at `center`, its last
/// colour carried past the edge as CSS does. For `closest-side` in a box, the centre is the box's and the radii are
/// its half sides. Fades end in the colour at zero alpha, never in `.clear`, so they don't grey in the middle.
struct EllipseGradient: View {
    let stops: [Gradient.Stop]
    let center: CGPoint
    let radii: CGSize

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            // A circle of the horizontal radius, squashed to the vertical one from the top edge.
            let squash = max(radii.height, 0.001) / max(radii.width, 0.001)
            RadialGradient(stops: stops, center: UnitPoint(x: center.x / w, y: center.y / h), startRadius: 0, endRadius: max(radii.width, 0.001))
                .frame(width: w, height: h / squash)
                .scaleEffect(x: 1, y: squash, anchor: .top)
                .frame(width: w, height: h, alignment: .top)
        }
        .clipped()
    }
}
