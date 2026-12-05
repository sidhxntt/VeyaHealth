import SwiftUI

// The onboarding's look, shared (5 Dec): its grounds (`BlurredGround`, `OnboardingGround`), its frost
// (`.frost(_:)`), its button (`GlowButton`) and its back disc (`FrostDisc`). The grounds and frost live with the
// onboarding (Views/Onboarding/OnboardingView.swift); the stories (Daily Metrics) use them too.
// See DESIGN.md › Onboarding and › Stories.

/// The onboarding's grounds by name, each with the glow its button takes.
enum BlurredGrounds {
    static let dusk = OnboardingGround(photo: "OnboardingDusk", stops: [0xF2B38E, 0xC77D86, 0x5A4F86], a: rgba(255, 170, 120, 0.4), b: rgba(120, 120, 200, 0.42))
    static let ember = OnboardingGround(photo: "OnboardingEmber", stops: [0xF08A6E, 0xD2575E, 0x7A2649], a: rgba(255, 120, 90, 0.45), b: rgba(150, 40, 90, 0.4))
    static let night = OnboardingGround(photo: "OnboardingNight", stops: [0x2B3A6B, 0x7A2E3A, 0x15183A], a: rgba(220, 70, 50, 0.36), b: rgba(40, 60, 110, 0.5))
    static let amber = OnboardingGround(photo: "OnboardingAmber", stops: [0xE8894A, 0xB35A2C, 0x4A2622], a: rgba(255, 150, 70, 0.44), b: rgba(70, 40, 40, 0.5))
    static let field = OnboardingGround(photo: "OnboardingField", stops: [0x9CCB78, 0x4E8A45, 0x123A20], a: rgba(168, 214, 120, 0.42), b: rgba(8, 52, 22, 0.6))
    static let blue = OnboardingGround(photo: "OnboardingBlue", stops: [0x3F86FF, 0x1F4FD0, 0x0B1A66], a: rgba(40, 120, 255, 0.5), b: rgba(10, 30, 120, 0.55))
    static let bokeh = OnboardingGround(photo: "OnboardingBokeh", stops: [0x8FA6E0, 0x5D6FB8, 0x2A2F5E], a: rgba(255, 190, 130, 0.32), b: rgba(80, 110, 200, 0.45))
    static let plum = OnboardingGround(photo: "OnboardingPlum", stops: [0xF06A4E, 0xB2335E, 0x4A1240], a: rgba(255, 110, 60, 0.4), b: rgba(90, 20, 80, 0.5))
    static let rose = OnboardingGround(photo: "OnboardingRose", stops: [0xF27A6A, 0xC24680, 0x5A1C6E], a: rgba(255, 120, 80, 0.42), b: rgba(120, 30, 110, 0.5))
    /// Veya Health's lilac, as onboarding's last screen.
    static let lilac = OnboardingGround(photo: "OnboardingRose", stops: [0xE48AA0, 0xA26FD0, 0x3E2470], a: rgba(196, 182, 246, 0.45), b: rgba(120, 30, 110, 0.5))

    /// The glow at the end of a ground's button.
    static func glow(_ ground: OnboardingGround) -> Color {
        switch ground.photo {
        case "OnboardingDusk": rgba(255, 110, 50, 0.95)
        case "OnboardingEmber": rgba(255, 120, 90, 0.6)
        case "OnboardingNight": rgba(255, 140, 110, 0.55)
        case "OnboardingAmber": rgba(255, 130, 70, 0.8)
        case "OnboardingField": rgba(150, 210, 120, 0.6)
        case "OnboardingBlue": rgba(70, 140, 255, 0.9)
        case "OnboardingBokeh": rgba(170, 190, 255, 0.55)
        case "OnboardingPlum": rgba(255, 120, 150, 0.7)
        default: rgba(255, 120, 160, 0.85)
        }
    }
}

/// The onboarding's button: a 56pt dark translucent pill, the label with a white arrow disc after it, and a soft
/// glow at its right end in the screen's colour. Presses to 97%.
struct GlowButton: View {
    let label: String
    let glow: Color
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Text(label)
                    .font(Typography.button)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .id(label)
                    .transition(.asymmetric(insertion: .offset(y: 20).combined(with: .opacity), removal: .identity))
                ArrowDisc()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background {
                LinearGradient(colors: [rgba(40, 26, 28, 0.34), rgba(40, 26, 28, 0.22)], startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .trailing) {
                Ellipse()
                    .fill(EllipticalGradient(colors: [glow, glow.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                    .frame(width: 170, height: 116)
                    .offset(x: 40)
                    .allowsHitTesting(false)
                    .animation(.easeInOut(duration: 0.6), value: glow)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)), lineWidth: 1))
            .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(CardButtonStyle())
    }
}

/// The onboarding's 36pt frosted disc with a symbol (back, close), in a 44pt box.
struct FrostDisc: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .frost(Circle())
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }
}
