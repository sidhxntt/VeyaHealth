import QuartzCore
import SwiftUI

// The profile map as a little clay model, built on the quest's (Construct Design · dash) tilt: the same
// `QuestMotion` physics, untouched. The slab, its rods and the shadows are drawn on the ground and tilt
// with it; the sources, the score and the numbers float above it and slide against it as it turns.

/// A clay shade of a colour: lighter towards white (positive) or darker towards black (negative).
func clayShade(_ color: Color, _ amount: Double) -> Color {
    color.mix(with: amount > 0 ? .white : .black, by: abs(amount))
}

/// A model that tilts under a horizontal drag and springs back with the quest's physics. Vertical drags
/// are left to the page, so it still scrolls over the model. The ground is projected; `above` gets a
/// function that places a point of the ground, raised `z` points, on screen.
struct ClayTiltStage<Ground: View, Above: View>: View {
    let size: CGSize
    /// The model's centre: what it turns about.
    let pivot: CGPoint
    /// Where the model's shadow falls on the card, if it has one.
    let shadow: CGRect?
    let ground: () -> Ground
    let above: (_ place: @escaping (CGPoint, CGFloat) -> CGPoint) -> Above

    init(
        size: CGSize,
        pivot: CGPoint,
        shadow: CGRect? = nil,
        @ViewBuilder ground: @escaping () -> Ground,
        @ViewBuilder above: @escaping (_ place: @escaping (CGPoint, CGFloat) -> CGPoint) -> Above
    ) {
        self.size = size
        self.pivot = pivot
        self.shadow = shadow
        self.ground = ground
        self.above = above
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = QuestMotion()
    /// Decided on the first movement: a sideways drag tilts, an up-and-down one scrolls.
    @State private var tilting: Bool?
    @GestureState private var touching = false

    var body: some View {
        let m = transform
        ZStack(alignment: .topLeading) {
            // The model's shadow on the card, sliding as it tilts.
            if let shadow {
                Ellipse()
                    .fill(Color(hex: 0x3B2A7A).opacity(0.22))
                    .frame(width: shadow.width, height: shadow.height)
                    .blur(radius: 14)
                    .scaleEffect(1 + abs(motion.rx) * 0.004)
                    .position(x: shadow.midX - motion.ry * 1.4, y: shadow.midY + motion.rx * 1.2)
                    .allowsHitTesting(false)
            }

            ground()
                .frame(width: size.width, height: size.height)
                .projectionEffect(ProjectionTransform(m))
                .allowsHitTesting(false)

            above { p, z in
                QuestMotion.project(m, p.x, p.y, z: z * size.width / 405)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .simultaneousGesture(tilt)
        .onChange(of: touching) { _, now in
            // Also catches a drag the page took over (it ends without onEnded).
            if !now { letGo() }
        }
        .onAppear { motion.start(ride: 0, reduced: reduced) }
        .onDisappear { motion.stop() }
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if visible { motion.start(ride: 0, reduced: reduced) } else { motion.stop() }
        }
    }

    /// The quest's transform, for a model that isn't square: a 760pt perspective scaled to its width,
    /// about its centre.
    private var transform: CATransform3D {
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / (760 * size.width / 405)
        var m = CATransform3DMakeTranslation(-pivot.x, -pivot.y, 0)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(motion.rx * .pi / 180, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(motion.ry * .pi / 180, 0, 1, 0))
        m = CATransform3DConcat(m, perspective)
        return CATransform3DConcat(m, CATransform3DMakeTranslation(pivot.x, pivot.y, 0))
    }

    private var tilt: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if tilting == nil {
                    tilting = abs(value.translation.width) > abs(value.translation.height)
                    if tilting == true { motion.grab() }
                }
                if tilting == true { motion.drag(value.translation) }
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        defer { tilting = nil }
        guard tilting == true else { return }
        if motion.release() { BoardSound.play(.questKnock) }
    }
}

/// The slab the map is modelled on: a rounded clay block in lavender with a layered edge, a soft light on
/// top and a little grain.
struct ClaySlab {
    static let top = (Color(hex: 0xF5F2FD), Color(hex: 0xE4DCF7))
    static let edge = (Color(hex: 0xC9BDEE), Color(hex: 0x9F8DDA))

