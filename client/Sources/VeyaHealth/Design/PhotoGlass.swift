import SwiftUI

/// Home, My Health and My Fitness each stand on one of the intro's photographs (Home the first, My Health the
/// second, My Fitness the third). Everything on a photograph takes that photograph's own colours, so nothing sits
/// on it as a block of another colour: smoked glass washed with its deepest shade for the cards, the navbar and
/// the little buttons, words in its light, and a scrim of its deepest shade so the words read.
/// See DESIGN.md › Home › On the photograph.
struct PhotoTheme: Equatable, Sendable {
    /// Assets › Intro (client/scripts/intro-art.sh).
    let image: String
    /// The photograph's deepest shade: the scrim, the glass's wash, the words on a light pill.
    let deep: Color
    /// The photograph's light: words, icons, edges, the navbar's pill.
    let cream: Color
    /// Shown while the photograph is missing.
    let fallback: [Color]
    /// A section's own colour on the photograph (its art's colour: Lab Reports' gold, Prescriptions' teal): eyebrows,
    /// the main round button, the glow behind the art. Nil: the light.
    var accent: Color? = nil

    /// The section's colour, or the light.
    var tone: Color { accent ?? cream }
    /// The same photograph with a section's colour.
    func accented(_ color: Color) -> PhotoTheme {
        var copy = self
        copy.accent = color
        return copy
    }

    /// The key's lip under a card: the deepest shade, a little see-through.
    var lip: Color { deep.mix(with: .black, by: 0.3).opacity(0.62) }
    /// Secondary words: the light at 70%.
    var soft: Color { cream.opacity(0.7) }

    /// Home: the intro's first page, warm browns and a pale cream light.
    static let home = PhotoTheme(
        image: "IntroConnected", deep: Color(hex: 0x1E140F), cream: Color(hex: 0xF6EBDD),
        fallback: [0xE4CDB0, 0xB58663, 0x6B4129, 0x1E140F].map { Color(hex: $0) })
    /// My Health: the second page, the runner against the blue sky; navy and an icy light.
    static let health = PhotoTheme(
        image: "IntroGuidance", deep: Color(hex: 0x0F1C2E), cream: Color(hex: 0xEAF3FB),
        fallback: [0xA9D3F2, 0x6CA6DB, 0x3D6E9E, 0x13233A].map { Color(hex: $0) })
    /// My Fitness: the third page, the climber in ember light; burnt brown and a peach light.
    static let fitness = PhotoTheme(
        image: "IntroSignal", deep: Color(hex: 0x220E07), cream: Color(hex: 0xFCE9DB),
        fallback: [0xEDB28C, 0xC66C47, 0x7E3520, 0x241009].map { Color(hex: $0) })
}

/// Home's colours by name, for the code written before the other photographs.
enum PhotoGlass {
    static let deep = PhotoTheme.home.deep
    static let cream = PhotoTheme.home.cream
    static let lip = PhotoTheme.home.lip
}

extension EnvironmentValues {
    /// The photograph the screen stands on, if any: the board's eyebrow and its Shuffle and Reset, and the cards
    /// that can sit on either a sky or a photograph, take its colours.
    @Entry var photoTheme: PhotoTheme? = nil
}

extension View {
    /// Stands the screen on a photograph: the photo behind (drifting as on the intro), its scrim, its colours in
    /// the environment, and a light status bar.
    /// `inner`: a screen opened from one of the three places (Lab Reports, Prescriptions…): the same photograph,
    /// dimmed further, so it reads as the place's world seen from inside (it was blurred too until 5 Dec).
    func photoGround(_ theme: PhotoTheme, still: Bool, inner: Bool = false) -> some View {
        self
            .environment(\.photoTheme, theme)
            // System colours (charts' axes, fields, spinners) take their dark-mode shades on the photograph.
            .environment(\.colorScheme, .dark)
            .background { PhotoGround(theme: theme, still: still, inner: inner) }
            .preferredColorScheme(.dark)
    }

    /// Smoked glass in the screen's photograph's colours (Home's when there's none in the environment).
    func photoGlass(radius: CGFloat, shadow: Bool = true) -> some View {
        modifier(PhotoGlassFace(shape: RoundedRectangle(cornerRadius: radius, style: .continuous), shadow: shadow, theme: nil))
    }

    /// The same glass in a capsule, in a given photograph's colours (the navbar, which sits outside the screens).
    func photoGlassCapsule(_ theme: PhotoTheme, shadow: Bool = true) -> some View {
        modifier(PhotoGlassFace(shape: Capsule(), shadow: shadow, theme: theme))
    }

