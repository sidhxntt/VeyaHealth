import QuartzCore
import SwiftUI
import UIKit

// Construct Design · dash, ported to SwiftUI for the quest. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=dash

// MARK: - Motion

/// The model's tilt and the rider's place on the road, frame by frame. Drag tilts the model under the
/// finger (0.17° a point, up to ±16° and ±22°); let go and it springs back level with the speed you gave
/// it (stiffness 70, damping 7, so it wobbles). Left alone it sways a few degrees. The rider eases to its
/// next stop. Reduce Motion: the model stays level and the rider jumps.
@MainActor @Observable
final class QuestMotion {
    var rx = 0.0
    var ry = 0.0
    /// The rider's place, 0 (the podium, day 1) to 1 (the flag, the goal).
    var ride = 0.0
    /// Seconds since it started: clouds, rings, the rider's bob.
    var clock = 0.0

    @ObservationIgnored var target = 0.0
    @ObservationIgnored private var vx = 0.0
    @ObservationIgnored private var vy = 0.0
    @ObservationIgnored private var held = false
    @ObservationIgnored private var base = (rx: 0.0, ry: 0.0)
    @ObservationIgnored private var hot: CFTimeInterval = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var reduced = false
    private let ticker = FrameTicker()

    func start(ride p: Double, reduced: Bool) {
        self.reduced = reduced
        ride = p
        target = p
        last = CACurrentMediaTime()
        // Ten seconds in, so the clouds are already over the model.
        clock = 10
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    func go(to p: Double) {
        target = p
        if reduced { ride = p }
    }

    // The finger on the model.
    func grab() {
        held = true
        base = (rx, ry)
        vx = 0
        vy = 0
    }

    func drag(_ t: CGSize) {
        guard held, !reduced else { return }
        let x = min(16, max(-16, base.rx - Double(t.height) * 0.17))
        let y = min(22, max(-22, base.ry + Double(t.width) * 0.17))
        // What it keeps when you let go.
        vx = (x - rx) * 30
        vy = (y - ry) * 30
        rx = x
        ry = y
    }

    /// Lets go; true when it was tilted enough to knock.
    func release() -> Bool {
        held = false
        hot = CACurrentMediaTime()
        return abs(rx) + abs(ry) > 3
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = min(0.05, max(0, now - last))
        last = now
        clock += dt
        if abs(target - ride) > 0.0004 {
            ride += (target - ride) * min(1, dt * 3.2)
        } else if ride != target {
            ride = target
        }
        guard !held else { return }
        let idle = reduced || now - hot < 2.5 ? 0.0 : 1.0
        let tx = sin(clock * 0.55) * 1.5 * idle
        let ty = sin(clock * 0.4 + 1) * 3.4 * idle
        vx += (-(rx - tx) * 70 - vx * 7) * dt
        vy += (-(ry - ty) * 70 - vy * 7) * dt
        rx += vx * dt
        ry += vy * dt
    }

    /// The model's tilt as one 3D transform in a 760pt perspective (scaled to the stage), about its centre.
    func transform(size s: CGFloat) -> CATransform3D {
        let c = s / 2
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / (760 * s / 405)
        var m = CATransform3DMakeTranslation(-c, -c, 0)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(rx * .pi / 180, 1, 0, 0))
        m = CATransform3DConcat(m, CATransform3DMakeRotation(ry * .pi / 180, 0, 1, 0))
        m = CATransform3DConcat(m, perspective)
        return CATransform3DConcat(m, CATransform3DMakeTranslation(c, c, 0))
    }

    /// Where a point of the model (stage points), raised `z` points above it, lands on screen. The same
    /// transform as the ground, so what floats slides against the model as it tilts.
    static func project(_ m: CATransform3D, _ x: CGFloat, _ y: CGFloat, z: CGFloat = 0) -> CGPoint {
        let px = x * m.m11 + y * m.m21 + z * m.m31 + m.m41
        let py = x * m.m12 + y * m.m22 + z * m.m32 + m.m42
        let w = x * m.m14 + y * m.m24 + z * m.m34 + m.m44
        return CGPoint(x: px / w, y: py / w)
    }
}