    static func draw(_ context: inout GraphicsContext, face: CGRect, radius: CGFloat, thickness: CGFloat) {
        let side = Path(roundedRect: face.offsetBy(dx: 0, dy: thickness), cornerRadius: radius, style: .continuous)
        context.fill(side, with: .linearGradient(Gradient(colors: [edge.0, edge.1]), startPoint: CGPoint(x: 0, y: face.midY), endPoint: CGPoint(x: 0, y: face.maxY + thickness)))
        for i in 1...2 {
            let line = Path(roundedRect: face.offsetBy(dx: 0, dy: CGFloat(i) * thickness / 3), cornerRadius: radius, style: .continuous)
            context.stroke(line, with: .color(Color(hex: 0x6C58B8).opacity(0.16)), lineWidth: 1.5)
        }
        let top = Path(roundedRect: face, cornerRadius: radius, style: .continuous)
        context.fill(top, with: .linearGradient(Gradient(colors: [Self.top.0, Self.top.1]), startPoint: CGPoint(x: face.minX, y: face.minY), endPoint: CGPoint(x: face.maxX, y: face.maxY)))
        context.fill(top, with: .radialGradient(Gradient(colors: [.white.opacity(0.6), .white.opacity(0)]), center: CGPoint(x: face.minX + face.width * 0.22, y: face.minY), startRadius: 0, endRadius: face.width * 0.75))
        // A little grain, always in the same places.
        for i in 0..<110 {
            let a = Double(i)
            let x = face.minX + 14 + CGFloat((sin(a * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude) * (face.width - 28)
            let y = face.minY + 12 + CGFloat((sin(a * 78.233) * 12345.6789).truncatingRemainder(dividingBy: 1).magnitude) * (face.height - 24)
            let r: CGFloat = i % 3 == 0 ? 1.4 : 0.9
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(hex: 0x5A4A9A).opacity(0.05)))
        }
        // The lip, where the light catches the top edge.
        context.stroke(top, with: .color(.white.opacity(0.7)), lineWidth: 2)
    }

    /// A clay rod between two points: a soft shadow on the slab, a darker underside, the rod, a highlight.
    static func rod(_ context: inout GraphicsContext, from a: CGPoint, to b: CGPoint, color: Color, width w: CGFloat) {
        let path = Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
        let round = StrokeStyle(lineWidth: w, lineCap: .round)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            layer.stroke(path.offsetBy(dx: 0, dy: w * 0.6), with: .color(.black.opacity(0.16)), style: round)
        }
        context.stroke(path.offsetBy(dx: 0, dy: w * 0.26), with: .color(clayShade(color, -0.3)), style: round)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: w * 0.9, lineCap: .round))
        context.stroke(path.offsetBy(dx: 0, dy: -w * 0.18), with: .color(.white.opacity(0.42)), style: StrokeStyle(lineWidth: w * 0.26, lineCap: .round))
    }

    /// No connection: a row of little clay beads instead of a rod.
    static func beads(_ context: inout GraphicsContext, from a: CGPoint, to b: CGPoint, color: Color) {
        let length = hypot(b.x - a.x, b.y - a.y)
        let n = max(2, Int(length / 13))
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            let c = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            context.fill(Path(ellipseIn: CGRect(x: c.x - 2.6, y: c.y - 1.6, width: 5.2, height: 5.2)), with: .color(clayShade(color, -0.25)))
            context.fill(Path(ellipseIn: CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)), with: .color(color))
            context.fill(Path(ellipseIn: CGRect(x: c.x - 1.4, y: c.y - 2, width: 1.8, height: 1.8)), with: .color(.white.opacity(0.6)))
        }
    }

    /// A soft contact shadow where something stands on the slab.
    static func contact(_ context: inout GraphicsContext, at c: CGPoint, width: CGFloat, opacity: Double = 0.18) {
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: width * 0.08))
            layer.fill(Path(ellipseIn: CGRect(x: c.x - width / 2, y: c.y - width * 0.16 + width * 0.12, width: width, height: width * 0.32)), with: .color(.black.opacity(opacity)))
        }
    }
}

