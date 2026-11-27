import SwiftData
import SwiftUI

// What the full-screen Mind tools share: the dark gradient with slow-drifting lights
// each one keeps as its backdrop. See DESIGN.md › Mind.

// MARK: - Shared

/// A dark gradient with two blurred lights drifting slowly over 12 seconds.
struct CalmBackdrop: View {
    let colors: [Color]
    var glow: Color = MindStyle.light
    var glow2: Color = Color(hex: 0x7FA8E8)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(glow.opacity(0.22))
                .frame(width: 320, height: 320)
                .blur(radius: 80)
                .offset(x: drift ? 120 : -60, y: drift ? -260 : -180)
            Circle()
                .fill(glow2.opacity(0.2))
                .frame(width: 280, height: 280)
                .blur(radius: 90)
                .offset(x: drift ? -110 : 80, y: drift ? 300 : 220)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

// The tool screens themselves (Ground, Thought check, Wind down, Panic SOS, Three good things, Mood
// boosters, Sleep sounds) are in MindSessions.swift, in Construct Design's breathe frame.