// MARK: - The road

/// The trail from the start (the podium) to the end (the flag), in the model's 1000-unit space,
/// plus a dense polyline to find a point by its share of the length.
struct QuestRoad: Sendable {
    /// Whether the model is the picture (`QuestBlock` in the asset catalogue) or the drawn one.
    static let usesPicture: Bool = UIImage(named: "QuestBlock") != nil

    /// The trail traced from the picture along the middle of the stone path: measured across the path at
    /// every few points (the midpoint between its two edges), with no smoothing that would pull the line
    /// to the inside of the bends. From the centre of the podium (day 1), round the S, to the flag's base
    /// (the goal).
    static let picturePoints: [CGPoint] = Self.traced.map { CGPoint(x: $0.0, y: $0.1) }
    private static let traced: [(CGFloat, CGFloat)] = [
        (657, 601), (637, 621), (612, 636), (581, 645), (568, 648), (554, 651), (540, 653), (526, 653), (512, 653),
        (498, 652), (484, 650), (470, 648), (457, 644), (444, 639), (431, 633), (420, 624), (411, 613), (404, 601),
        (402, 588), (404, 574), (411, 562), (420, 551), (430, 542), (442, 534), (454, 527), (467, 521), (479, 515),
        (492, 509), (505, 503), (517, 496), (529, 489), (541, 481), (551, 472), (560, 461), (566, 448), (567, 434),
        (561, 422), (552, 411), (541, 402), (529, 395), (516, 389), (503, 385), (489, 382), (475, 380), (461, 379),
        (447, 379), (433, 379), (419, 380), (405, 380), (377, 377), (360, 371), (341, 363), (323, 355), (307, 349),
    ]

    /// The drawn model's trail, podium to flag.
    static let drawnPoints: [CGPoint] = Array([
        (262, 296), (312, 308), (384, 320), (456, 332), (522, 352), (574, 388), (596, 432), (584, 482), (544, 526),
        (482, 570), (424, 612), (384, 658), (370, 708), (386, 756), (432, 796), (502, 822), (582, 836), (658, 838), (712, 824), (736, 800),
    ].map { CGPoint(x: $0.0, y: $0.1) }.reversed())

    static var points: [CGPoint] { usesPicture ? picturePoints : drawnPoints }

    /// The picture's blank flag, so it can wear the challenge's colour.
    static let flagCloth: [CGPoint] = [(318, 212), (347, 201), (378, 180), (381, 224), (352, 240), (318, 263)].map { CGPoint(x: $0.0, y: $0.1) }

    static let shared = QuestRoad()

    let dense: [CGPoint]
    let lengths: [CGFloat]

    private init() {
        let pts = Self.points
        var dense = [pts[0]]
        for i in 0..<(pts.count - 1) {
            let a = pts[max(i - 1, 0)], b = pts[i], c = pts[i + 1], e = pts[min(i + 2, pts.count - 1)]
            let c1 = CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6)
            let c2 = CGPoint(x: c.x - (e.x - b.x) / 6, y: c.y - (e.y - b.y) / 6)
            for k in 1...14 {
                let u = CGFloat(k) / 14, v = 1 - u
                dense.append(CGPoint(
                    x: v * v * v * b.x + 3 * v * v * u * c1.x + 3 * v * u * u * c2.x + u * u * u * c.x,
                    y: v * v * v * b.y + 3 * v * v * u * c1.y + 3 * v * u * u * c2.y + u * u * u * c.y
                ))
            }
        }
        var lengths: [CGFloat] = [0]
        for i in 1..<dense.count {
            lengths.append(lengths[i - 1] + hypot(dense[i].x - dense[i - 1].x, dense[i].y - dense[i - 1].y))
        }
        self.dense = dense
        self.lengths = lengths
    }

    func point(_ p: Double) -> CGPoint {
        let total = lengths.last ?? 1
        let l = CGFloat(min(1, max(0, p))) * total
        var i = 1
        while i < lengths.count - 1 && lengths[i] < l { i += 1 }
        let k = (l - lengths[i - 1]) / max(0.0001, lengths[i] - lengths[i - 1])
        let a = dense[i - 1], b = dense[i]
        return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    /// The way the road runs at p, as a unit vector.
    func heading(_ p: Double) -> CGVector {
        let a = point(p - 0.01), b = point(p + 0.01)
        let d = max(0.0001, hypot(b.x - a.x, b.y - a.y))
        return CGVector(dx: (b.x - a.x) / d, dy: (b.y - a.y) / d)
    }
}

