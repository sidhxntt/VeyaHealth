import Metal
import QuartzCore
import SwiftUI
import UIKit

// Construct Design · look-up, ported to SwiftUI and Metal. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=look-up
//
// A picture that answers you with its whole light. A man stands in low light, a black silhouette in an amber
// visor on a grey ground. Raise your finger and he raises his head: the visor flares, light pours down from
// the top and the ground goes from grey to near white. Lower it and the light eases back. Left alone, he
// looks up by himself every nine seconds. Tap and he looks up at once (and holds 2.2 s), with a soft rising
// note.
//
// He is ONE photograph (a transparent cut-out, `LookUpFigure`) and a depth map (`LookUpDepth`: R = how far
// each pixel rises, signed, 0.5 = stays; G = the top light; B = the lens), drawn by the design's own shader,
// here in Metal: the head pitches about the base of the skull (the pull solved backwards in ten damped
// steps), the top of the head narrows 5% as it tips away, top light catches brow, nose, cheekbones and
// shoulders, and the visor glows. No second photograph, no cross-fade. The pictures come from
// `client/scripts/look-up-art.sh`; without them only the ground and the light show.
//
// Veya Health's version: it fills a whole screen (the splash) rather than a 384 × 284 panel, with no rounded
// corners, edge or shadow; the figure stands at the bottom. A finger plays the design's pointer: touch and
// drag (the top third of the screen is "up", the bottom third "level", sideways turns his head) and he
// follows; a tap makes him look up. VoiceOver: an adjustable element (swipe up or down: ±25%, held 3 s),
// activate makes him look up. Reduced motion: the lit picture, head up, still.

// MARK: - Motion

@MainActor @Observable
final class LookUpMotion {
    /// What the overlays read: the head's pitch (k × lift), the light, the flare and the turn.
    var pitch: Double = 0
    var lit: Double = 0
    var flare: Double = 0
    var yaw: Double = 0

    @ObservationIgnored var ember: Double = 0.5
    @ObservationIgnored var lift: Double = 1
    @ObservationIgnored var pace: Double = 1
    @ObservationIgnored var autoplay: Bool = true
    @ObservationIgnored var still: Bool = false
    @ObservationIgnored weak var surface: LookUpSurface?

    // The finger (the design's pointer): −1…1 across, 0…1 up.
    @ObservationIgnored private var ptrX: Double = 0
    @ObservationIgnored private var ptrY: Double = 0
    @ObservationIgnored private var ptrOn: Bool = false
    // What a hand asked for: a level held for a while (a tap, VoiceOver), on top of the finger.
    @ObservationIgnored private var askLevel: Double = 0
    @ObservationIgnored private var askUntil: CFTimeInterval = 0
    @ObservationIgnored private var loopT: Double = 0
    @ObservationIgnored private var k: Double = 0
    @ObservationIgnored private var w: Double = 0
    @ObservationIgnored private var burst: Double = 0
    @ObservationIgnored private var last: CFTimeInterval = 0
    private let ticker = FrameTicker()

    static let loop: Double = 9

    func start() {
        last = CACurrentMediaTime()
        ticker.start { [weak self] link in self?.step(link) }
    }

    func stop() { ticker.stop() }

    /// Reduced motion: the lit picture, head up, still.
    func showStill() {
        still = true
        frame(0)
    }

    // MARK: Hands

    func point(x: Double, y: Double) {
        ptrX = min(1, max(-1, x * 2 - 1))
        // The top third of the screen is "up", the bottom third "level".
        ptrY = min(1, max(0, 1.3 - y * 1.9))
        ptrOn = true
    }

    func release() { ptrOn = false }

    /// He looks up at once and holds 2.2 s.
    func lookNow() {
        askLevel = 1
        askUntil = CACurrentMediaTime() + 2.2
        BoardSound.lookUp()
        if still { frame(0) }
    }

    /// VoiceOver: a step up or down (25%), held 3 s.
    func nudge(_ by: Double) {
        let now = CACurrentMediaTime()
        let current = now < askUntil ? askLevel : lit
        askLevel = min(1, max(0, current + by))
        askUntil = now + 3
    }