/// A clay puck: a coloured top with a soft light, its darker side showing underneath.
struct ClayPuck: View {
    let color: Color
    let size: CGFloat
    var depth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .fill(clayShade(color, -0.32))
                .offset(y: depth)
            Circle()
                .fill(color)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.5), .white.opacity(0)], center: UnitPoint(x: 0.3, y: 0.22), startRadius: 0, endRadius: size * 0.62))
            Circle()
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0), .black.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - A card on the quest's plane

extension EnvironmentValues {
    /// True on a quest-plane card: a 3D control on it (the punch grill) lies flat on the card and turns with
    /// it, instead of leaning on its own. Set once, not every frame, so the card keeps its full frame rate.
    @Entry var onQuestPlane: Bool = false
}

/// A card made into a model on the quest's plane (Construct Design's "dash" tilt, `QuestMotion`; leave the
/// physics): a thick clay block (the card on top, its side showing `depth` below in `side`, with the quest
/// base's layered lines and a lit lip), a soft shadow on the page that slides as it turns, and the quest's
/// tilt in a 760pt perspective (scaled to the card) about its centre. Drag sideways and it turns under the
/// finger (0.17° a point, up to ±16° and ±22°); let go and it springs back level and wobbles (stiffness 70,
/// damping 7) with the soft knock; left alone it sways a few degrees. Only a sideways drag tilts it: an
/// up-and-down one is left to the page, and taps reach what's on the card. Reduce Motion: it stays level.
struct QuestPlaneCard<Content: View>: View {
    var radius: CGFloat = 28
    var depth: CGFloat = 12
    var side: Color
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = QuestMotion()
    @State private var size: CGSize = .zero
    @State private var tilting: Bool?
    @GestureState private var touching = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let m = transform
        ZStack {
            // Its shadow on the page, sliding as it tilts.
            Ellipse()
                .fill(Color(hex: 0x1E2A44).opacity(0.22))
                .frame(width: size.width * 0.86, height: 34)
                .blur(radius: 14)
                .scaleEffect(1 + abs(motion.rx) * 0.004)
                .offset(x: -motion.ry * 1.4, y: size.height / 2 + depth + 4 + motion.rx * 1.2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ZStack {
                // The block's side, with the quest base's layered lines (none with no depth).
                if depth > 0 {
                ZStack {
                    shape
                        .fill(LinearGradient(colors: [clayShade(side, 0.1), clayShade(side, -0.3)], startPoint: .top, endPoint: .bottom))
                    ForEach(1...2, id: \.self) { i in
                        shape
                            .stroke(Color(hex: 0x6C58B8).opacity(0.22), lineWidth: 1.5)
                            .offset(y: -depth + depth * CGFloat(i) / 3)
                    }
                }
                .offset(y: depth)
                .accessibilityHidden(true)
                }
                content()
                    .environment(\.onQuestPlane, true)
                    .clipShape(shape)
                // The lip, where the light catches the top edge.
                shape
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
            .projectionEffect(ProjectionTransform(m))
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // Room for the block's side under the card.
        .padding(.bottom, depth)
        .simultaneousGesture(tilt)
        .onChange(of: touching) { _, now in
            // Also catches a drag the page took over (it ends without onEnded).
            if !now { letGo() }
        }
        .onAppear { motion.start(ride: 0, reduced: reduced) }
        .onDisappear { motion.stop() }
        .onScrollVisibilityChange(threshold: 0.05) { visible in
            if visible { motion.start(ride: 0, reduced: reduced) } else { motion.stop() }
        }
    }

    /// The quest's transform for a card: a 760pt perspective scaled to its width, about its centre.
    private var transform: CATransform3D {
        let w = max(1, size.width)
        let cx = size.width / 2
        let cy = size.height / 2
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / (760 * w / 405)
        var m = CATransform3DMakeTranslation(-cx, -cy, 0)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(motion.rx * .pi / 180, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(motion.ry * .pi / 180, 0, 1, 0))
        m = CATransform3DConcat(m, perspective)
        return CATransform3DConcat(m, CATransform3DMakeTranslation(cx, cy, 0))
    }

    private var tilt: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                if tilting == nil {
                    tilting = abs(value.translation.width) > abs(value.translation.height)
                    if tilting == true { motion.grab() }
                }
                if tilting == true { motion.drag(value.translation) }
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        defer { tilting = nil }
        guard tilting == true else { return }
        if motion.release() { BoardSound.play(.questKnock) }
    }
}
