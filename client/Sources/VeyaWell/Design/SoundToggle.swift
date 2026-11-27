import SwiftUI

/// The music under the splash and onboarding: Mind's soft pad (`CalmSound`, the same sound as Mind's tools and
/// sleep sounds), playing while the splash or onboarding is up, unless it's been muted. ContentView starts and
/// stops it; `SoundToggle` mutes it. See DESIGN.md › Splash.
enum IntroSound {
    /// Muted with the button; remembered.
    static let mutedKey = "intro.soundMuted"
}

/// Mute / unmute for the splash and onboarding music: a small glass circle with the speaker, white on the
/// night. An icon button (not the async button).
struct SoundToggle: View {
    @AppStorage(IntroSound.mutedKey) private var muted = false

    var body: some View {
        Button {
            muted.toggle()
        } label: {
            Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(Typography.subtext)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color(hex: 0xF3F7F8))
                .frame(width: 38, height: 38)
                .background(Color.white.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .sensoryFeedback(.selection, trigger: muted)
        .accessibilityLabel(muted ? "Turn music on" : "Mute music")
    }
}
