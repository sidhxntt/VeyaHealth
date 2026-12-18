import SwiftUI

// Construct Design · blur-contexts, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=blur-contexts
//
// A panel of warm paper with places on it as soft lights behind frosted glass, each sized by how much it
// holds, drifting, merging where they meet. Press one: it comes to the middle and says its figures, and the
// others step back; press it again to open it (Veya: the design lets it go here; see DESIGN.md › My Health).
// Left alone, one light swells now and then. Reduce Motion: nothing drifts, a held light changes place at
// once, nothing plays by itself.

struct BlurContexts: View {
    struct Item: Identifiable {
        let name: String
        let color: Color
        /// Relative: the biggest gets the biggest light (diameters go by the square root, so areas compare).
        let size: Double
        /// The line shown under the name while it's held.
        var note: String? = nil
        /// A small line chart shown over the figures while it's held (History's score, the last two weeks).
        var chart: [Double]? = nil
        var id: String { name }
    }

    var items: [Item]
    var height: CGFloat = 300
    /// The panel's colour; nil: no panel, no grain and no edge, only the lights (My Health, 5 Dec).
    var paper: Color? = Color(hex: 0xEFE7D8)
    var radius: CGFloat = 28
    /// How soft the cores are, in points.
    var blur: CGFloat = 12
    /// How fast they wander; 0 = still.
    var drift: Double = 1
    var selfPlay = true
    var sound = true
    var onPick: (String?) -> Void = { _ in }
    /// A press on the held light: open it. Nil keeps the design's own behaviour (it lets go).
    var onOpen: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.photoTheme) private var photoTheme
    @State private var held: Int?
    @State private var over: Int?
    @State private var live = false
    @State private var busy = false
    @State private var busyTask: Task<Void, Never>?
    @State private var motion = BlurContextsMotion()

    /// Where the lights rest, as shares of the field (up to seven; more wrap round).
    private static let spots: [CGPoint] = [
        CGPoint(x: 0.66, y: 0.34), CGPoint(x: 0.27, y: 0.36), CGPoint(x: 0.5, y: 0.7), CGPoint(x: 0.2, y: 0.76),
        CGPoint(x: 0.81, y: 0.72), CGPoint(x: 0.45, y: 0.2), CGPoint(x: 0.9, y: 0.3),
    ]
    /// The words: rgba(23, 22, 20, .88).
    private static let ink = Color(red: 23 / 255, green: 22 / 255, blue: 20 / 255)
    /// Without the paper the words sit on the photograph: its light (white off a photograph).
    private var words: Color { paper == nil ? (photoTheme?.cream ?? .white) : Self.ink.opacity(0.88) }

    var body: some View {
        GeometryReader { geo in
            let size = CGSize(width: geo.size.width, height: height)
            let lights = Self.lights(items, in: size)
            TimelineView(.animation(paused: calm || !live)) { timeline in
                let poses = motion.step(
                    lights: lights,
                    time: timeline.date.timeIntervalSinceReferenceDate,
                    held: held,
                    over: over,
                    size: size,
                    drift: drift,
                    snap: calm || !live,
                    calm: calm
                )
                ZStack(alignment: .topLeading) {
                    // A tap anywhere off the lights lets the held one go, back to its name (5 Dec).
                    // But a second tap where the held light was before it came to the middle is the "tap again to open"
                    // it asks for, not a tap off it (18 Dec: the same spot twice closed it instead of opening it).
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { tap in
                            guard let held else { return }
                            if onOpen != nil, lights.indices.contains(held) {
                                let home = lights[held]
                                if hypot(Double(tap.location.x) - home.x, Double(tap.location.y) - home.y) <= max(44, home.d / 2) {
                                    press(held)
                                    return
                                }
                            }
                            press(held, letGoOnly: true)
                        })
                        .accessibilityHidden(true)
                    ForEach(Array(lights.enumerated()), id: \.element.item.id) { i, light in
                        let pose = poses.indices.contains(i) ? poses[i] : BlurContextsMotion.Pose(x: light.x, y: light.y, s: 1, o: 1)
                        lightView(light, index: i, scale: pose.s)
                            .opacity(pose.o)
                            .position(x: pose.x, y: pose.y)
                            .zIndex(held == i ? 2 : 0)
                    }
                    // The paper's grain, over the lights.
                    if paper != nil {
                        BlurContextsGrain()
                            .opacity(0.2)
                            .blendMode(.multiply)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .zIndex(3)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .background(paper ?? .clear)
            .clipShape(RoundedRectangle(cornerRadius: paper == nil ? 0 : radius, style: .continuous).inset(by: paper == nil ? -400 : 0))
            .compositingGroup()
        }
        .frame(height: height)
        .onAppear { live = true }
        .onDisappear { live = false }
        .onScrollVisibilityChange(threshold: 0.01) { live = $0 }
        .task(id: PlayKey(selfPlay: selfPlay, live: live, busy: busy, held: held, count: items.count, calm: calm)) {
            await play()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { if let held { press(held, letGoOnly: true) } }
        .onDisappear {
            busyTask?.cancel()
            held = nil
        }
    }

    // MARK: A light

    private func lightView(_ light: BlurContextsMotion.Light, index i: Int, scale: Double) -> some View {
        let d = light.d
        let glow = d * 1.76 // inset −38%
        let core = d * 0.96 // inset 2%
        let tone = light.item.color
        let isHeld = held == i
        return Button { press(i) } label: {
            ZStack {
                // Only the light grows and shrinks; its words stay one size on every light (5 Dec).
                ZStack {
                // CSS's radial-gradient(circle, …) runs to the farthest corner: half the box's diagonal.
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: tone.opacity(0.6), location: 0),
                        .init(color: tone.opacity(0.32), location: 0.34),
                        .init(color: tone.opacity(0), location: 0.68),
                    ], center: .center, startRadius: 0, endRadius: glow * 0.7071))
                    .frame(width: glow, height: glow)
                // The centre is the hottest point and the edge has no ring: the tone, then less and less of it.
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: tone, location: 0),
                        .init(color: tone, location: 0.16),
                        .init(color: tone.opacity(0.84), location: 0.32),
                        .init(color: tone.opacity(0.52), location: 0.49),
                        .init(color: tone.opacity(0.16), location: 0.63),
                        .init(color: tone.opacity(0), location: 0.74),
                    ], center: .center, startRadius: 0, endRadius: core * 0.7071))
                    .frame(width: core, height: core)
                    .blur(radius: blur)
                }
                .scaleEffect(scale)
                // The name, and in its place once the light is held, its figures (5 Dec: the figures no longer sit
                // over the name; the name fades out as they come in).
                ZStack {
                    Text(light.item.name)
                        .font(Typography.eyebrow)
                        .tracking(1.4)
                        .foregroundStyle(words)
                        .multilineTextAlignment(.center)
                        .frame(width: 170)
                        .opacity(isHeld && light.item.note != nil ? 0 : 1)
                        .animation(calm ? nil : .easeOut(duration: 0.2).delay(isHeld ? 0 : 0.15), value: isHeld)
                    if let note = light.item.note {
                        VStack(spacing: 6) {
                            if let chart = light.item.chart, chart.count > 1 {
                                Sparkline(values: chart, color: words)
                                    .frame(width: 56, height: 24)
                            }
                            Text(note)
                                .font(Typography.eyebrow)
                                .tracking(1)
                                .foregroundStyle(words)
                                .multilineTextAlignment(.center)
                                .fixedSize()
                        }
                        .opacity(isHeld ? 0.8 : 0)
                            .animation(calm ? nil : .easeOut(duration: 0.3).delay(isHeld ? 0.2 : 0), value: isHeld)
                            .offset(y: isHeld ? 0 : -7)
                            .animation(calm ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.4).delay(isHeld ? 0.2 : 0), value: isHeld)
                    }
                }
            }
            .frame(width: d * scale, height: d * scale)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(light.item.note.map { "\(light.item.name.capitalized), \($0.lowercased())" } ?? light.item.name.capitalized)
        .accessibilityAddTraits(isHeld ? .isSelected : [])
        .accessibilityHint(isHeld ? (onOpen == nil ? "Lets it go" : "Opens it") : "Brings it to the middle")
    }

    // MARK: Pressing

    private func press(_ i: Int, letGoOnly: Bool = false) {
        touched()
        let name = items.indices.contains(i) ? items[i].name : nil
        if held == i, !letGoOnly, let onOpen, let name {
            // Veya: the held light opens its place, and lets go behind it.
            if sound { BoardSound.blurTick(holding: true) }
            held = nil
            onPick(nil)
            onOpen(name)
            return
        }
        let next: Int? = held == i ? nil : i
        if sound { BoardSound.blurTick(holding: next != nil) }
        held = next
        onPick(next == nil ? nil : name)
    }

    private func touched() {
        busy = true
        busyTask?.cancel()
        busyTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { busy = false }
        }
    }

    // MARK: Self-play

    private struct PlayKey: Hashable {
        let selfPlay: Bool
        let live: Bool
        let busy: Bool
        let held: Int?
        let count: Int
        let calm: Bool
    }

    /// Left alone, one light swells, then the next.
    private func play() async {
        guard selfPlay, live, !busy, held == nil, !items.isEmpty, !calm else { return }
        var i = -1
        var on = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.5))
            if Task.isCancelled { break }
            on.toggle()
            if on { i = (i + 1) % items.count }
            over = on ? i : nil
        }
        // Put back only what the self-play swelled.
        if on, over == i { over = nil }
    }

    // MARK: Layout

    /// Diameters by the square root of the size (areas compare, not widths), fitted to the field.
    private static func lights(_ items: [Item], in size: CGSize) -> [BlurContextsMotion.Light] {
        let top = max(items.map(\.size).max() ?? 0, 0.001)
        let big: Double = min(size.width, size.height) * 0.5
        return items.enumerated().map { i, item in
            let spot = spots[i % spots.count]
            let share: Double = 0.5 + 0.5 * (max(item.size, 0) / top).squareRoot()
            let f: Double = (Double(i) * 1.7 + 0.4).rounded3
            let c: Double = (0.19 + Double((i * 37) % 9) * 0.011).rounded3
            return BlurContextsMotion.Light(
                item: item,
                d: (big * share).rounded(),
                x: (spot.x * size.width).rounded(),
                y: (spot.y * size.height).rounded(),
                f: f,
                c: c
            )
        }
    }
}

