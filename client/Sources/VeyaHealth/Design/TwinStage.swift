import MetalKit
import SwiftUI

/// What the twin's stage shares with the SwiftUI around it: the part that's picked, and where its label goes.
@MainActor
@Observable
final class TwinMotion {
    /// The picked part's spot on the stage, in the stage's own points; nil with nothing picked.
    var pin: CGPoint?
    /// The size of the picked spot on screen, so the label clears it.
    var pinRadius: CGFloat = 0
}

/// The digital twin's figure: about 21,000 dots drawn with Metal (`Twin.metal`), the skin first and the organs and
/// joints over it. Drag sideways to turn it (an up-and-down drag is left to the page, as on the profile map), pinch
/// to zoom, tap a part to pick it. Left alone it turns slowly; picking a part turns it to face you and dims the rest.
/// Reduce Motion: no slow turn, no gathering, changes happen at once. See DESIGN.md › Digital twin.
struct TwinStage: UIViewRepresentable {
    let figure: Gender
    /// Each part's colour and strength (fainter with nothing connected), by `TwinPart.rawValue`.
    let colors: [Int: SIMD4<Float>]
    @Binding var picked: TwinPart?
    let motion: TwinMotion
    /// The parts a tap can pick (the ones on this figure).
    let parts: [TwinPart]
    /// How much of the stage's height the figure takes, and how far above the middle it stands (in half-heights):
    /// on a full screen it's smaller and higher, clear of what's laid over the bottom.
    var fill: Float = 0.84
    var lift: Float = 0.02

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> TwinRenderer { TwinRenderer() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.02, green: 0.024, blue: 0.04, alpha: 1)
        view.isOpaque = true
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let renderer = context.coordinator
        renderer.motion = motion
        renderer.still = reduceMotion
        renderer.parts = parts
        renderer.onPick = { picked = $0 }
        renderer.colors = colors
        renderer.fill = fill
        renderer.liftGoal = lift
        renderer.show(figure)
        renderer.pick(picked)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: TwinRenderer) {
        view.delegate = nil
    }
}

@MainActor
final class TwinRenderer: NSObject, UIGestureRecognizerDelegate {
    var motion: TwinMotion?
    var still = false
    var parts: [TwinPart] = []
    var onPick: (TwinPart?) -> Void = { _ in }
    var colors: [Int: SIMD4<Float>] = [:]
    var fill: Float = 0.84
    var liftGoal: Float = 0.02

    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var skinPipeline: MTLRenderPipelineState?
    private var partPipeline: MTLRenderPipelineState?
    private var uniforms: MTLBuffer?
    private var buffers: (positions: MTLBuffer, normals: MTLBuffer, parts: MTLBuffer, randoms: MTLBuffer)?
    private var cloud: TwinCloud?
    private var figure: Gender?

    private var picked: TwinPart?
    private var yaw: Float = 0.35
    private var yawGoal: Float?
    private var yawSpeed: Float = 0
    private let pitch: Float = 0.05
    private var zoom: Float = 1
    private var zoomGoal: Float = 1
    private var zoomAtPinch: Float = 1
    private var centerY: Float = 0
    private var centerGoal: Float = 0
    private var lift: Float = 0.02
    private var any: Float = 0
    private var auto: Float = 0
    private var weights = [Float](repeating: 0, count: 24)
    private var dragging = false
    private var lastTouch = CACurrentMediaTime()
    private var introStart = CACurrentMediaTime()
    private var start = CACurrentMediaTime()
    private var previous = CACurrentMediaTime()

    private static let floatsPerUniforms = 7 * 4 + 24 * 4 + 24 * 4