// MARK: - The stage

/// What the model shows: the rider's tag (and, for a moment, the answer it was sent).
struct QuestScene {
    let accent: Color
    let tag: String
    let flag: String?
}

/// The quest as a little clay model floating on the sky: the trail runs from the podium (day 1) to the flag
/// (the last day), the part you've covered drawn in the challenge's colour, and you riding it. No pins and
/// no day dots: however long the challenge, it's one line of progress. Drag it and it tilts with real
/// depth: the rider and the clouds float above the ground and slide against it.
struct QuestStage: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let motion: QuestMotion
    let scene: QuestScene
    let size: CGFloat
    let hops: Int

    init(motion: QuestMotion, scene: QuestScene, size: CGFloat, hops: Int) {
        self.motion = motion
        self.scene = scene
        self.size = size
        self.hops = hops
    }

    @Environment(\.accessibilityReduceMotion) private var reduced

    private var k: CGFloat { size / 1000 }
    /// Points above the ground, in stage points.
    private func z(_ pt: CGFloat) -> CGFloat { pt * size / 405 }

    var body: some View {
        let m = motion.transform(size: size)
        ZStack(alignment: .topLeading) {
            // The model's shadow on the sky, sliding as it tilts.
            Ellipse()
                .fill(Color(hex: 0x1C3C68).opacity(0.5))
                .frame(width: size * 0.78, height: size * 0.2)
                .blur(radius: 22)
                .scaleEffect(1 + abs(motion.rx) * 0.004)
                .offset(x: size * 0.13 - motion.ry * 1.8, y: size * 0.81 + motion.rx * 1.6)

            ground
                .frame(width: size, height: size)
                .projectionEffect(ProjectionTransform(m))
                .contentShape(Rectangle())
                .gesture(tilt)

            // What floats above the ground, projected with the same transform.
            rider(m)

            clouds(m)
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .contain)
    }

    // MARK: Ground

    private var ground: some View {
        let road = QuestRoad.shared
        let pts = QuestRoad.points.map { CGPoint(x: $0.x * k, y: $0.y * k) }
        let phase = (motion.clock / 2.2).truncatingRemainder(dividingBy: 1)
        return ZStack(alignment: .topLeading) {
            QuestModel(accent: scene.accent)
            if QuestRoad.usesPicture {
                // The picture's blank flag, dyed the challenge's colour (its shading shows through).
                Path { path in path.addLines(QuestRoad.flagCloth.map { CGPoint(x: $0.x * k, y: $0.y * k) }) }
                    .fill(scene.accent)
                    .blendMode(.multiply)
                    .mask { Image("QuestBlock").resizable() }
            }
            cloudShadows
                .mask { QuestModel.shadowMask(k: k) }

            // The progress, and only the progress: the trail you've covered, in the challenge's colour.
            SmoothPath(points: pts)
                .trim(from: 0, to: motion.ride)
                .stroke(scene.accent, style: StrokeStyle(lineWidth: 11 * k, lineCap: .round, lineJoin: .round))

            // A ring pulses at the flag, the goal.
            let goal = road.point(1)
            Circle()
                .stroke(scene.accent, lineWidth: 5 * k)
                .frame(width: 32 * k, height: 32 * k)
                .scaleEffect(reduced ? 1 : 0.4 + 1.8 * phase)
                .opacity(reduced ? 0.6 : 1 - phase)
                .position(x: goal.x * k, y: goal.y * k)
        }
        .accessibilityHidden(true)
    }

    /// Soft shadows the clouds drop on the model as they drift over.
    private var cloudShadows: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.cloudSpecs.indices, id: \.self) { i in
                let c = Self.cloudSpecs[i]
                Ellipse()
                    .fill(Color(hex: 0x14283C).opacity(0.3))
                    .frame(width: size * c.width * 1.1, height: size * c.width * 0.48)
                    .blur(radius: 9)
                    .offset(x: cloudX(c), y: size * c.shadowTop)
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }

    // MARK: Floating

    /// You: an accent puck with a white ring, hovering over its shadow and bobbing, its tag above.
    private func rider(_ m: CATransform3D) -> some View {
        let u = QuestRoad.shared.point(motion.ride)
        let foot = QuestMotion.project(m, u.x * k, u.y * k)
        let at = QuestMotion.project(m, u.x * k, u.y * k, z: z(34))
        let bob = reduced ? 0 : (1 - cos(motion.clock * 2 * .pi / 1.5)) / 2
        return ZStack {
            Ellipse()
                .fill((photoTheme?.cream ?? Theme.ink).opacity(0.42 * (1 - 0.3 * bob)))
                .frame(width: 22 * (1 - 0.18 * bob), height: 9)
                .blur(radius: 2.5)
                .position(foot)
            VStack(spacing: 5) {
                Text(scene.flag ?? scene.tag)
                    .font(scene.flag == nil ? Typography.caption : Typography.subtext)
                    .foregroundStyle(scene.flag == nil ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, scene.flag == nil ? 10 : 13)
                    .padding(.vertical, scene.flag == nil ? 4 : 7)
                    .background(scene.flag == nil ? (photoTheme?.cream ?? Theme.ink) : .white, in: Capsule())
                    .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.4), radius: 5, y: 6)
                    .id(scene.flag ?? scene.tag)
                    .transition(reduced ? .identity : .scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
                Image(systemName: "figure.walk")
                    .font(Typography.subtext)
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(scene.accent))
                    .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom)))
                    .padding(3)
                    .background(Circle().fill(.white))
                    .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.5), radius: 6, y: 8)
            }
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.5), value: scene.flag ?? scene.tag)
            .frame(width: 160, height: 100, alignment: .bottom)
            .offset(y: -5 * bob)
            .keyframeAnimator(initialValue: 0.0, trigger: hops) { content, y in
                content.offset(y: reduced ? 0 : y)
            } keyframes: { _ in
                // Three hops when a day is logged.
                KeyframeTrack {
                    CubicKeyframe(-16, duration: 0.2)
                    CubicKeyframe(0, duration: 0.3)
                    CubicKeyframe(-16, duration: 0.2)
                    CubicKeyframe(0, duration: 0.3)
                    CubicKeyframe(-16, duration: 0.2)
                    CubicKeyframe(0, duration: 0.3)
                }
            }
            .position(x: at.x, y: at.y - 60)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Clouds

    private struct CloudSpec {
        let top: CGFloat
        let width: CGFloat
        let period: Double
        let delay: Double
        let shadowTop: CGFloat
    }

    private static let cloudSpecs: [CloudSpec] = [
        CloudSpec(top: 0.05, width: 0.27, period: 64, delay: 22, shadowTop: 0.26),
        CloudSpec(top: 0.47, width: 0.19, period: 88, delay: 60, shadowTop: 0.66),
    ]

    /// From a third of the model off its left edge, across and beyond the right, slowly.
    private func cloudX(_ c: CloudSpec) -> CGFloat {
        let t = reduced ? 0.45 : ((motion.clock + c.delay) / c.period).truncatingRemainder(dividingBy: 1)
        return -0.32 * size + CGFloat(t) * 620 * size / 405
    }

    private func clouds(_ m: CATransform3D) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.cloudSpecs.indices, id: \.self) { i in
                let c = Self.cloudSpecs[i]
                let w = size * c.width
                let at = QuestMotion.project(m, cloudX(c) + w / 2, size * c.top + w * 0.26, z: z(90))
                CloudShape()
                    .fill(LinearGradient(stops: [.init(color: .white, location: 0.35), .init(color: Color(hex: 0xD6E4F2), location: 1)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w, height: w * 64 / 124)
                    .shadow(color: Color(hex: 0x285082).opacity(0.18), radius: 5, y: 6)
                    .position(at)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // MARK: Tilt

    private var tilt: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if value.translation == .zero { motion.grab() }
                motion.drag(value.translation)
            }
            .onEnded { _ in
                if motion.release() { BoardSound.play(.questKnock) }
            }
    }
}