    // MARK: Step

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Double = min(50, (now - last) * 1000)
        last = now
        frame(dt)
    }

    private static func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double {
        let t = min(1, max(0, (v - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    private static func smoother(_ t: Double) -> Double {
        let u = min(1, max(0, t))
        return u * u * u * (u * (u * 6 - 15) + 10)
    }

    /// The nine-second loop: still, up over 2.6 s, held, down over 2.4 s, still.
    private static func headAt(_ t: Double) -> Double {
        if t < 1.3 { return 0 }
        if t < 3.9 { return smoother((t - 1.3) / 2.6) }
        if t < 6.2 { return 1 }
        if t < 8.6 { return 1 - smoother((t - 6.2) / 2.4) }
        return 0
    }

    private func frame(_ dt: Double) {
        let now = CACurrentMediaTime()
        let s: Double = dt / 1000 * max(0.25, pace)
        let asked = now < askUntil
        let steer: Double = ptrOn || asked ? 1 : 0
        if !still, autoplay, steer == 0 { loopT = (loopT + s).truncatingRemainder(dividingBy: Self.loop) }
        w += (steer - w) * (1 - exp(-dt / 380))
        let auto: Double = autoplay ? Self.headAt(loopT) : 0
        let hand: Double = asked ? askLevel : ptrY
        let want: Double = still ? 1 : auto * (1 - w) + hand * w
        k = still ? 1 : k + (want - k) * (1 - exp(-dt / (90 + 230 * w)))
        let before = lit
        let newLit: Double = still ? 1 : lit + (Self.smooth(0.28, 0.98, k) - lit) * (1 - exp(-dt / 260))
        let rate: Double = dt > 0 ? max(0, (newLit - before) / (dt / 1000)) : 0
        burst = still ? 0 : burst + (min(1, rate * 0.9) - burst) * (1 - exp(-dt / 220))
        let newFlare: Double = min(1, max(0, newLit * 0.72 + burst * 0.5))
        let turn: Double = 2 * .pi / Self.loop
        let wantYaw: Double = still ? 0 : sin(loopT * turn) * 0.22 * (1 - w) + (ptrOn ? ptrX : 0) * 0.9 * w
        let newYaw: Double = yaw + (wantYaw - yaw) * (1 - exp(-dt / 380))
        ember = still ? 0.6 : 0.5 + 0.5 * sin(loopT * turn * 4)
        let newPitch: Double = k * min(1.3, max(0, lift))
        lit = newLit
        flare = newFlare
        yaw = newYaw
        pitch = newPitch
        surface?.render(pitch: newPitch, yaw: newYaw, lit: newLit, flare: newFlare, ember: ember)
    }
}

// MARK: - The photograph, in Metal

/// The design's fragment shader, word for word in Metal (its `smoothstep` with the edges reversed written
/// out, since Metal leaves that undefined).
private let lookUpShader = """
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 pos [[position]]; float2 uv; };
struct U { float pitch; float yaw; float lit; float flare; float ember; };

vertex VOut lkpVertex(uint id [[vertex_id]]) {
    float2 p = float2((id & 1) ? 1.0 : -1.0, (id & 2) ? 1.0 : -1.0);
    VOut o;
    o.pos = float4(p, 0.0, 1.0);
    o.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
    return o;
}

static float ss(float a, float b, float x) {
    float t = clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

fragment float4 lkpFragment(VOut in [[stage_in]],
                            texture2d<float> F [[texture(0)]],
                            texture2d<float> D [[texture(1)]],
                            sampler smp [[sampler(0)]],
                            constant U& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 s = uv;
    for (int i = 0; i < 10; i++) {
        float d = (D.sample(smp, s).r - 0.5) * 0.25;
        s += 0.45 * (uv + float2(d * u.yaw * 0.16, d * u.pitch) - s);
    }
    float tw = ss(0.47, 0.03, s.y) * ss(0.27, 0.19, abs(s.x - 0.5));
    s.x = 0.5 + (s.x - 0.5) * (1.0 + u.pitch * 0.05 * tw);
    float4 c = F.sample(smp, s);
    float3 m = D.sample(smp, s).rgb;
    float L = (m.g - 0.5) * 2.0;
    float hi = max(L, 0.0);
    float lo = max(-L, 0.0);
    float3 un = c.a > 0.02 ? c.rgb / c.a : float3(0.0);
    float3 col = un * (mix(0.4, 0.62, u.lit * u.lit) + u.lit * hi * 1.3) * (1.0 - u.lit * lo * 0.5);
    col += float3(0.92, 0.95, 1.0) * u.lit * hi * hi * 0.16;
    float3 lens = un * (0.62 + 0.25 * u.ember + 0.85 * u.lit + 0.6 * u.flare)
                + float3(1.0, 0.5, 0.07) * (0.03 + 0.05 * u.ember + 0.1 * u.lit + 0.26 * u.flare);
    col = mix(col, lens, m.b);
    return float4(col * c.a, c.a);
}
"""

private struct LookUpUniforms {
    var pitch: Float
    var yaw: Float
    var lit: Float
    var flare: Float
    var ember: Float
}

/// A Metal layer drawing the figure with the shader; it draws when the motion steps (and once on layout).
final class LookUpSurface: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var sampler: MTLSamplerState?
    private var figure: MTLTexture?
    private var depth: MTLTexture?
    private var uniforms = LookUpUniforms(pitch: 0, yaw: 0, lit: 0, flare: 0, ember: 0.5)

    /// The photograph's own proportions (3:2 until it's loaded).
    private(set) var aspect: CGFloat = 1.5

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        setUp()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func setUp() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: lookUpShader, options: nil),
              let figure = Self.texture("LookUpFigure", premultiplied: true, device: device),
              let depth = Self.texture("LookUpDepth", premultiplied: false, device: device)
        else { return }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "lkpVertex")
        desc.fragmentFunction = library.makeFunction(name: "lkpFragment")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: desc) else { return }
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.sampler = device.makeSamplerState(descriptor: s)
        self.figure = figure
        self.depth = depth
        aspect = CGFloat(figure.width) / CGFloat(max(1, figure.height))
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
    }

    /// Raw 8-bit values, as WebGL uploads them: the figure premultiplied, the map untouched.
    private static func texture(_ name: String, premultiplied: Bool, device: MTLDevice) -> MTLTexture? {
        guard let cg = UIImage(named: name)?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = cg.width
        let height = cg.height
        let info: CGImageAlphaInfo = premultiplied ? .premultipliedLast : .noneSkipLast
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: info.rawValue)
            else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: width * 4)
            return true
        }
        return ok ? texture : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        draw()
    }

    func render(pitch: Double, yaw: Double, lit: Double, flare: Double, ember: Double) {
        uniforms = LookUpUniforms(pitch: Float(pitch), yaw: Float(yaw), lit: Float(lit), flare: Float(flare), ember: Float(ember))
        draw()
    }

    private func draw() {
        guard bounds.width > 0, bounds.height > 0,
              let queue, let pipeline, let figure, let depth, let sampler,
              let drawable = metalLayer.nextDrawable(),
              let buffer = queue.makeCommandBuffer()
        else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        var u = uniforms
        encoder.setFragmentBytes(&u, length: MemoryLayout<LookUpUniforms>.stride, index: 0)
        encoder.setFragmentTexture(figure, index: 0)
        encoder.setFragmentTexture(depth, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

private struct LookUpFigure: UIViewRepresentable {
    let motion: LookUpMotion

    func makeUIView(context: Context) -> LookUpSurface {
        let view = LookUpSurface(frame: .zero)
        motion.surface = view
        return view
    }

    func updateUIView(_ view: LookUpSurface, context: Context) {}
}

// MARK: - The scene

/// The whole screen: the grey ground, the light from the top, the figure standing at the bottom (its width
/// `figureWidth` × the screen's), and his visor's bloom and streak.
struct LookUpScene: View {
    /// The ground in low light.
    var tone: Color = Color(hex: 0x989CA4)
    /// How far he looks up (1 = about 24°).
    var lift: Double = 1
    /// How fast he does it by himself (1 = a 9 s loop).
    var pace: Double = 1
    var autoplay = true
    var figureWidth: CGFloat = 1.3
    /// False when something else is the ground (the splash puts Sereno's sky behind him): only the beam, the
    /// figure and the visor's light are drawn, over whatever is behind.
    var showsGround = true
    /// False to leave out the light pouring down from the top (the splash has none).
    var showsBeam = true
    /// False for a picture inside something that is itself the button (Home's My Health card): no touches,
    /// hidden from VoiceOver; he still looks up by himself.
    var interactive = true

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var motion = LookUpMotion()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let fw = size.width * figureWidth
            let fh = fw / 1.5
            ZStack(alignment: .topLeading) {
                if showsGround {
                    tone
                    ground(size)
                }
                if showsBeam {
                    beam(size)
                }
                ZStack {
                    LookUpFigure(motion: motion)
                    visor(width: fw, height: fh)
                }
                .frame(width: fw, height: fh)
                .position(x: size.width / 2, y: size.height - fh / 2)
                .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        motion.point(x: Double(value.location.x / max(1, size.width)), y: Double(value.location.y / max(1, size.height)))
                    }
                    .onEnded { value in
                        motion.release()
                        if hypot(value.translation.width, value.translation.height) < 10 { motion.lookNow() }
                    }
            )
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Light: raise it and he looks up")
        .accessibilityValue("\(Int((motion.lit * 100).rounded()))% light")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: motion.nudge(0.25)
            case .decrement: motion.nudge(-0.25)
            @unknown default: break
            }
        }
        .accessibilityAction { motion.lookNow() }
        .allowsHitTesting(interactive)
        .accessibilityHidden(!interactive)
        .onAppear {
            motion.lift = lift
            motion.pace = pace
            motion.autoplay = autoplay
            if reduced { motion.showStill() } else { motion.start() }
        }
        .onDisappear { motion.stop() }
    }

    /// The ground: a soft top-to-bottom shading, the lit ground (near white, brightest at the top) fading in
    /// with the light, and a fine grain.
    private func ground(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [
                .init(color: .white.opacity(0.12), location: 0),
                .init(color: .white.opacity(0), location: 0.5),
                .init(color: Color(red: 10 / 255, green: 12 / 255, blue: 18 / 255).opacity(0.14), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .frame(width: size.width, height: size.height)
            // radial-gradient(95% 80% at 50% 4%, …): an ellipse 95% of the width and 80% of the height across.
            EllipticalGradient(stops: [
                .init(color: .white, location: 0),
                .init(color: Color(hex: 0xF3F4F6), location: 0.4),
                .init(color: Color(hex: 0xE2E5E9), location: 0.8),
                .init(color: Color(hex: 0xD6DADF), location: 1),
            ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: size.width * 1.9, height: size.height * 1.6)
                .offset(x: -size.width * 0.45, y: size.height * 0.04 - size.height * 0.8)
                .opacity(motion.lit)
            LookUpGrain.image
                .resizable(resizingMode: .tile)
                .frame(width: size.width, height: size.height)
                .blendMode(.multiply)
                .opacity(0.1)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    /// The light pouring down from the top: it grows and brightens with the light.
    private func beam(_ size: CGSize) -> some View {
        let bw = size.width * 0.96
        let bh = size.height * 1.3
        let lit = motion.lit
        // radial-gradient(50% 62% at 50% 0%, …) inside the beam's box.
        return EllipticalGradient(stops: [
            .init(color: .white.opacity(0.98), location: 0),
            .init(color: .white.opacity(0.42), location: 0.38),
            .init(color: .white.opacity(0), location: 0.72),
        ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: bw, height: bh * 1.24)
            .offset(y: -bh * 0.62)
            .frame(width: bw, height: bh, alignment: .top)
            .clipped()
            .scaleEffect(x: 0.82 + lit * 0.18, y: 0.55 + lit * 0.45, anchor: .top)
            .opacity(0.14 + lit * 0.8)
            .offset(x: (size.width - bw) / 2, y: -size.height * 0.16)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
    }

    /// The visor's bloom and its streak, riding up with the head (screen blend).
    private func visor(width: CGFloat, height: CGFloat) -> some View {
        let k = motion.pitch
        let fl = motion.flare
        let yw = motion.yaw
        let y = height * (0.335 - k * 0.078)
        let bloomW = width * 0.44
        return ZStack {
            EllipticalGradient(stops: [
                .init(color: Color(red: 1, green: 206 / 255, blue: 140 / 255).opacity(0.95), location: 0),
                .init(color: Color(red: 1, green: 150 / 255, blue: 50 / 255).opacity(0.5), location: 0.34),
                .init(color: Color(red: 1, green: 120 / 255, blue: 20 / 255).opacity(0.14), location: 0.62),
                .init(color: Color(red: 1, green: 120 / 255, blue: 20 / 255).opacity(0), location: 1),
            ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: bloomW, height: bloomW / 3.4)
                .scaleEffect(0.62 + fl * 0.5)
                .offset(x: yw * 2)
                .opacity(0.12 + fl * 0.6)
                .position(x: width / 2, y: y)
            EllipticalGradient(stops: [
                .init(color: Color(red: 1, green: 236 / 255, blue: 210 / 255), location: 0),
                .init(color: Color(red: 1, green: 170 / 255, blue: 80 / 255).opacity(0.7), location: 0.26),
                .init(color: Color(red: 1, green: 140 / 255, blue: 40 / 255).opacity(0), location: 1),
            ], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: width * 0.9, height: 2)
                .scaleEffect(x: 0.3 + fl * 0.7, y: 1)
                .offset(x: yw * 4)
                .opacity(fl * fl * 0.8)
                .position(x: width / 2, y: y)
        }
        .frame(width: width, height: height)
        .blendMode(.screen)
        .allowsHitTesting(false)
    }
}

/// The ground's grain: fine dark noise, made once, tiled (multiplied at 10%).
@MainActor
private enum LookUpGrain {
    static let image: Image = {
        let n = 160
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        var seed: UInt64 = 0x2545_F491_4F6C_DD1D
        for k in 0..<(n * n) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let a = Double((seed >> 33) % 230) / 255 // up to 90%
            // Premultiplied (0.1, 0.1, 0.12).
            bytes[k * 4] = UInt8(25.5 * a)
            bytes[k * 4 + 1] = UInt8(25.5 * a)
            bytes[k * 4 + 2] = UInt8(30.6 * a)
            bytes[k * 4 + 3] = UInt8(255 * a)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return Image(systemName: "circle") }
        return Image(decorative: cg, scale: 1)
    }()
}
