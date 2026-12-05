import SwiftUI

/// The app's three places: Home, My Health and My Fitness. Each one is the root of the navigation stack, so
/// the bar shows on all three and not on the screens they open. See DESIGN.md › Navigation bar.
enum AppTab: String, Hashable, Sendable {
    case home, health, fitness
}

/// Home | My Health | My Fitness along the bottom (5 Dec; it was a My Health | My Fitness switch on My Health
/// alone). Daily Metrics' floating glass navbar: the place showing is an ink pill with its icon and name, the
/// others just their icons; the pill slides across with a spring and a selection haptic. My Fitness is there
/// while it's on (Profile › Health data › My Fitness).
struct AppNavBar: View {
    let tab: AppTab
    let fitnessOn: Bool
    /// The photograph the place showing stands on: the bar is its smoked glass with a pill in its light
    /// (DESIGN.md › Home › On the photograph). Nil: the white glass with the ink pill.
    var photo: PhotoTheme? = nil
    let onPick: (AppTab) -> Void

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 6) {
            item(.home, "Home", symbol: "house.fill")
            item(.health, "My Health", symbol: "heart.text.square.fill")
            if fitnessOn {
                item(.fitness, "My Fitness", symbol: "figure.run")
            }
        }
        // The pill slides, the names fade in and out, the bar's width eases: one spring for the bar alone (5 Dec),
        // whatever animation the screen change below it runs on.
        .animation(.spring(duration: 0.42, bounce: 0.16), value: tab)
        .padding(.horizontal, 8)
        .frame(height: 64)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            if let photo {
                Color.clear.photoGlassCapsule(photo)
            } else {
                Capsule()
                    .fill(.white.opacity(0.55))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: Theme.ink.opacity(0.16), radius: 20, y: 14)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: photo)
        // Only as wide as its items, centred.
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: tab)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Navigation")
    }

    private func item(_ value: AppTab, _ title: String, symbol: String) -> some View {
        let on = tab == value
        return Button {
            guard !on else { return }
            onPick(value)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(Typography.subtext)
                if on {
                    Text(title)
                        .font(Typography.caption)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                }
            }
            .foregroundStyle(photo.map { on ? $0.deep : $0.cream.opacity(0.72) }
                ?? (on ? .white : Theme.ink.opacity(0.55)))
            .padding(.horizontal, on ? 18 : 16)
            .frame(height: 48)
            .background {
                if on {
                    Capsule()
                        .fill(photo?.cream ?? Theme.ink)
                        .matchedGeometryEffect(id: "pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}