private extension Double {
    var rounded3: Double { (self * 1000).rounded() / 1000 }
}

/// Each light follows its target (rest, swollen, held in the middle, or stepped back) by a damped ease,
/// frame by frame. A plain class: the timeline redraws it, nothing observes it.
@MainActor
final class BlurContextsMotion {
    struct Light {
        let item: BlurContexts.Item
        let d: Double
        let x: Double
        let y: Double
        let f: Double
        let c: Double
    }

    struct Pose {
        var x: Double
        var y: Double
        var s: Double
        var o: Double
    }

    private var poses: [Pose] = []
    private var names: [String] = []
    private var last: Double?
    private var start: Double?

    func step(lights: [Light], time: Double, held h: Int?, over o: Int?, size: CGSize, drift: Double, snap: Bool, calm: Bool) -> [Pose] {
        let ids = lights.map(\.item.name)
        if ids != names || poses.count != lights.count {
            names = ids
            poses = lights.map { Pose(x: $0.x, y: $0.y, s: 1, o: 1) }
        }
        let begun = start ?? time
        start = begun
        let t: Double = snap ? 0 : time - begun
        let k: Double
        if snap {
            k = 1
            last = nil
        } else {
            let dt: Double = min(0.05, max(0, time - (last ?? time)))
            k = 1 - exp(-dt * 5.4)
            last = time
        }
        let w = Double(size.width)
        let hgt = Double(size.height)
        let mid = (x: w / 2, y: hgt / 2)
        let amp: Double = calm ? 0 : min(w, hgt) * 0.045
        for (i, l) in lights.enumerated() {
            var tx: Double = l.x + sin(t * l.c * drift + l.f) * amp + sin(t * l.c * 0.43 * drift + l.f * 2) * amp * 0.6
            var ty: Double = l.y + cos(t * l.c * 0.8 * drift + l.f) * amp * 0.8
            var ts: Double = 1 + (calm ? 0 : sin(t * l.c * 1.3 + l.f) * 0.035)
            var to: Double = 1
            if h == i {
                tx = mid.x
                ty = mid.y
                ts = min(1.6, (min(w, hgt) * 0.62) / l.d)
            } else if h != nil {
                let dx = tx - mid.x
                let dy = ty - mid.y
                let len = max(hypot(dx, dy), 1)
                tx += (dx / len) * 22
                ty += (dy / len) * 22
                ts = 0.8
                to = 0.32
            } else if o == i {
                ts = 1.2
            } else if o != nil {
                ts = 0.9
                to = 0.55
            }
            poses[i].x += (tx - poses[i].x) * k
            poses[i].y += (ty - poses[i].y) * k
            poses[i].s += (ts - poses[i].s) * k
            poses[i].o += (to - poses[i].o) * k
        }
        return poses
    }
}

/// The paper's grain: fractal-ish noise in a warm near-black at up to 50%, tiled (the design's feTurbulence,
/// baked once).
private struct BlurContextsGrain: View {
    private static let tile: Image? = {
        let n = 128
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        var seed: UInt64 = 7
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(UInt64(1) << 31)
        }
        for p in 0..<(n * n) {
            let a = next() * 0.5
            // Premultiplied: rgb(0.09, 0.085, 0.08) at alpha a.
            bytes[p * 4] = UInt8(min(255, 0.09 * a * 255))
            bytes[p * 4 + 1] = UInt8(min(255, 0.085 * a * 255))
            bytes[p * 4 + 2] = UInt8(min(255, 0.08 * a * 255))
            bytes[p * 4 + 3] = UInt8(min(255, a * 255))
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return Image(decorative: image, scale: 2)
    }()

    var body: some View {
        if let tile = Self.tile {
            Rectangle().fill(ImagePaint(image: tile, scale: 0.5))
        }
    }
}
