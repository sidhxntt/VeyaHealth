import SwiftUI

// Construct Design · profile-card, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=profile-card
//
// A chip that grows into the profile it stands for (7 Dec, View profile): the chip itself swells into the
// card, the little face slides down and doubles, the name drops into place and grows, the cover unrolls
// behind them and the rest arrives in a short cascade. Nothing is swapped; every piece of the chip is carried
// across. Tap the card and it folds back into the chip, faster than it opened; tap the chip to open it again.
// Made Veya Health's: the face is your memoji, the handle is your name, the bio is who you are and the stats
// are your readings; the design's Follow button and follower count aren't here (nothing to follow). The cover
// is `cover` (#5CC8FF on View profile) with the design's rings. Reduce Motion: it changes in place.

struct ProfileCard: View {
    struct Stat: Identifiable {
        let value: String
        let label: String
        var id: String { label }
    }

    let name: String
    /// One line under the name ("Male · 30 · born 6 April 1996").
    let line: String
    let stats: [Stat]
    var cover: Color = Color(hex: 0x5CC8FF)
    /// Nine mesh colours for the cover, top left to bottom right (7 Dec: the Health Card's own finish). Wins over
    /// `cover` and its rings.
    var coverMesh: [Color]? = nil
    /// Opens by itself this long after it appears (the design's hover delay, 250 ms).
    var delay: Double = 0.25

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.photoTheme) private var photo
    // Each piece has its own state, set in its own animation (7 Dec: one implicit animation per piece left the
    // page around it jumping; explicit transactions move the list under it on the same curve, smoothly).
    @State private var open = false
    @State private var coverShown = false
    @State private var faceOpen = false
    @State private var nameOpen = false
    @State private var lineShown = false
    @State private var statsShown = false

    private let height: CGFloat = 250
    private static let spring = Animation.timingCurve(0.3, 1.32, 0.5, 1, duration: 0.52)
    private static let fold = Animation.timingCurve(0.5, 0, 0.3, 1, duration: 0.26)

    private var ink: Color { photo?.cream ?? Theme.ink }
    private var soft: Color { photo?.soft ?? Theme.subtle }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let chip = CGSize(width: 176, height: 48)
            let frame = open
                ? CGRect(x: 0, y: 0, width: width, height: height)
                // Folded, the chip sits at the top left, where the list below begins (7 Dec), and the space
                // closes up under it.
                : CGRect(x: 0, y: 0, width: chip.width, height: chip.height)
            let shape = RoundedRectangle(cornerRadius: open ? 26 : 24, style: .continuous)

            ZStack(alignment: .topLeading) {
                surface(shape)
                // The cover unrolls from the top.
                Group {
                    if let coverMesh, coverMesh.count == 9 {
                        MeshGradient(width: 3, height: 3, points: [
                            [0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.5, 0.5], [1, 0.5], [0, 1], [0.5, 1], [1, 1],
                        ], colors: coverMesh)
                    } else {
                        CoverRings(color: cover)
                    }
                }
                    .frame(width: width, height: 74)
                    .offset(y: coverShown ? 0 : -76)
                // Carried across: the face slides down and doubles (no ring round it, 7 Dec)…
                UserAvatar(size: 60)
                    .frame(width: 60, height: 60)
                    .clipShape(Circle())
                    .scaleEffect(faceOpen ? 1 : 0.6, anchor: .topLeading)
                    .offset(x: faceOpen ? 18 : 6, y: faceOpen ? 42 : 6)
                // …and the name drops under it and grows.
                // (One size, scaled: 15 of 24 in the chip, so it grows rather than jumps.)
                Text(name)
                    .font(Typography.cardTitle)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .frame(width: width - 36, alignment: .leading)
                    .scaleEffect(nameOpen ? 1 : 0.625, anchor: .topLeading)
                    .offset(x: nameOpen ? 18 : 50, y: nameOpen ? 106 : 14)

                // The rest arrives in a short cascade, and leaves at once.
                cascade(lineShown) {
                    Text(line)
                        .font(Typography.caption)
                        .foregroundStyle(soft)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: width - 36, alignment: .leading)
                }
                .offset(x: 18, y: 140)
                cascade(statsShown) {
                    HStack(spacing: 0) {
                        ForEach(Array(stats.enumerated()), id: \.element.id) { index, stat in
                            if index > 0 {
                                Rectangle().fill(ink.opacity(0.1)).frame(width: 1, height: 30)
                            }
                            VStack(spacing: 2) {
                                Text(stat.value)
                                    .font(Typography.numeral(22))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .contentTransition(.numericText())
                                Text(stat.label)
                                    .font(Typography.caption)
                                    .foregroundStyle(soft)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: width - 24)
                }
                .offset(x: 12, y: 176)
            }
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipShape(shape)
            .contentShape(shape)
            .offset(x: frame.minX, y: frame.minY)
            .onTapGesture { toggle() }
        }
        .frame(height: open ? height : 48)
        .onAppear {
            guard !open else { return }
            if reduce { toggle(to: true); return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                toggle(to: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(open ? "\(name). \(line). " + stats.map { "\($0.label) \($0.value)" }.joined(separator: ", ") : name)
        .accessibilityHint(open ? "Folds into a chip" : "Opens your profile card")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    /// Opens or folds, each piece on the design's own curve and delay. Reduce Motion: all at once, in place.
    private func toggle(to value: Bool? = nil) {
        let next = value ?? !open
        guard next != open else { return }
        if reduce {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { open = next; coverShown = next; faceOpen = next; nameOpen = next; lineShown = next; statsShown = next }
            return
        }
        if next {
            withAnimation(Self.spring) { open = true }
            withAnimation(.timingCurve(0.25, 1.2, 0.45, 1, duration: 0.46).delay(0.04)) { coverShown = true }
            withAnimation(.timingCurve(0.3, 1.32, 0.5, 1, duration: 0.56)) { faceOpen = true }
            withAnimation(.timingCurve(0.3, 1.32, 0.5, 1, duration: 0.54).delay(0.02)) { nameOpen = true }
            withAnimation(.timingCurve(0.3, 1.32, 0.5, 1, duration: 0.48).delay(0.11)) { lineShown = true }
            withAnimation(.timingCurve(0.3, 1.32, 0.5, 1, duration: 0.48).delay(0.17)) { statsShown = true }
        } else {
            // Folding is quicker than opening: the cascade leaves at once, the rest folds in 260 ms.
            withAnimation(.easeOut(duration: 0.12)) { lineShown = false; statsShown = false }
            withAnimation(.timingCurve(0.5, 0, 0.8, 0.5, duration: 0.2)) { coverShown = false }
            withAnimation(Self.fold) { open = false; faceOpen = false; nameOpen = false }
        }
    }

    /// The surface: the photograph's smoked glass with a fine edge, as Profile's other cards.
    private func surface(_ shape: RoundedRectangle) -> some View {
        shape
            .fill((photo?.deep ?? .white).opacity(photo == nil ? 1 : 0.32))
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [ink.opacity(0.3), ink.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .environment(\.colorScheme, photo?.scheme ?? .light)
    }

    /// One piece of the cascade: comes in 10pt low and fades up, leaves at once.
    private func cascade<Content: View>(_ shown: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
    }
}

/// The design's cover: its colour with fine rings spreading from below the right-hand side.
private struct CoverRings: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color))
            let centre = CGPoint(x: size.width * 0.84, y: size.height * 1.35)
            var radius: CGFloat = 15.6
            let far = hypot(size.width, size.height) * 1.5
            while radius < far {
                let ring = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
                context.stroke(ring, with: .color(Color(red: 23 / 255, green: 24 / 255, blue: 26 / 255).opacity(0.13)), lineWidth: 1.2)
                radius += 16.2
            }
        }
        .accessibilityHidden(true)
    }
}
