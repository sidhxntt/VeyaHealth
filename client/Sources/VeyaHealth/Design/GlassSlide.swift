import SwiftUI

// Construct Design · glass-slide, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=glass-slide
//
// A small card of smoked glass that says one thing at a time. On the left a black tile with a white mark; on the
// right a number, one short line, a thin line that fills while the slide is on, and two round keys. When the line
// is full the next slide comes: the mark leaves smaller and turned as the next one lands, the words roll up, the
// number changes. The keys or a swipe move it. Reduce Motion: the slides swap without travelling, the line shows
// the place instead of the time, nothing moves by itself.

struct GlassSlide: View {
    struct Slide: Identifiable, Hashable {
        let id: String
        /// The tile's mark (an SF Symbol: the design's drawn marks become the thing's own symbol).
        let symbol: String
        let line: String
    }

    let slides: [Slide]
    /// The tint of the glass. Nil on a photograph: the photograph's own smoked glass, as Home's cards (5 Dec).
    var tone: Color? = nil
    /// Seconds a slide stays.
    var interval: Double = 3.4
    var autoplay = true
    /// The two round keys (Home goes without them, 5 Dec: a swipe still moves it).
    var keys = true
    var sound = true
    var onChange: (Int) -> Void = { _ in }
    /// A tap on the card (not on its keys).
    var onOpen: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.photoTheme) private var photo
    @State private var turn = 0
    @State private var fill: CGFloat = 0
    @State private var shown = false
    /// Tapped: pushed into its edge for a moment before it opens, as the board's cards are (7 Dec).
    @State private var pressed = false

    private var n: Int { max(1, slides.count) }
    private var at: Int { ((turn % n) + n) % n }
    /// The photograph's glass, as the cards around it.
    private var onPhoto: Bool { tone == nil && photo != nil }
    private var words: Color { onPhoto ? (photo?.cream ?? .white) : .white }
    private var auto: Bool { autoplay && shown && !reduce && slides.count > 1 }

    // The design's curves.
    private static let land = Animation.timingCurve(0.3, 1.25, 0.4, 1, duration: 0.75)
    private static let roll = Animation.timingCurve(0.3, 1.25, 0.4, 1, duration: 0.62)

    var body: some View {
        HStack(spacing: 17) {
            tile
            VStack(alignment: .leading, spacing: 0) {
                stack(String(format: "%02d", at + 1), font: Typography.caption)
                    .opacity(0.72)
                    .monospacedDigit()
                stack(slides.indices.contains(at) ? slides[at].line : "", font: Typography.cardTitle)
                    .tracking(-0.6)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 11)
                Spacer(minLength: 6)
                foot
            }
            .padding(.top, 9)
            .padding(.trailing, 8)
            .padding(.bottom, 6)
        }
        .padding(9)
        .frame(maxWidth: 370)
        .frame(height: 180)
        .foregroundStyle(words)
        .modifier(SlideFace(onPhoto: onPhoto) { glass })
        .contentShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
        .environment(\.keyPressed, pressed)
        .onTapGesture { press() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                let dx = value.translation.width
                if abs(dx) > 36, abs(dx) > abs(value.translation.height) { go(dx < 0 ? 1 : -1) }
            }
        )
        .onAppear { shown = true }
        .onDisappear { shown = false }
        .onScrollVisibilityChange(threshold: 0.2) { shown = $0 }
        // The line is the clock: it fills over the interval, then the next slide comes.
        .task(id: TimerKey(turn: turn, auto: auto, interval: interval)) {
            guard auto else {
                fill = CGFloat(at + 1) / CGFloat(n)
                return
            }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { fill = 0 }
            withAnimation(.linear(duration: max(1.2, interval))) { fill = 1 }
            try? await Task.sleep(for: .seconds(max(1.2, interval)))
            if Task.isCancelled { return }
            advance(1, sounded: false)
        }
        .onChange(of: at) { _, new in onChange(new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(at + 1) of \(n): \(slides.indices.contains(at) ? slides[at].line : "")")
        .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: go(1)
            case .decrement: go(-1)
            @unknown default: break
            }
        }
    }

    private struct TimerKey: Hashable {
        let turn: Int
        let auto: Bool
        let interval: Double
    }

    private func go(_ d: Int) { advance(d, sounded: true) }

    /// The board's tap: the card sinks into its lip with a soft haptic, and opens 110 ms later as it rises.
    private func press() {
        guard let onOpen, !pressed else { return }
        pressed = true
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            pressed = false
            onOpen()
        }
    }

    private func advance(_ d: Int, sounded: Bool) {
        guard slides.count > 1 else { return }
        if sounded, sound { BoardSound.glassTick() }
        if reduce {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { turn += d }
        } else {
            withAnimation(Self.land) { turn += d }
        }
    }

    // MARK: Pieces

    /// The glass: the tone, lighter at the top left and deeper at the bottom right, a fine bright edge and a
    /// brighter line along the top, a little shade along the bottom inside.
    private var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 29, style: .continuous)
        let tone = tone ?? Color(hex: 0x8D9199)
        return ZStack {
            // Real glass (5 Dec): the photograph shows through a blur, washed in the tone rather than painted over.
            shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            shape.fill(LinearGradient(stops: [
                .init(color: tone.mix(with: .white, by: 0.22).opacity(0.5), location: 0),
                .init(color: tone.opacity(0.42), location: 0.46),
                .init(color: tone.mix(with: .black, by: 0.14).opacity(0.5), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.fill(LinearGradient(colors: [.clear, .black.opacity(0.25)], startPoint: UnitPoint(x: 0.5, y: 0.88), endPoint: .bottom))
            shape.strokeBorder(.white.opacity(0.26), lineWidth: 1)
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.04)), lineWidth: 1.5)
        }
    }

    /// The black tile: the slide's mark lands from 150% turned 18°, the old one leaves at 60% turned −24°.
    private var tile: some View {
        let symbol = slides.indices.contains(at) ? slides[at].symbol : "circle"
        return ZStack {
            // The design's black tile (back to solid black, 5 Dec).
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .fill(Color(hex: 0x050506))
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.05)), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.7), radius: 11, y: 12)
            Image(systemName: symbol)
                // Well bigger than the design's 38pt mark (5 Dec): about a third of the tile.
                .font(Typography.heading)
                .imageScale(.large)
                .foregroundStyle(words)
                .frame(width: 72, height: 72)
                .id("mark-\(turn)")
                .transition(reduce ? .identity : .asymmetric(
                    insertion: .modifier(active: MarkPose(scale: 1.5, angle: 18, opacity: 0), identity: MarkPose(scale: 1, angle: 0, opacity: 1)),
                    removal: .modifier(active: MarkPose(scale: 0.6, angle: -24, opacity: 0), identity: MarkPose(scale: 1, angle: 0, opacity: 1))
                ))
        }
        .frame(width: 162 / 1.07)
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .accessibilityHidden(true)
    }

    /// The words: the new ones roll up from 55% below, the old ones leave 55% up.
    private func stack(_ text: String, font: Font) -> some View {
        ZStack(alignment: .topLeading) {
            Text(text)
                .font(font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("\(text)-\(turn)")
                .transition(reduce ? .identity : .asymmetric(
                    insertion: .modifier(active: Roll(y: 0.55, opacity: 0), identity: Roll(y: 0, opacity: 1)),
                    removal: .modifier(active: Roll(y: -0.55, opacity: 0), identity: Roll(y: 0, opacity: 1))
                ).animation(Self.roll))
        }
        .clipped()
    }

    private var foot: some View {
        HStack(spacing: 6) {
            GeometryReader { g in
                Capsule().fill(words.opacity(0.3))
                    .overlay(alignment: .leading) {
                        Capsule().fill(words).frame(width: g.size.width * fill)
                    }
            }
            .frame(height: 2)
            .padding(.trailing, keys ? 16 : 0)
            if keys, slides.count > 1 {
                key("arrow.left", "Previous slide") { go(-1) }
                key("arrow.right", "Next slide") { go(1) }
            }
        }
    }

    private func key(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(words)
                .frame(width: 26, height: 26)
                .background(onPhoto ? (photo?.deep ?? .black).opacity(0.45) : Color(red: 24 / 255, green: 26 / 255, blue: 32 / 255).opacity(0.4), in: Circle())
                .padding(9)
                .contentShape(Circle())
                .padding(-9)
        }
        .buttonStyle(GlassKeyPress(reduce: reduce))
        .accessibilityLabel(label)
    }
}