    func attach(to view: MTKView) {
        guard let device = view.device else { return }
        self.device = device
        queue = device.makeCommandQueue()
        uniforms = device.makeBuffer(length: Self.floatsPerUniforms * MemoryLayout<Float>.stride, options: .storageModeShared)
        if let library = device.makeDefaultLibrary(),
           let vertex = library.makeFunction(name: "twinVertex"), let fragment = library.makeFunction(name: "twinFragment") {
            func pipeline(adds: Bool) -> MTLRenderPipelineState? {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = vertex
                descriptor.fragmentFunction = fragment
                descriptor.inputPrimitiveTopology = .point
                let color = descriptor.colorAttachments[0]
                color?.pixelFormat = view.colorPixelFormat
                color?.isBlendingEnabled = true
                color?.sourceRGBBlendFactor = .sourceAlpha
                color?.sourceAlphaBlendFactor = .one
                // The skin's dots add up; the parts lie over it.
                color?.destinationRGBBlendFactor = adds ? .one : .oneMinusSourceAlpha
                color?.destinationAlphaBlendFactor = .one
                return try? device.makeRenderPipelineState(descriptor: descriptor)
            }
            skinPipeline = pipeline(adds: true)
            partPipeline = pipeline(adds: false)
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    /// Loads a figure's dots (once each) and starts them gathering.
    func show(_ figure: Gender) {
        guard figure != self.figure, let device, let cloud = TwinCloud.load(figure) else { return }
        guard let positions = device.makeBuffer(bytes: cloud.positions, length: cloud.positions.count * MemoryLayout<Float>.stride),
              let normals = device.makeBuffer(bytes: cloud.normals, length: cloud.normals.count * MemoryLayout<Float>.stride),
              let parts = device.makeBuffer(bytes: cloud.parts, length: cloud.parts.count),
              let randoms = device.makeBuffer(bytes: cloud.randoms, length: cloud.randoms.count) else { return }
        self.figure = figure
        self.cloud = cloud
        buffers = (positions, normals, parts, randoms)
        introStart = CACurrentMediaTime()
        lift = liftGoal
    }

    /// Picks a part (or none): the view centres on it and turns to a three-quarter front, the short way round.
    func pick(_ part: TwinPart?) {
        guard part != picked else { return }
        picked = part
        lastTouch = CACurrentMediaTime()
        if let part, let spot = cloud?.spots[part.rawValue]?.first {
            centerGoal = part == .body ? 0 : spot.center.y * 0.55
            zoomGoal = max(zoomGoal, part == .body ? 1 : 1.4)
            yawGoal = ((yaw - 0.3) / (2 * .pi)).rounded() * 2 * .pi + 0.3
        } else {
            centerGoal = 0
            zoomGoal = min(zoomGoal, 1)
            yawGoal = nil
        }
    }

    // MARK: Touches

    /// Only a sideways drag turns it: an up-and-down drag is the page's.
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        lastTouch = CACurrentMediaTime()
        switch pan.state {
        case .began:
            dragging = true
            yawGoal = nil
            yawSpeed = 0
        case .changed:
            let moved = Float(pan.translation(in: pan.view).x)
            pan.setTranslation(.zero, in: pan.view)
            yaw += moved * 0.0085
            yawSpeed = moved * 0.0085
        default:
            dragging = false
        }
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        lastTouch = CACurrentMediaTime()
        if pinch.state == .began { zoomAtPinch = zoomGoal }
        zoomGoal = max(0.8, min(3, zoomAtPinch * Float(pinch.scale)))
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let view = tap.view, let cloud else { return }
        lastTouch = CACurrentMediaTime()
        let point = tap.location(in: view)
        var best: TwinPart?
        var bestScore = Float.greatestFiniteMagnitude
        for part in parts where part != .body {
            for spot in cloud.spots[part.rawValue] ?? [] {
                let seen = project(spot.center, in: view.bounds.size)
                let reach = spot.radius * seen.scale * 0.75 + 14
                let distance = Float(hypot(seen.point.x - point.x, seen.point.y - point.y))
                // Where two overlap, the nearer one wins.
                let score = distance / reach - seen.depth * 0.5
                if distance < reach, score < bestScore { bestScore = score; best = part }
            }
        }
        onPick(best == picked ? nil : best)
    }

    // MARK: Drawing

    private var rotation: (c0: SIMD3<Float>, c1: SIMD3<Float>, c2: SIMD3<Float>) {
        let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        // Turned about the upright axis, then tipped a little towards the viewer.
        return (SIMD3(cy, sp * sy, -cp * sy), SIMD3(0, cp, sp), SIMD3(sy, -sp * cy, cp * cy))
    }

    /// The figure takes `fill` of the stage's height and stands `lift` above the middle.
    private func fit(in size: CGSize) -> (x: Float, y: Float, lift: Float) {
        guard let cloud, size.width > 0, size.height > 0 else { return (1, 1, 0) }
        let y = fill * 2 / cloud.height
        return (y * Float(size.height / size.width), y, lift)
    }

    /// The same projection the shader does, for the label and for taps: the point on the stage, how near it is,
    /// and how many points a metre takes there.
    private func project(_ position: SIMD3<Float>, in size: CGSize) -> (point: CGPoint, depth: Float, scale: Float) {
        let r = rotation, fit = self.fit(in: size)
        let p = SIMD3(position.x, position.y - centerY, position.z)
        let q = r.c0 * p.x + r.c1 * p.y + r.c2 * p.z
        let k = 4.6 / (4.6 - q.z) * zoom
        let x = (q.x * k * fit.x * 0.5 + 0.5) * Float(size.width)
        let y = (1 - ((q.y * k * fit.y + fit.lift) * 0.5 + 0.5)) * Float(size.height)
        return (CGPoint(x: CGFloat(x), y: CGFloat(y)), q.z, k * fit.y * 0.5 * Float(size.height))
    }

    private func step(now: CFTimeInterval) {
        let dt = Float(min(0.1, now - previous)), frames = dt * 60
        previous = now
        func ease(_ keep: Float) -> Float { still ? 1 : 1 - pow(keep, frames) }
        let idle = now - lastTouch > 2.6
        if still {
            if let yawGoal { yaw = yawGoal }
        } else {
            // The slow turn eases in and out, so it never starts with a jerk.
            auto += ((idle && picked == nil && !dragging ? 1 : 0) - auto) * ease(0.97)
            if !dragging {
                yaw += yawSpeed * frames
                yawSpeed *= pow(0.94, frames)
                yaw += 0.12 * dt * auto
                if let yawGoal { yaw += (yawGoal - yaw) * ease(0.93) }
            }
        }
        zoom += (zoomGoal - zoom) * ease(0.9)
        lift += (liftGoal - lift) * ease(0.9)
        centerY += (centerGoal - centerY) * ease(0.9)
        any += ((picked == nil ? 0 : 1) - any) * ease(0.88)
        for index in weights.indices { weights[index] += ((index == picked?.rawValue ? 1 : 0) - weights[index]) * ease(0.86) }
    }

    private func write(size: CGSize, scale: CGFloat, now: CFTimeInterval) {
        guard let uniforms, let cloud else { return }
        let r = rotation, fit = self.fit(in: size)
        let intro: Float = still ? 1 : Float(min(1, (now - introStart) / 1.7))
        let dot = Float(scale) * max(0.85, min(1.5, Float(size.height) / 760))
        var values = [Float](repeating: 0, count: Self.floatsPerUniforms)
        values.replaceSubrange(0..<12, with: [r.c0.x, r.c0.y, r.c0.z, 0, r.c1.x, r.c1.y, r.c1.z, 0, r.c2.x, r.c2.y, r.c2.z, 0])
        values.replaceSubrange(12..<16, with: [0, centerY, 0, 0])
        values.replaceSubrange(16..<20, with: [fit.x, fit.y, fit.lift, zoom])
        values.replaceSubrange(20..<24, with: [still ? 0 : Float(now - start), any, dot, intro])
        values[24] = cloud.height / 2
        for index in 0..<24 {
            let color = colors[index] ?? SIMD4(0.5, 0.53, 0.63, 0.4)
            values.replaceSubrange((28 + index * 4)..<(32 + index * 4), with: [color.x, color.y, color.z, color.w])
            values[28 + 96 + index * 4] = weights[index]
        }
        uniforms.contents().copyMemory(from: values, byteCount: values.count * MemoryLayout<Float>.stride)
    }
}

extension TwinRenderer: MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        step(now: now)
        let size = view.bounds.size
        write(size: size, scale: view.contentScaleFactor, now: now)