    /// A sheet opened from a screen on a photograph is on it too: the same photograph, seen from inside, behind
    /// the sheet, its colours in the sheet's environment and the dark scheme (keyboard, fields). Nil: as it was.
    @ViewBuilder func photoSheet(_ theme: PhotoTheme?) -> some View {
        if let theme {
            self
                .environment(\.photoTheme, theme)
                .environment(\.colorScheme, .dark)
                .presentationBackground { PhotoGround(theme: theme, still: true, inner: true) }
        } else {
            self
        }
    }

    /// The photograph's smoked glass on a photograph, the white glass card on a sky.
    func adaptiveGlass(radius: CGFloat = 26, shadow: Bool = true) -> some View {
        modifier(AdaptiveGlass(radius: radius, shadow: shadow))
    }
}

private struct AdaptiveGlass: ViewModifier {
    let radius: CGFloat
    let shadow: Bool
    @Environment(\.photoTheme) private var photo

    func body(content: Content) -> some View {
        if photo != nil {
            content.photoGlass(radius: radius, shadow: shadow)
        } else {
            content.glassCard(radius: radius, shadow: shadow)
        }
    }
}

/// Smoked glass: a dark blur of the photograph behind, washed with its deepest shade, an edge of its light
/// bright at the top and fading down, and a soft shadow.
private struct PhotoGlassFace<S: InsettableShape>: ViewModifier {
    let shape: S
    let shadow: Bool
    let theme: PhotoTheme?
    @Environment(\.photoTheme) private var environmentTheme

    func body(content: Content) -> some View {
        let t = theme ?? environmentTheme ?? .home
        content.background {
            shape
                .fill(t.deep.opacity(0.32))
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [t.cream.opacity(0.34), t.cream.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                )
                .shadow(color: t.deep.opacity(shadow ? 0.32 : 0), radius: 18, y: 12)
                // Dark glass whatever the screen's scheme, so the blur is of a dimmed photograph.
                .environment(\.colorScheme, .dark)
        }
    }
}

/// The photograph filling the screen, drifting and scaling between 1.04 and 1.08 over 14s as on the intro (still
/// with Reduce Motion), under its scrim.
struct PhotoGround: View {
    let theme: PhotoTheme
    let still: Bool
    var inner = false
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            Group {
                if let image = UIImage(named: theme.image) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(colors: theme.fallback, startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // No blur on inner screens any more (5 Dec): the same photograph, only dimmed further.
            .scaleEffect(drift ? 1.08 : 1.04)
            .offset(x: drift ? 5 : -4, y: drift ? -6 : 0)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .overlay { PhotoScrim(deep: theme.deep) }
            .overlay { if inner { theme.deep.opacity(0.32) } }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// The photograph's scrim: its deepest shade over the top (for the status bar and the heading), lighter
/// through the middle, deepening to the bottom under the navbar.
struct PhotoScrim: View {
    var deep: Color = PhotoTheme.home.deep

    var body: some View {
        LinearGradient(stops: [
            .init(color: deep.opacity(0.62), location: 0),
            .init(color: deep.opacity(0.34), location: 0.3),
            .init(color: deep.opacity(0.3), location: 0.6),
            .init(color: deep.opacity(0.72), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false)
    }
}

// MARK: - Every screen of a place (5 Dec)

extension PhotoTheme {
    /// The screens My Health opens: its photograph with an icy blue for eyebrows and round buttons.
    static let healthInner = PhotoTheme.health.accented(Color(hex: 0x9CC8EE))
    /// The screens My Fitness opens: its photograph with a warm peach.
    static let fitnessInner = PhotoTheme.fitness.accented(Color(hex: 0xF2B48A))
}

extension View {
    /// A screen's own plain ground (`Theme.background`): on a photograph, the photograph seen from inside
    /// with the dark scheme; on a sky, the colour given.
    func adaptiveGround(_ fallback: Color = Theme.background) -> some View {
        modifier(AdaptiveGround(fallback: fallback))
    }

    /// A colour card with depth on a sky; on a photograph, its smoked glass (no blocks of colour on it).
    func adaptiveDepthCard(_ tint: DepthTint, radius: CGFloat = 28) -> some View {
        modifier(AdaptiveDepthCard(tint: tint, radius: radius))
    }
}

private struct AdaptiveGround: ViewModifier {
    let fallback: Color
    @Environment(\.photoTheme) private var photo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let photo {
            content
                .environment(\.colorScheme, .dark)
                .background { PhotoGround(theme: photo, still: reduceMotion, inner: true) }
        } else {
            content.background(fallback)
        }
    }
}

private struct AdaptiveDepthCard: ViewModifier {
    let tint: DepthTint
    let radius: CGFloat
    @Environment(\.photoTheme) private var photo

    func body(content: Content) -> some View {
        if photo != nil {
            content.photoGlass(radius: radius)
        } else {
            content.depthCard(tint, radius: radius)
        }
    }
}
