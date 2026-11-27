import SwiftUI

extension View {
    /// Fades and lifts the view in once `visible` flips to true. See DESIGN.md › Motion.
    func reveal(_ visible: Bool, delay: Double, rise: CGFloat = 16) -> some View {
        self
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : rise)
            .animation(.spring(duration: 0.9, bounce: 0.15).delay(delay), value: visible)
    }
}

/// How a screen arrives. Every screen with a sky gets one through
/// `skyBackground(_:entrance:)`: the content moves, the sky stays put.
/// See DESIGN.md › Motion › Screen entrances.
enum ScreenEntranceStyle {
    /// Lists, hubs and details: content rises 22pt as it fades in.
    case rise
    /// Forms and sheets you fill in: content grows from 96% as it fades in.
    case zoom
    /// Reading screens (legal, chat): a plain fade.
    case fade
    /// Screens with their own staggered entrance (Home, My Health, the Health Profile, a note).
    case none
}

private struct ScreenEntrance: ViewModifier {
    let style: ScreenEntranceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        if style == .none {
            content
        } else {
            let moving = !shown && !reduceMotion
            content
                .opacity(shown ? 1 : 0)
                .offset(y: moving && style == .rise ? 22 : 0)
                .scaleEffect(moving && style == .zoom ? 0.96 : 1, anchor: .top)
                .onAppear {
                    guard !shown else { return }
                    withAnimation(reduceMotion ? .easeOut(duration: 0.2) : (style == .fade ? .easeOut(duration: 0.35) : .spring(duration: 0.6, bounce: 0.16))) {
                        shown = true
                    }
                }
        }
    }
}

extension View {
    /// The screen's arrival, for screens without a sky.
    func screenEntrance(_ style: ScreenEntranceStyle = .rise) -> some View {
        modifier(ScreenEntrance(style: style))
    }
}
