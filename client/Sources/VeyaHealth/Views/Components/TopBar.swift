import SwiftUI

/// Side margin for content screens (318pt of content on a 390pt screen).
enum ScreenLayout {
    static let margin: CGFloat = 36
}

/// Back arrow and home button at the top of pushed screens.
struct TopBar: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let onBack: () -> Void
    let onHome: () -> Void

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            Spacer()
            Button(action: onHome) {
                Image("HomeIcon") // 25 × 26pt template, tinted by foregroundStyle
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Home")
        }
        .font(Typography.button)
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .buttonStyle(.plain)
        .padding(.horizontal, ScreenLayout.margin)
    }
}

/// Round black button with a white symbol: add, next, save.
struct CircleIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    /// On a photograph: the section's colour with a deep symbol.
    @Environment(\.photoTheme) private var photoTheme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(Typography.button)
                .foregroundStyle(photoTheme?.deep ?? .white)
                .frame(width: 52, height: 52)
                .background(photoTheme?.tone ?? .black, in: Circle())
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }
}
