import Inject
import SwiftUI

/// Welcome screen: Construct's "drift" landscape (last night as a place, drifting towards morning by itself)
/// fills the screen, and on it Construct's "look up" (a man in low light who raises his head into the light) stands
/// at the bottom, with the wordmark, the pitch and the buttons above him.
/// "Get Started" swaps to the sign-in step in place: the scene and copy stay, only the buttons change.
/// See DESIGN.md › Splash.
struct SplashView: View {
    enum Step { case welcome, signIn }

    let onAppleSignIn: () -> Void
    let onGoogleSignIn: () -> Void

    @ObserveInjection private var inject
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var step: Step

    init(
        step: Step = .welcome,
        onAppleSignIn: @escaping () -> Void = {},
        onGoogleSignIn: @escaping () -> Void = {}
    ) {
        _step = State(initialValue: step)
        self.onAppleSignIn = onAppleSignIn
        self.onGoogleSignIn = onGoogleSignIn
    }

    var body: some View {
        ZStack(alignment: .top) {
            LookUpScene(showsGround: false, showsBeam: false)
                .ignoresSafeArea()

            // Mute / unmute the music (Mind's soft pad), bottom right.
            SoundToggle()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 20)
                .padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 0) {
                logo
                    .padding(.top, 52)

                Text("Make sense of your health")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 18)
                    .reveal(appeared, delay: 0.45)

                Text("Bring every health signal together.\nSee the bigger picture")
                    .font(Typography.subtext)
                    .foregroundStyle(words.opacity(0.72))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .reveal(appeared, delay: 0.55)

                actions
                    .padding(.top, 26)
                    .reveal(appeared, delay: 0.65)
            }
            .foregroundStyle(words)
            .padding(.horizontal, 36)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .preferredColorScheme(.dark) // light status bar over the night
        .onAppear {
            // Back on the splash, the night drifts on by itself from where it is.
            DriftMotion.shared.release()
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(duration: 1.4, bounce: 0)) { appeared = true }
            }
        }
        .enableInjection()
    }
}

extension SplashView {
    /// The wordmark: Construct's script over, the heavy word only (no handwriting for now), "VEYAWELL" in clay,
    /// in My Health's purple (#A792EF, light enough for the night), 180pt wide, at the top over the heading.
    /// Its letters rise in and then breathe, and it sways slowly. Beside it, Construct's pixel eyes in the same
    /// purple (5pt squares), as on Home. See DESIGN.md › Splash.
    private var logo: some View {
        HStack(alignment: .center, spacing: 12) {
            ScriptOver(word: "VEYAWELL", scripts: [], tone: Theme.Card.myHealth, clay: true)
                .frame(width: 180)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Veyawell")
                .accessibilityAddTraits(.isHeader)
            PixelEyes(accent: Theme.Card.myHealth, cell: 5)
        }
    }

    /// Drift's white (#F3F7F8): the words sit on the night sky.
    private var words: Color { Color(hex: 0xF3F7F8) }

    @ViewBuilder private var actions: some View {
        switch step {
        case .welcome:
            AsyncButton(label: "Get Started", symbol: "arrow.right", tone: .white, ink: Theme.ink, instant: true, showsLine: false) {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.12)) { step = .signIn }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))

        case .signIn:
            SignInButtons(onApple: onAppleSignIn, onGoogle: onGoogleSignIn)
                .transition(.opacity.combined(with: .offset(y: 16)))
        }
    }
}

#Preview("Welcome") {
    SplashView()
}

#Preview("Sign in") {
    SplashView(step: .signIn)
}
