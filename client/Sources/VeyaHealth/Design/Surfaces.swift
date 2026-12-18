import SwiftUI

// The three surfaces of Veya Health 2.0: a sky behind the screen, frosted glass for
// information, and depth cards for places you can go. See DESIGN.md › Surfaces.

/// A feature's sky: its two tints fading into `Theme.background`, with a soft
/// glow in the top-right corner. Fixed behind the scroll content.
struct SkyBackground: View {
    let sky: Sky

    init(_ sky: Sky) { self.sky = sky }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                stops: [
                    .init(color: sky.colors.top, location: 0),
                    .init(color: sky.colors.second, location: 0.34),
                    .init(color: Theme.background, location: 0.66),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Circle()
                .fill(RadialGradient(colors: [sky.glow, sky.glow.opacity(0)], center: .center, startRadius: 0, endRadius: 130))
                .frame(width: 260, height: 260)
                .offset(x: 80, y: -70)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Puts the feature's sky behind the screen, and brings the content in
    /// with the screen's entrance (the sky itself doesn't move).
    /// Opened from a place that stands on a photograph (every screen of Home, My Health and My Fitness, 5 Dec),
    /// the screen stands on that photograph seen from inside instead, with the dark scheme. See DESIGN.md ›
    /// Home › On the photograph.
    func skyBackground(_ sky: Sky, entrance: ScreenEntranceStyle = .rise) -> some View {
        screenEntrance(entrance).modifier(SkyGround(sky: sky))
    }

    /// Frosted white glass: blur, a white wash, a 1pt bright edge and a soft
    /// shadow under it. For cards that show information.
    func glassCard(radius: CGFloat = 26, shadow: Bool = true) -> some View {
        modifier(GlassCard(radius: radius, shadow: shadow))
    }

    /// A colour card with depth: lighter at the top-left, its own colour as the
    /// shadow, and a thin highlight along the top edge. For cards that open
    /// something. Content isn't clipped, so art can spill over the edge.
    func depthCard(_ tint: DepthTint, radius: CGFloat = 28) -> some View {
        modifier(DepthCard(tint: tint, radius: radius))
    }
}

private struct GlassCard: ViewModifier {
    let radius: CGFloat
    /// Off for small tiles sitting in a row, where shadows read as clutter.
    let shadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape
                    .fill(.white.opacity(0.55))
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: Theme.ink.opacity(shadow ? 0.10 : 0), radius: 16, y: 14)
            }
    }
}

private struct DepthCard: ViewModifier {
    let tint: DepthTint
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape
                    .fill(
                        LinearGradient(
                            stops: [.init(color: tint.light, location: 0), .init(color: tint.base, location: 0.62)],
                            startPoint: UnitPoint(x: 0.33, y: 0),
                            endPoint: UnitPoint(x: 0.67, y: 1)
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .center),
                            lineWidth: 1
                        )
                    )
                    .shadow(color: tint.base.opacity(0.5), radius: 18, y: 16)
            }
    }
}

/// Small all-caps label above a heading: "MONDAY · 16 NOV".
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.subtle

    init(_ text: String, color: Color = Theme.subtle) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(Typography.eyebrow)
            .eyebrowStyle()
            .foregroundStyle(color)
    }
}

/// A number that counts up from where it was to `value`, easing out, in the
/// Numeral role. Lands straight on the value with Reduce Motion.
struct CountUpText: View {
    let value: Int
    var size: CGFloat = 56
    var suffix = ""

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        Text("\(shown)\(suffix)")
            .font(Typography.numeral(size))
            .accessibilityLabel("\(value)\(suffix)")
            .task(id: value) {
                guard !reduceMotion else {
                    shown = value
                    return
                }
                let from = shown
                let steps = 33
                for step in 1...steps {
                    try? await Task.sleep(for: .milliseconds(33))
                    if Task.isCancelled { return }
                    let t = Double(step) / Double(steps)
                    let eased = 1 - pow(1 - t, 3)
                    shown = from + Int((Double(value - from) * eased).rounded())
                }
            }
    }
}