// MARK: - The model

/// The model itself. A picture named "QuestBlock" in the asset catalogue (square, transparent, the trail
/// running from (262, 296) to (736, 800) of 1000) replaces the drawn one; until then it's drawn: a rounded
/// clay base with an earthy edge, grass on top, the stone trail, trees, a pond, two little houses, the start
/// flag (the goal) in the challenge's colour and the podium the trail starts from.
struct QuestModel: View {
    let accent: Color

    static var hasPicture: Bool { QuestRoad.usesPicture }

    /// Where cloud shadows may fall: the picture's own shape, or the drawn model's grass.
    @ViewBuilder
    static func shadowMask(k: CGFloat) -> some View {
        if hasPicture {
            Image("QuestBlock").resizable()
        } else {
            topFace(k: k)
        }
    }

    static func topFace(k: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 130 * k, style: .continuous)
            .frame(width: 840 * k, height: 730 * k)
            .offset(x: 80 * k, y: 150 * k)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var body: some View {
        if Self.hasPicture {
            Image("QuestBlock").resizable()
        } else {
            Canvas { context, canvas in
                let k = canvas.width / 1000
                func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * k, y: y * k, width: w * k, height: h * k) }
                let face = rect(80, 150, 840, 730)
                let radius = 130 * k

                // The base's earthy edge, then the grass on top.
                let edge = Path(roundedRect: face.offsetBy(dx: 0, dy: 58 * k), cornerRadius: radius, style: .continuous)
                context.fill(edge, with: .linearGradient(Gradient(colors: [Color(hex: 0xB7835C), Color(hex: 0x8A5838)]), startPoint: CGPoint(x: 0, y: face.midY), endPoint: CGPoint(x: 0, y: face.maxY + 58 * k)))
                for i in 1...3 {
                    let line = Path(roundedRect: face.offsetBy(dx: 0, dy: CGFloat(i) * 15 * k), cornerRadius: radius, style: .continuous)
                    context.stroke(line, with: .color(Color(hex: 0x6E4329).opacity(0.18)), lineWidth: 2 * k)
                }
                let top = Path(roundedRect: face, cornerRadius: radius, style: .continuous)
                context.fill(top, with: .linearGradient(Gradient(colors: [Color(hex: 0xB4DC93), Color(hex: 0x86BF6C)]), startPoint: CGPoint(x: face.minX, y: face.minY), endPoint: CGPoint(x: face.maxX, y: face.maxY)))
                context.fill(top, with: .radialGradient(Gradient(colors: [.white.opacity(0.28), .white.opacity(0)]), center: CGPoint(x: face.minX + face.width * 0.2, y: face.minY), startRadius: 0, endRadius: face.width * 0.7))
                context.stroke(top, with: .color(.white.opacity(0.35)), lineWidth: 3 * k)

                // The pond.
                let pond = Path(ellipseIn: rect(718, 470, 170, 100))
                context.fill(Path(ellipseIn: rect(710, 462, 186, 116)), with: .color(Color(hex: 0xE8F1D6)))
                context.fill(pond, with: .linearGradient(Gradient(colors: [Color(hex: 0x8ED0EE), Color(hex: 0x5EA9D6)]), startPoint: CGPoint(x: 0, y: 470 * k), endPoint: CGPoint(x: 0, y: 570 * k)))
                context.fill(Path(ellipseIn: rect(750, 488, 60, 14)), with: .color(.white.opacity(0.5)))

                // The trail's stone bed.
                let pts = QuestRoad.points.map { CGPoint(x: $0.x * k, y: $0.y * k) }
                let trail = SmoothPath(points: pts).path(in: .zero)
                context.stroke(trail, with: .color(Color(hex: 0xCDBC9E)), style: StrokeStyle(lineWidth: 74 * k, lineCap: .round, lineJoin: .round))
                context.stroke(trail, with: .color(Color(hex: 0xEFE5D2)), style: StrokeStyle(lineWidth: 62 * k, lineCap: .round, lineJoin: .round))

                // Two little houses.
                let houses: [(CGFloat, CGFloat, Color)] = [(150, 470, Color(hex: 0xE2694A)), (790, 200, Color(hex: 0x3E9C9A))]
                for (x, y, roof) in houses {
                    context.fill(Path(ellipseIn: rect(x - 6, y + 52, 104, 26)), with: .color(.black.opacity(0.14)))
                    context.fill(Path(rect(x, y + 20, 92, 46)), with: .color(Color(hex: 0xF4EBDB)))
                    context.fill(Path(rect(x + 38, y + 38, 16, 28)), with: .color(Color(hex: 0x6C4A33)))
                    var r = Path()
                    r.move(to: CGPoint(x: (x - 10) * k, y: (y + 24) * k))
                    r.addLine(to: CGPoint(x: (x + 46) * k, y: (y - 14) * k))
                    r.addLine(to: CGPoint(x: (x + 102) * k, y: (y + 24) * k))
                    r.closeSubpath()
                    context.fill(r, with: .color(roof))
                }

                // Trees: a soft shadow, a trunk, a round clay canopy with a highlight.
                let trees: [(CGFloat, CGFloat, CGFloat)] = [
                    (170, 250, 40), (300, 210, 30), (470, 225, 36), (660, 250, 40), (880, 330, 30), (150, 640, 42),
                    (250, 790, 34), (310, 520, 32), (560, 700, 36), (690, 640, 30), (880, 690, 40), (840, 820, 28),
                ]
                for (x, y, r) in trees {
                    context.fill(Path(ellipseIn: rect(x - r * 0.7, y + r * 0.6, r * 2, r * 0.8)), with: .color(.black.opacity(0.16)))
                    context.fill(Path(rect(x - 5, y, 10, r * 0.9)), with: .color(Color(hex: 0x7A5136)))
                    context.fill(Path(ellipseIn: rect(x - r, y - r * 1.4, r * 2, r * 2)), with: .color(Color(hex: 0x3F8C4E)))
                    context.fill(Path(ellipseIn: rect(x - r * 0.55, y - r * 1.25, r * 0.9, r * 0.9)), with: .color(Color(hex: 0x61AE63)))
                }

                // The flag at the end, in the challenge's colour.
                let start = QuestRoad.points[QuestRoad.points.count - 1]
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: (start.x - 40) * k, y: (start.y + 10) * k))
                    p.addLine(to: CGPoint(x: (start.x - 40) * k, y: (start.y - 90) * k))
                }, with: .color(Color(hex: 0x5B4636)), lineWidth: 6 * k)
                var flag = Path()
                flag.move(to: CGPoint(x: (start.x - 37) * k, y: (start.y - 90) * k))
                flag.addLine(to: CGPoint(x: (start.x + 22) * k, y: (start.y - 72) * k))
                flag.addLine(to: CGPoint(x: (start.x - 37) * k, y: (start.y - 54) * k))
                flag.closeSubpath()
                context.fill(flag, with: .color(accent))

                // The podium the trail starts from.
                let end = QuestRoad.points[0]
                context.fill(Path(ellipseIn: rect(end.x - 56, end.y - 34, 112, 44)), with: .color(Color(hex: 0xC9B48C)))
                context.fill(Path(ellipseIn: rect(end.x - 56, end.y - 44, 112, 44)), with: .color(Color(hex: 0xF4EBDB)))
            }
        }
    }
}

/// A clay cloud, drawn in a 124 × 64 box.
private struct CloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 124, sy = rect.height / 64
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(30, 58))
        path.addCurve(to: p(26.5, 22.4), control1: p(20, 58), control2: p(12, 50))
        path.addCurve(to: p(76, 14.5), control1: p(34, 8), control2: p(58, 0))
        path.addCurve(to: p(104, 34), control1: p(88, 6), control2: p(104, 18))
        path.addCurve(to: p(101, 58.5), control1: p(118, 38), control2: p(116, 56))
        path.closeSubpath()
        return path
    }
}