        // The label follows the picked part.
        if let motion {
            if let picked, picked != .body, let cloud, let spots = cloud.spots[picked.rawValue], !spots.isEmpty {
                // Of a pair, the one nearer the viewer.
                let seen = spots.map { (spot: $0, at: project($0.center, in: size)) }.max { $0.at.depth < $1.at.depth }
                if let seen {
                    let radius = CGFloat(seen.spot.radius * seen.at.scale)
                    if motion.pin.map({ abs($0.x - seen.at.point.x) + abs($0.y - seen.at.point.y) > 0.4 }) ?? true { motion.pin = seen.at.point }
                    if abs(motion.pinRadius - radius) > 0.5 { motion.pinRadius = radius }
                }
            } else if motion.pin != nil {
                motion.pin = nil
            }
        }

        guard let cloud, let buffers, let uniforms, let skinPipeline, let partPipeline, let queue,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBuffer(buffers.positions, offset: 0, index: 0)
        encoder.setVertexBuffer(buffers.normals, offset: 0, index: 1)
        encoder.setVertexBuffer(buffers.parts, offset: 0, index: 2)
        encoder.setVertexBuffer(buffers.randoms, offset: 0, index: 3)
        encoder.setVertexBuffer(uniforms, offset: 0, index: 4)
        encoder.setRenderPipelineState(skinPipeline)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: cloud.skin)
        encoder.setRenderPipelineState(partPipeline)
        encoder.drawPrimitives(type: .point, vertexStart: cloud.skin, vertexCount: cloud.count - cloud.skin)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }
}