/// The card's face: on a photograph the same smoked glass and lip as Home's cards; otherwise the design's own
/// tinted glass and shadows.
private struct SlideFace<Glass: View>: ViewModifier {
    let onPhoto: Bool
    @ViewBuilder let glass: () -> Glass

    func body(content: Content) -> some View {
        if onPhoto {
            content
                .photoGlass(radius: 29)
                .keyFace(edge: PhotoGlass.lip, radius: 29, hollow: true)
        } else {
            content
                .background { glass() }
                .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                .shadow(color: Color(red: 20 / 255, green: 22 / 255, blue: 28 / 255).opacity(0.14), radius: 1, y: 1)
                .shadow(color: Color(red: 20 / 255, green: 22 / 255, blue: 28 / 255).opacity(0.32), radius: 20, y: 22)
        }
    }
}

private struct MarkPose: ViewModifier {
    let scale: CGFloat
    let angle: Double
    let opacity: Double
    func body(content: Content) -> some View {
        content.scaleEffect(scale).rotationEffect(.degrees(angle)).opacity(opacity)
    }
}

private struct Roll: ViewModifier {
    /// Shares of the text's own height.
    let y: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content
            .visualEffect { c, proxy in c.offset(y: proxy.size.height * y) }
            .opacity(opacity)
    }
}

/// A key pressed: 88% on the design's springy curve.
private struct GlassKeyPress: ButtonStyle {
    let reduce: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(reduce ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.22), value: configuration.isPressed)
    }
}
