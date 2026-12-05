import SwiftUI

// Construct Design · tonic's tiles, ported to SwiftUI for the cards in Mind's tools deck. Its motion is
// tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=tonic

/// One Mind tool as a Tonic tile: a ground of living colour (a flat gradient and three soft lobes drifting
/// on their own clocks, under film grain and a hairline), the name over its line top left, and one drawing
/// that moves: Breathe's waves, Ground's bubbles, Thought check's waveform, Wind down's and Sleep sounds'
/// rings, Three good things' dots, Mood boosters' heating slider. Drawn in Tonic's 182 × 218 tile and
/// scaled to the card. Only the front card moves; Reduce Motion holds everything still.
struct ToolTile: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Drawing: Equatable {
        case wave, bubbles, bars, ring, dots, slider
        /// A Lottie illustration (Resources/Lottie), playing on the front card.
        case art(String)
    }

    struct Lobe {
        let color: Color
        /// The solid core, as a share of the radius.
        let core: Double
        /// Its box in the 182 × 218 tile.
        let box: CGRect
    }

    struct Ground {
        let colors: [Color]
        let start: UnitPoint
        let end: UnitPoint
        let lobes: [Lobe]

        /// A Tonic ground from any two colours (light end first): the flat gradient, a light lobe high up,
        /// a deep one low on the left and a soft glow low on the right.
        static func from(_ colors: [Color]) -> Ground {
            let light = colors.first ?? .gray
            let deep = colors.last ?? light
            return Ground(colors: [light, deep], start: UnitPoint(x: 0.3, y: 0), end: UnitPoint(x: 0.7, y: 1), lobes: [
                Lobe(color: light.mix(with: .white, by: 0.45), core: 0.18, box: CGRect(x: 40, y: -70, width: 230, height: 230)),
                Lobe(color: deep.mix(with: .black, by: 0.45), core: 0.3, box: CGRect(x: -90, y: 90, width: 240, height: 240)),
                Lobe(color: light.mix(with: .white, by: 0.2).opacity(0.6), core: 0.2, box: CGRect(x: 60, y: 110, width: 190, height: 170)),
            ])
        }
    }

    let title: String
    let line: String
    /// The big number and its small unit (empty for none).
    let number: String
    let unit: String
    /// The words along the bottom; two make the ends (left and right).
    let words: [String]
    let drawing: Drawing
    let ground: Ground
    /// 0 to 1: the ring's share, the slider's value, or how many of seven dots are lit (× 7).
    let value: Double
    let front: Bool
    /// A pick mark top right: filled when picked, an empty ring when not, none when nil.
    var picked: Bool?

    init(
        title: String,
        line: String,
        number: String,
        unit: String,
        words: [String],
        drawing: Drawing,
        ground: Ground,
        value: Double,
        front: Bool,
        picked: Bool? = nil
    ) {
        self.title = title
        self.line = line
        self.number = number
        self.unit = unit
        self.words = words
        self.drawing = drawing
        self.ground = ground
        self.value = value
        self.front = front
        self.picked = picked
    }

    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        TimelineView(.animation(minimumInterval: nil, paused: !front || reduced)) { timeline in
            let t = reduced ? 0 : timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let k = geo.size.width / 182
                ZStack(alignment: .topLeading) {
                    Canvas { g, size in
                        paintGround(&g, size: size, k: k, t: t)
                        var d = g
                        d.translateBy(x: 0, y: (size.height - 218 * k) / 2)
                        d.scaleBy(x: k, y: k)
                        paintDrawing(&d, t: t)
                    }
                    labels(k: k, height: geo.size.height)
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.04)), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    // MARK: Words

    private func labels(k: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Typography.button)
                Text(line).font(Typography.subtext).opacity(0.56)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 13 * k)
            .padding(.top, 12 * k)
            .padding(.trailing, (picked == nil ? 13 : 40) * k)

            if let picked {
                Image(systemName: "checkmark")
                    .opacity(picked ? 1 : 0)
                    .font(Typography.caption)
                    .fontWeight(.heavy)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(picked ? Color.white : Color.clear))
                    .overlay(Circle().strokeBorder(Color.white.opacity(picked ? 0 : 0.7), lineWidth: 1.5))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 12 * k)
                    .padding(.trailing, 13 * k)
                    .animation(.spring(response: 0.45, dampingFraction: 0.62), value: picked)
                    .accessibilityHidden(true)
            }

            if case let .art(name) = drawing {
                LottieArt(name, animates: front && !reduced)
                    .frame(height: 150 * k)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 52 * k + (height - 218 * k) / 2)
                    .accessibilityHidden(true)
            }

            if !number.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(number).font(Typography.numeral(56)).monospacedDigit()
                    if !unit.isEmpty {
                        Text(unit).font(Typography.caption).opacity(0.7)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, (drawing == .ring ? 96 : drawing == .dots || drawing == .slider ? 70 : 62) * k + (height - 218 * k) / 2)
            }

            HStack {
                ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                    if i > 0 { Spacer(minLength: 8) }
                    Text(word)
                }
            }
            .font(Typography.caption)
            .opacity(0.6)
            .padding(.horizontal, 13 * k)
            .padding(.bottom, 12 * k)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .foregroundStyle(.white)
    }

    // MARK: Ground

    /// Lobes drift between two places, easing in and out, back and forth on clocks of 9, 11 and 13 s.
    private static let drifts: [(from: (Double, Double, Double), to: (Double, Double, Double), period: Double)] = [
        ((-10, 6, 1), (14, -10, 1.12), 9),
        ((8, -8, 1.08), (-12, 12, 0.94), 11),
        ((0, 10, 0.96), (6, -14, 1.1), 13),
    ]

    private func paintGround(_ g: inout GraphicsContext, size: CGSize, k: CGFloat, t: Double) {
        let rect = CGRect(origin: .zero, size: size)
        g.fill(Path(rect), with: .linearGradient(Gradient(colors: ground.colors),
                                                 startPoint: CGPoint(x: ground.start.x * size.width, y: ground.start.y * size.height),
                                                 endPoint: CGPoint(x: ground.end.x * size.width, y: ground.end.y * size.height)))
        let dy = (size.height - 218 * k) / 2
        for (i, lobe) in ground.lobes.enumerated() {
            let drift = Self.drifts[i % 3]
            let u = (t / drift.period).truncatingRemainder(dividingBy: 2)
            let e = (1 - cos(.pi * (u < 1 ? u : 2 - u))) / 2
            let ox = drift.from.0 + (drift.to.0 - drift.from.0) * e
            let oy = drift.from.1 + (drift.to.1 - drift.from.1) * e
            let s = drift.from.2 + (drift.to.2 - drift.from.2) * e
            let box = lobe.box
            var c = g
            c.translateBy(x: (box.midX + ox) * k, y: (box.midY + oy) * k + dy)
            c.scaleBy(x: box.width / 2 * k * s, y: box.height / 2 * k * s)
            c.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                   with: .radialGradient(Gradient(stops: [
                       .init(color: lobe.color, location: 0),
                       .init(color: lobe.color, location: lobe.core),
                       .init(color: lobe.color.opacity(0), location: 1),
                   ]), center: .zero, startRadius: 0, endRadius: 1))
        }
        // Film grain: fixed specks, half light and half dark, over everything at a low opacity.
        var grain = g
        grain.blendMode = .overlay
        grain.opacity = 0.34
        grain.fill(Self.grainLight.applying(CGAffineTransform(scaleX: size.width / 300, y: size.height / 380)), with: .color(.white.opacity(0.5)))
        grain.fill(Self.grainDark.applying(CGAffineTransform(scaleX: size.width / 300, y: size.height / 380)), with: .color(.black.opacity(0.5)))
    }

    private static func specks(seed: UInt64) -> Path {
        var state = seed
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
        var p = Path()
        for _ in 0..<2600 {
            p.addRect(CGRect(x: next() * 300, y: next() * 380, width: 1, height: 1))
        }
        return p
    }

    private static let grainLight = specks(seed: 7)
    private static let grainDark = specks(seed: 19)

    // MARK: Drawings (in the 182 × 218 tile)

    private func paintDrawing(_ g: inout GraphicsContext, t: Double) {
        switch drawing {
        case .wave: wave(&g, t: t)
        case .bubbles: bubbles(&g, t: t)
        case .bars: bars(&g, t: t)
        case .ring: ring(&g, t: t)
        case .dots: dots(&g, t: t)
        case .slider: slider(&g)
        case .art: break
        }
    }

    /// Two fine waves (breath and pulse) travelling across a hairline, fading in from the left, with a
    /// marker riding the main one at 72% of the way.
    private func wave(_ g: inout GraphicsContext, t: Double) {
        let W = 158.0, mid = 28.0, ph = 0.9 + t * 1.05
        func env(_ x: Double) -> Double { min(1, 0.22 + x / W * 1.25) }
        func a(_ x: Double) -> Double { sin(x / W * .pi * 2.7 - ph) * 12 * env(x) }
        func b(_ x: Double) -> Double { sin(x / W * .pi * 2.7 - ph + .pi * 0.84) * 9 * env(x) }
        var c = g
        c.translateBy(x: 12, y: 118)
        func trace(_ f: (Double) -> Double) -> Path {
            var p = Path()
            var x = 0.0
            while x <= W {
                let pt = CGPoint(x: x, y: mid + f(x))
                if x == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                x += 3
            }
            return p
        }
        let fade = { (color: Color) in
            GraphicsContext.Shading.linearGradient(Gradient(stops: [
                .init(color: color.opacity(0), location: 0), .init(color: color, location: 0.22),
            ]), startPoint: .zero, endPoint: CGPoint(x: W, y: 0))
        }
        var line = Path()
        line.move(to: CGPoint(x: 0, y: mid))
        line.addLine(to: CGPoint(x: W, y: mid))
        c.stroke(line, with: fade(.white.opacity(0.7)), lineWidth: 1)
        let ink = Color(hex: 0xFBFFD6)
        c.stroke(trace(b), with: fade(ink.opacity(0.6)), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        c.stroke(trace(a), with: fade(ink), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        let mx = W * 0.72, my = mid + a(mx) - 3
        var mark = Path()
        mark.move(to: CGPoint(x: mx - 4.5, y: my - 7.5))
        mark.addLine(to: CGPoint(x: mx + 4.5, y: my - 7.5))
        mark.addLine(to: CGPoint(x: mx, y: my))
        mark.closeSubpath()
        c.fill(mark, with: .color(.white))
    }

    private static let homes: [(Double, Double, Double, Double)] = [
        (78, 104, 7.5, 0.3), (96, 118, 9, 1.9), (112, 100, 5, 3.1), (70, 126, 4.5, 4.4), (104, 138, 6.5, 5.2),
        (124, 124, 4, 0.9), (86, 146, 3.5, 2.6), (58, 108, 3, 3.8), (132, 144, 3, 1.2), (118, 84, 3.5, 5.7),
        (66, 150, 2.5, 2.2), (140, 106, 2.5, 4.9), (92, 86, 2.5, 0.6),
    ]

    /// A scatter of soft blue bubbles over a crosshair, each wandering ±4.5 round its home and breathing.
    private func bubbles(_ g: inout GraphicsContext, t: Double) {
        let box = CGRect(x: 16, y: 62, width: 150, height: 112)
        var cross = Path()
        cross.move(to: CGPoint(x: box.minX, y: box.midY))
        cross.addLine(to: CGPoint(x: box.maxX, y: box.midY))
        cross.move(to: CGPoint(x: box.midX, y: box.minY))
        cross.addLine(to: CGPoint(x: box.midX, y: box.maxY))
        g.stroke(cross, with: .color(.white.opacity(0.2)), lineWidth: 1)
        let dot = Color(hex: 0x3FA8FF)
        for (hx, hy, r, ph) in Self.homes {
            let x = hx + sin(t * 0.7 + ph) * 4.5
            let y = hy + cos(t * 0.55 + ph * 1.7) * 4.5
            let rr = r * (1 + 0.14 * sin(t * 1.3 + ph))
            var c = g
            c.opacity = r < 3 ? 0.55 : 1
            c.fill(Path(ellipseIn: CGRect(x: x - rr - 3, y: y - rr - 3, width: (rr + 3) * 2, height: (rr + 3) * 2)),
                   with: .radialGradient(Gradient(colors: [dot.opacity(0.35), dot.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: rr * 0.6, endRadius: rr + 3))
            c.fill(Path(ellipseIn: CGRect(x: x - rr, y: y - rr, width: rr * 2, height: rr * 2)),
                   with: .radialGradient(Gradient(stops: [
                       .init(color: dot.mix(with: .white, by: 0.55), location: 0),
                       .init(color: dot, location: 0.55),
                       .init(color: dot.mix(with: Color(hex: 0x001A70), by: 0.24), location: 1),
                   ]), center: CGPoint(x: x - rr * 0.28, y: y - rr * 0.4), startRadius: 0, endRadius: rr * 1.2))
        }
    }

    /// A waveform of 25 thin bars, each flickering between 38% and 100% on its own clock; the middle five warm.
    private func bars(_ g: inout GraphicsContext, t: Double) {
        let count = 25
        let total = Double(count) * 1.5 + Double(count - 1) * 3.5
        var x = (182 - total) / 2
        for i in 0..<count {
            let h = 5 + 34 * exp(-pow(Double(i - 12), 2) / 26)
            let d = 0.5 + Double((i * 37) % 11) * 0.06
            let delay = -Double((i * 53) % 17) * 0.09
            let u = ((t - delay) / d).truncatingRemainder(dividingBy: 2)
            let e = (1 - cos(.pi * (u < 1 ? u : 2 - u))) / 2
            let hh = h * (0.38 + 0.62 * e)
            let warm = abs(i - 12) < 3
            g.fill(Path(roundedRect: CGRect(x: x, y: 150 - hh / 2, width: 1.5, height: hh), cornerRadius: 0.75),
                   with: .color(warm ? Color(hex: 0xFFC46B) : .white.opacity(0.5)))
            x += 5
        }
    }

    /// A thin ring with its share drawn in white and a bead of light breathing at the end of the arc.
    private func ring(_ g: inout GraphicsContext, t: Double) {
        let c = CGPoint(x: 91, y: 116), r = 44.0
        g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.3)), lineWidth: 1)
        let share = max(0, min(1, value))
        if share > 0.006 {
            var arc = Path()
            arc.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share), clockwise: false)
            g.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: 2.25, lineCap: .round))
        }
        let a = (-90 + 360 * share) * .pi / 180
        let bead = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
        let ink = Color(hex: 0xE9F78A)
        let u = (t / 2.4).truncatingRemainder(dividingBy: 2)
        let e = (1 - cos(.pi * (u < 1 ? u : 2 - u))) / 2
        let halo = 9 * (0.72 + 0.46 * e)
        g.fill(Path(ellipseIn: CGRect(x: bead.x - halo, y: bead.y - halo, width: halo * 2, height: halo * 2)), with: .color(ink.opacity(0.2 - 0.12 * e)))
        g.fill(Path(ellipseIn: CGRect(x: bead.x - 5.5, y: bead.y - 5.5, width: 11, height: 11)), with: .color(ink.opacity(0.3)))
        g.fill(Path(ellipseIn: CGRect(x: bead.x - 3, y: bead.y - 3, width: 6, height: 6)), with: .color(ink))
    }

    /// Seven dots, the days lit: 8pt white for a day kept, 4pt at 50% for the rest.
    private func dots(_ g: inout GraphicsContext, t: Double) {
        let lit = Int((value * 7).rounded())
        for i in 0..<7 {
            let x = 14 + Double(i) * (154.0 / 6)
            let on = i < lit
            let r = on ? 4.0 : 2.0
            g.fill(Path(ellipseIn: CGRect(x: x - r, y: 150 - r, width: r * 2, height: r * 2)), with: .color(on ? .white : .white.opacity(0.5)))
        }
    }

    /// A track with a fill that warms toward white, and a small triangle under it at the value.
    private func slider(_ g: inout GraphicsContext) {
        let v = max(0, min(1, value))
        let x0 = 12.0, x1 = 170.0, y = 150.0
        g.fill(Path(roundedRect: CGRect(x: x0, y: y, width: x1 - x0, height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.22)))
        let w = (x1 - x0) * v
        if w > 1 {
            g.fill(Path(roundedRect: CGRect(x: x0, y: y, width: w, height: 3), cornerRadius: 1.5),
                   with: .linearGradient(Gradient(stops: [
                       .init(color: .white.opacity(0), location: 0),
                       .init(color: Color(hex: 0xFFE2C4), location: 0.7),
                       .init(color: .white, location: 1),
                   ]), startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x0 + w, y: y)))
        }
        let tx = x0 + w
        var tri = Path()
        tri.move(to: CGPoint(x: tx, y: y + 7.6))
        tri.addLine(to: CGPoint(x: tx + 5.2, y: y + 15.4))
        tri.addLine(to: CGPoint(x: tx - 5.2, y: y + 15.4))
        tri.closeSubpath()
        g.fill(tri, with: .color(.white))
    }
}