/// A progress ring that draws itself in when it appears.
struct ProgressRing: View {
    /// 0...1.
    let progress: Double
    var lineWidth: CGFloat = 12
    var color: Color = Theme.ink
    var track: Color = Theme.solid
    var delay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: drawn ? max(0.001, min(progress, 1)) : 0.001)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .onAppear {
            if reduceMotion {
                drawn = true
            } else {
                withAnimation(.easeOut(duration: 1.1).delay(delay)) { drawn = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A burst of confetti from the centre of its frame. Changing `trigger` fires it.
/// Nothing shows with Reduce Motion.
struct ConfettiBurst: View {
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flying = false

    private static let pieces: [(color: Color, dx: CGFloat, dy: CGFloat, spin: Double)] = [
        (Theme.Metric.yellow, -150, -220, 200), (Theme.Metric.red, 140, -240, -160), (Theme.Metric.green, -180, -80, 120),
        (Theme.Metric.purple, 170, -100, -220), (Theme.Metric.blue, -80, -280, 260), (Theme.Metric.orange, 90, -300, -120),
        (Theme.Metric.yellow, 10, -320, 180), (Theme.Metric.green, 160, -180, 90), (Theme.Card.labs, -120, -160, -90),
        (Theme.Metric.blue, 120, -60, 140), (Theme.Metric.red, -40, -200, 300), (Theme.Metric.purple, 50, -150, -260),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(Self.pieces.enumerated()), id: \.offset) { index, piece in
                RoundedRectangle(cornerRadius: 2)
                    .fill(piece.color)
                    .frame(width: 8, height: index.isMultiple(of: 2) ? 12 : 8)
                    .rotationEffect(.degrees(flying ? piece.spin : 0))
                    .offset(x: flying ? piece.dx : 0, y: flying ? piece.dy + 120 : 0)
                    .opacity(flying ? 0 : 1)
            }
        }
        .opacity(trigger == 0 || reduceMotion ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) {
            guard !reduceMotion else { return }
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { flying = false }
            Task {
                try? await Task.sleep(for: .milliseconds(20))
                withAnimation(.easeOut(duration: 1.2)) { flying = true }
            }
        }
    }
}

extension View {
    /// A slow up-and-down float for characters and art. Still with Reduce Motion.
    func bobbing(_ distance: CGFloat = 8, duration: Double = 1.6) -> some View {
        modifier(Bobbing(distance: distance, duration: duration))
    }
}

private struct Bobbing: ViewModifier {
    let distance: CGFloat
    let duration: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .offset(y: up ? -distance : 0)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// A heading that may come with a second line ("Hi Sid,\nhow are you keeping?"): the first
/// line is the heading, always one line and never cut (it shrinks to fit); anything after
/// the line break sits under it in `cardTitle`, softer, wrapping as it needs.
struct SplitHeading: View {
    @Environment(\.photoTheme) private var photoTheme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        let parts = text.split(separator: "\n", maxSplits: 1).map(String.init)
        VStack(alignment: .leading, spacing: 4) {
            Text(parts.first ?? "")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityAddTraits(.isHeader)
            if parts.count > 1 {
                Text(parts[1])
                    .font(Typography.cardTitle)
                    .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The sky, or the photograph the screen was opened on.
private struct SkyGround: ViewModifier {
    let sky: Sky
    @Environment(\.photoTheme) private var photo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let photo {
            content
                .environment(\.colorScheme, photo.scheme)
                .background { PhotoGround(theme: photo, still: reduceMotion, inner: true) }
        } else {
            content.background(SkyBackground(sky))
        }
    }
}

extension View {
    /// Playground's chunky press: a hard 4pt shadow under the button. The view
    /// is flattened first, so only its outline casts the shadow, not the text
    /// or icon on it. (Moved from the stories, removed 5 Dec.)
    func chunky() -> some View {
        compositingGroup()
            .shadow(color: Theme.ink.opacity(0.14), radius: 0, y: 4)
    }
}
